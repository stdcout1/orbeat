import asyncio
import json
import re
import sqlite3
import tempfile
from contextlib import closing
from pathlib import Path

from catalog_package import unique_fields, validate_package
from course import course_key
from similarity import similar
from transfers import CHUNK, GROUP, IDLE_SECONDS, TOTAL_SECONDS, WINDOW_GROUPS, read_ack
from websockets.exceptions import ConnectionClosed

PAGE_SIZE = 12
MAX_ACTIVE = 16
MAX_UPLOADS = 2
MAX_PACKAGES = 512
MAX_VERSIONS = 16
MAX_STORAGE = 4 * 1024**3
GROUP_BYTES = CHUNK * GROUP


def encode(data):
    return json.dumps(data, ensure_ascii=False, separators=(",", ":"))


def stored_offer(raw):
    # The stored digest and map were verified at publication, but the ruleset can change.
    offer = json.loads(raw)
    offer["key"] = course_key(offer["digest"], offer["map_id"])
    return offer


class Catalog:
    def __init__(self, directory, valid_offer):
        self.path = Path(directory) / "library.sqlite3"
        self.path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        self.valid_offer = valid_offer
        self.active = 0
        self.uploads = 0
        self.writer = asyncio.Lock()
        with closing(sqlite3.connect(self.path)) as db:
            db.execute("""CREATE TABLE IF NOT EXISTS packages (
                id INTEGER PRIMARY KEY, digest TEXT UNIQUE NOT NULL, offer TEXT NOT NULL,
                audio TEXT NOT NULL, bytes INTEGER NOT NULL, charts BLOB NOT NULL
            )""")
            db.execute("CREATE INDEX IF NOT EXISTS by_audio ON packages(audio)")
            db.execute("""CREATE TABLE IF NOT EXISTS chunks (
                package INTEGER NOT NULL, start INTEGER NOT NULL, data BLOB NOT NULL,
                PRIMARY KEY (package, start)
            ) WITHOUT ROWID""")

    def full(self):
        return self.active >= MAX_ACTIVE

    def page(self, offset):
        with closing(sqlite3.connect(self.path)) as db:
            db.execute("BEGIN")
            (total,) = db.execute("SELECT count(*) FROM packages").fetchone()
            rows = db.execute(
                "SELECT offer FROM packages ORDER BY id LIMIT ? OFFSET ?", (PAGE_SIZE, offset)
            )
            items = [stored_offer(offer) for (offer,) in rows]
        return {"type": "page", "offset": offset, "total": total, "items": items}

    def find(self, digest):
        with closing(sqlite3.connect(self.path)) as db:
            row = db.execute(
                "SELECT id, offer FROM packages WHERE digest = ?", (digest,)
            ).fetchone()
            return (row[0], stored_offer(row[1])) if row else (None, None)

    def read(self, package, start, length):
        with closing(sqlite3.connect(self.path)) as db:
            row = db.execute(
                "SELECT data FROM chunks WHERE package = ? AND start = ?", (package, start)
            ).fetchone()
            if not row or len(row[0]) != length:
                raise OSError
            return row[0]

    def publish(self, spool, offer):
        audio, charts = validate_package(spool, offer)
        notes = encode(charts).encode()
        size = offer["size"] + len(notes)
        with closing(sqlite3.connect(self.path)) as db, db:
            db.execute("BEGIN IMMEDIATE")
            row = db.execute(
                "SELECT offer FROM packages WHERE digest = ?", (offer["digest"],)
            ).fetchone()
            if row:
                return {"type": "duplicate", "offer": stored_offer(row[0])}
            versions = 0
            for saved, other in db.execute(
                "SELECT offer, charts FROM packages WHERE audio = ? ORDER BY id", (audio,)
            ):
                existing = {key: list(map(tuple, rows)) for key, rows in json.loads(other).items()}
                if similar(existing, charts):
                    return {"type": "duplicate", "offer": stored_offer(saved)}
                versions += 1
            if versions >= MAX_VERSIONS:
                return {"type": "error", "reason": "Too many versions of this recording"}
            count, used = db.execute(
                "SELECT count(*), coalesce(sum(bytes), 0) FROM packages"
            ).fetchone()
            if count >= MAX_PACKAGES or used + size > MAX_STORAGE:
                return {"type": "error", "reason": "Library full"}
            package = db.execute(
                "INSERT INTO packages(digest, offer, audio, bytes, charts) VALUES (?, ?, ?, ?, ?)",
                (offer["digest"], encode(offer), audio, size, notes),
            ).lastrowid
            spool.seek(0)
            for start in range(0, offer["size"], GROUP_BYTES):
                data = spool.read(GROUP_BYTES)
                if len(data) != min(offer["size"] - start, GROUP_BYTES):
                    raise OSError
                db.execute("INSERT INTO chunks VALUES (?, ?, ?)", (package, start, data))
        return {"type": "published", "offer": offer}

    async def download(self, ws, digest):
        package, offer = await asyncio.to_thread(self.find, digest)
        if not offer:
            return {"type": "error", "reason": "Song not found"}
        await ws.send(encode({"type": "file", "offer": offer}))
        size = offer["size"]
        outstanding = 0
        for start in range(0, size, GROUP_BYTES):
            data = await asyncio.to_thread(
                self.read, package, start, min(size - start, GROUP_BYTES)
            )
            async with asyncio.timeout(IDLE_SECONDS):
                for pos in range(0, len(data), CHUNK):
                    await ws.send(data[pos : pos + CHUNK])
                outstanding += 1
                if outstanding == WINDOW_GROUPS:
                    await read_ack(ws)
                    outstanding -= 1
        for _ in range(outstanding):
            async with asyncio.timeout(IDLE_SECONDS):
                await read_ack(ws)

    async def upload(self, ws, offer):
        _, existing = await asyncio.to_thread(self.find, offer["digest"])
        if existing:
            return {"type": "duplicate", "offer": existing}
        if self.uploads >= MAX_UPLOADS:
            return {"type": "error", "reason": "Library busy"}
        self.uploads += 1
        try:
            spool = await asyncio.to_thread(
                tempfile.TemporaryFile, dir=self.path.parent, buffering=0
            )
            try:
                await receive_file(ws, spool, offer["size"])
                async with self.writer:
                    return await asyncio.to_thread(self.publish, spool, offer)
            finally:
                await asyncio.to_thread(spool.close)
        finally:
            self.uploads -= 1

    async def request(self, ws):
        async with asyncio.timeout(5):
            raw = await ws.recv()
        if not isinstance(raw, str) or len(raw) > 4096:
            raise ValueError
        msg = json.loads(raw, object_pairs_hook=unique_fields)
        if not isinstance(msg, dict) or "type" not in msg:
            raise ValueError
        if msg.get("type") == "list" and msg.keys() == {"type", "offset"}:
            offset = msg["offset"]
            if type(offset) is int and 0 <= offset <= MAX_PACKAGES:
                return await asyncio.to_thread(self.page, offset)
        if msg.get("type") == "get" and msg.keys() == {"type", "digest"}:
            digest = msg["digest"]
            if isinstance(digest, str) and re.fullmatch("[0-9a-f]{64}", digest):
                async with asyncio.timeout(TOTAL_SECONDS):
                    return await self.download(ws, digest)
        if msg.get("type") == "put" and msg.keys() == {"type", "permission", "offer"}:
            offer = msg["offer"]
            if msg["permission"] is True and self.valid_offer(offer) and offer["size"] > 0:
                return await self.upload(ws, offer)
        raise ValueError

    async def handle(self, ws):
        self.active += 1
        try:
            try:
                if self.active > MAX_ACTIVE:
                    result = {"type": "error", "reason": "Library busy"}
                else:
                    result = await self.request(ws)
            except (ValueError, RecursionError):
                result = {"type": "error", "reason": "Invalid library request or song"}
            except TimeoutError:
                result = {"type": "error", "reason": "Library request timed out"}
            except (OSError, sqlite3.Error):
                result = {"type": "error", "reason": "Library unavailable"}
            async with asyncio.timeout(2):
                if result:
                    await ws.send(encode(result))
                await ws.wait_closed()
        except (ConnectionClosed, TimeoutError):
            pass
        finally:
            self.active -= 1


async def receive_file(ws, spool, size):
    deadline = asyncio.get_running_loop().time() + TOTAL_SECONDS
    await ws.send(encode({"type": "send"}))
    for start in range(0, size, GROUP_BYTES):
        group = bytearray()
        async with asyncio.timeout_at(
            min(deadline, asyncio.get_running_loop().time() + IDLE_SECONDS)
        ):
            for pos in range(start, min(size, start + GROUP_BYTES), CHUNK):
                chunk = await ws.recv()
                if not isinstance(chunk, bytes) or len(chunk) != min(size - pos, CHUNK):
                    raise ValueError
                group.extend(chunk)
        if await asyncio.to_thread(spool.write, group) != len(group):
            raise OSError
        async with asyncio.timeout(IDLE_SECONDS):
            await ws.send("ok")
