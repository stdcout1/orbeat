"""Casual song races over WebSockets. Lobby mutations run on one event loop without awaits."""

from __future__ import annotations

import argparse
import asyncio
import hashlib
import json
import logging
import re
import secrets
import time
import unicodedata
from dataclasses import dataclass

from transfers import CHUNK, MAX_FILE, Transfers
from websockets.asyncio.server import ServerConnection, broadcast, serve
from websockets.exceptions import ConnectionClosed
from websockets.protocol import State

MAX_PLAYERS = 256
MAX_SEATS = 16
MAX_DURATION_MS = 600_000
MAX_SPEED_MPS = 75
REPORT_INTERVAL_MS = 125
REPORT_BURST_MS = 8 * REPORT_INTERVAL_MS
MAX_QUEUED_BYTES = 64 * 1024
HUE_STRIDE = 7
CLOCK_SLACK_MS = 250
TIMEOUT_MS = 5_000
ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
HEX = r"[0-9a-f]{64}"
FIELDS = {
    "queue": {"name", "key", "duration_ms"},
    "create": {"name", "offer"},
    "join": {"name", "code"},
    "loaded": {"key", "duration_ms"},
    "lock": set(),
    "request": set(),
    "approve": {"id", "request_id"},
    "ping": {"client_ms"},
    "ready": {"lead_ms"},
    "progress": {"song_ms", "mm", "x", "y"},
    "finish": {"mm"},
}


def now_ms():
    return time.monotonic_ns() // 1_000_000


def integer(value, low, high):
    return type(value) is int and low <= value <= high


def matches(value, pattern):
    return isinstance(value, str) and re.fullmatch(pattern, value) is not None


def unique_fields(pairs):
    obj = dict(pairs)
    if len(pairs) != len(obj):
        raise ValueError
    return obj


def valid_offer(offer):
    if not isinstance(offer, dict) or offer.keys() != {
        "title",
        "map_id",
        "digest",
        "key",
        "duration_ms",
        "size",
        "sha256",
    }:
        return False
    title = offer["title"]
    size = offer["size"]
    return (
        isinstance(title, str)
        and 1 <= len(title) <= 160
        and title.strip()
        and not any(unicodedata.category(c) in ("Cc", "Cf", "Cs", "Zl", "Zp") for c in title)
        and matches(offer["map_id"], r"full\.(easy|normal|hard|expert)")
        and matches(offer["digest"], HEX)
        and offer["key"]
        == hashlib.sha256(f"race3:{offer['digest']}:{offer['map_id']}".encode()).hexdigest()
        and integer(offer["duration_ms"], 1, MAX_DURATION_MS)
        and integer(size, 0, MAX_FILE)
        and (matches(offer["sha256"], HEX) if size else offer["sha256"] == "")
    )


@dataclass(eq=False)
class Player:
    ws: ServerConnection
    last_ping: int
    deadline: int
    name: str = ""
    key: str = ""
    duration: int = 0
    room: Room | None = None
    id: int = 0
    hue: int = 0
    loaded: bool = False
    request_id: int = 0
    asking: bool = False
    downloaded: bool = False
    token: str = ""
    expires: int = 0
    transfer: asyncio.Task | None = None
    probes: int = 0
    lead: int | None = None
    song: int = 0
    mm: int = 0
    x: int = 0
    y: int = 0
    max_deficit_mm: int = 0
    next_report: int = 0
    rate_second: int = -1
    messages: int = 0
    dnf: bool = False
    done: bool = False

    def send(self, kind, **fields):
        if self.done:
            return
        self.done = kind in ("error", "result")
        if self.ws.transport.get_write_buffer_size() >= MAX_QUEUED_BYTES:
            self.ws.transport.abort()
            return
        broadcast([self.ws], json.dumps({"v": 2, "type": kind, **fields}, separators=(",", ":")))

    def seat(self):
        return {
            "id": self.id,
            "name": self.name,
            "hue": self.hue,
            "loaded": self.loaded,
            "asking": self.asking,
            **({"request_id": self.request_id} if self.asking else {}),
        }

    def row(self):
        return {
            "id": self.id,
            "song_ms": self.song,
            "mm": self.mm,
            "x": self.x,
            "y": self.y,
            "dnf": self.dnf,
        }

    def drop(self, reason, now):
        if not self.done:
            if self.room:
                self.room.leave(self, reason, now)
            else:
                self.send("error", reason=reason)

    def check(self, now):
        if self.done:
            return
        in_lobby = self.room and not self.room.locked
        finished = self.duration > 0 and self.song == self.duration
        if finished:
            self.room.score(now)
        if self.ws.state != State.OPEN:
            self.drop("Disconnected", now)
        elif self.token and now >= self.expires:
            self.drop("Song transfer expired", now)
        elif now - self.last_ping >= (30_000 if in_lobby else TIMEOUT_MS) or (
            not finished and now >= self.deadline
        ):
            self.drop("Timed out", now)

    def report(self, song, mm, x, y, now):
        if self.room.start is None:
            raise ValueError
        elapsed = now - self.room.start
        if not (
            integer(song, self.song + 1, self.duration)
            and 0 <= elapsed <= song + TIMEOUT_MS
            and song <= elapsed + CLOCK_SLACK_MS
            and integer(mm, self.mm + 1, (song + 1) * MAX_SPEED_MPS - self.max_deficit_mm)
            and integer(x, -4500, 4500)
            and integer(y, -2000, 2000)
        ):
            raise ValueError
        if song != self.duration:
            self.next_report = max(now, self.next_report) + REPORT_INTERVAL_MS
            if self.next_report > now + REPORT_BURST_MS:
                raise ValueError
        self.max_deficit_mm = max(self.max_deficit_mm, song * MAX_SPEED_MPS - mm)
        self.song, self.mm, self.x, self.y = song, mm, x, y
        self.deadline = self.room.start + song + TIMEOUT_MS
        self.room.score(now)
        if not self.done:
            self.room.schedule_pack()


class Room:
    def __init__(self, lobby, code="", offer=None):
        self.lobby = lobby
        self.code = code
        self.offer = offer
        self.members = {}
        self.spool = None
        self.uploaded = False
        self.downloads = 0
        self.requests = 0
        self.locked = False
        self.start = None
        self.pack_timer = None

    def add(self, player):
        player.room = self
        player.id = next(i for i in range(MAX_SEATS) if i not in self.members)
        preferred = hashlib.sha256(player.name.encode()).digest()[0]
        used = {p.hue for p in self.members.values()}
        for step in range(MAX_SEATS):
            player.hue = (preferred + step * HUE_STRIDE) % MAX_SEATS * 360 // MAX_SEATS
            if player.hue not in used:
                break
        self.members[player.id] = player
        if self.offer:
            player.key = self.offer["key"]
            player.duration = self.offer["duration_ms"]
            player.deadline = self.members[0].deadline
            self.publish()
        else:
            player.loaded = True

    def publish(self):
        seats = [p.seat() for p in self.members.values()]
        for p in self.members.values():
            p.send("room", code=self.code, id=p.id, host=0, offer=self.offer, seats=seats)

    def close_lobby(self):
        if self.code:
            del self.lobby.rooms[self.code]
            self.lobby.files.release(self)

    def prepare(self, player, msg, now):
        kind = msg["type"]
        if kind == "loaded" and not player.loaded:
            if (
                msg["key"] != player.key
                or not integer(msg["duration_ms"], player.duration, player.duration)
                or (player.request_id and not player.downloaded)
            ):
                raise ValueError
            player.loaded = True
            self.publish()
        elif kind == "request" and player.id and self.offer["size"]:
            if player.loaded or player.request_id:
                raise ValueError
            self.requests += 1
            player.request_id = self.requests
            player.asking = True
            self.publish()
        elif kind == "approve" and player.id == 0 and integer(msg["id"], 1, MAX_SEATS - 1):
            guest = self.members.get(msg["id"])
            if guest:
                guest.check(now)
            if (
                not guest or guest.done or not guest.asking
                or not integer(msg["request_id"], guest.request_id, guest.request_id)
            ):
                player.send("notice", reason="Player is not asking for this song")
                return
            guest.asking = False
            self.publish()
            self.lobby.files.approve(self, guest, now)
        elif kind == "lock" and player.id == 0:
            for member in list(self.members.values()):
                member.check(now)
            if len(self.members) < 2 or not all(p.loaded for p in self.members.values()):
                player.send("notice", reason="Waiting for all players to load")
                return
            self.match(now)
        else:
            raise ValueError

    def match(self, now):
        self.close_lobby()
        self.locked = True
        seats = [p.seat() for p in self.members.values()]
        for p in self.members.values():
            p.last_ping = now
            p.messages = 0
            p.deadline = now + 15_000
            p.send("matched", id=p.id, seats=seats)

    def ready(self, player, lead, now):
        if player.probes < 5 or player.lead is not None or not integer(lead, 0, 30_000):
            raise ValueError
        player.lead = lead
        players = self.members.values()
        if any(p.lead is None for p in players):
            return
        self.start = now + 2_000 + max(p.lead for p in players)
        for p in players:
            p.deadline = self.start + TIMEOUT_MS
            p.send("start", start_ms=self.start)

    def schedule_pack(self):
        if self.pack_timer is None:
            self.pack_timer = asyncio.get_running_loop().call_later(0.1, self.pack)

    def pack(self):
        self.pack_timer = None
        rows = [p.row() for p in self.members.values()]
        for p in self.members.values():
            p.send("pack", rows=rows)

    def leave(self, player, reason, now):
        if not self.locked and player.id:
            self.lobby.files.cancel(player)
            del self.members[player.id]
            player.send("error", reason=reason)
            self.publish()
        elif self.start is None or now < self.start:
            if not self.locked:
                self.close_lobby()
            player.send("error", reason=reason)
            for p in self.members.values():
                p.send("error", reason="Player left before the start")
        else:
            player.dnf = True
            rows = [p.row() for p in self.members.values()]
            player.send(
                "result",
                outcome="forfeit_loss",
                rank=1 + sum(not r["dnf"] for r in rows),
                rows=rows,
            )
            self.score(now)
            if not all(p.done for p in self.members.values()):
                self.schedule_pack()

    def score(self, now):
        active = [p for p in self.members.values() if not p.dnf]
        if len(active) > 1 and (
            now < self.start + active[0].duration or any(p.song < p.duration for p in active)
        ):
            return
        if self.pack_timer:
            self.pack_timer.cancel()
            self.pack_timer = None
        rows = [p.row() for p in self.members.values()]
        best = max(p.mm for p in active)
        tied = sum(p.mm == best for p in active) > 1
        for p in active:
            rank = 1 + sum(other.mm > p.mm for other in active)
            outcome = "loss" if rank > 1 else "draw" if tied else "win"
            if len(active) == 1:
                outcome = "forfeit_win"
            p.send("result", outcome=outcome, rank=rank, rows=rows)


class Lobby:
    def __init__(self, library=None):
        self.library = None
        if library is not None:
            from catalog import Catalog

            self.library = Catalog(library, valid_offer)
        self.players = set()
        self.queue = []
        self.rooms = {}
        self.files = Transfers()
        self.file_sockets = 0

    def enter(self, player, msg, now):
        mode = msg["type"]
        if not matches(msg.get("name"), r"[A-Za-z0-9_-]{1,16}"):
            raise ValueError
        player.name = msg["name"]
        if mode == "create":
            if not valid_offer(msg["offer"]):
                raise ValueError
            while True:
                code = "".join(secrets.choice(ALPHABET) for _ in range(6))
                if code not in self.rooms:
                    break
            player.deadline = now + 600_000
            self.rooms[code] = Room(self, code, msg["offer"])
            self.rooms[code].add(player)
        elif mode == "join":
            if not matches(msg["code"], f"[{ALPHABET}]{{6}}"):
                raise ValueError
            room = self.rooms.get(msg["code"])
            if room:
                room.members[0].check(now)
            if not room or room.members[0].done:
                player.send("error", reason="Room not found")
            elif len(room.members) == MAX_SEATS:
                player.send("error", reason="Room full")
            else:
                room.add(player)
        else:
            if not matches(msg["key"], HEX) or not integer(msg["duration_ms"], 1, MAX_DURATION_MS):
                raise ValueError
            player.key = msg["key"]
            player.duration = msg["duration_ms"]
            player.deadline = now + 300_000
            for other in self.queue:
                other.check(now)
                if not other.done and other.key == player.key and other.duration == player.duration:
                    self.queue.remove(other)
                    room = Room(self)
                    room.add(other)
                    room.add(player)
                    room.match(now)
                    return
            self.queue.append(player)
            player.send("waiting")

    def receive(self, player, raw, now):
        if player.rate_second != now // 1000:
            player.rate_second = now // 1000
            player.messages = 0
        player.messages += 1
        if player.messages > 20 or not isinstance(raw, str):
            raise ValueError
        msg = json.loads(raw, object_pairs_hook=unique_fields)
        if not (
            isinstance(msg, dict)
            and integer(msg.get("v"), 2, 2)
            and isinstance(msg.get("type"), str)
            and msg.keys() - {"v", "type"} == FIELDS.get(msg["type"])
        ):
            raise ValueError
        kind = msg["type"]
        if not player.name:
            self.enter(player, msg, now)
        elif kind == "ping":
            if not integer(msg["client_ms"], 0, 2**53 - 1):
                raise ValueError
            player.last_ping = now
            if player.room and player.room.locked:
                player.probes += 1
            player.send("pong", client_ms=msg["client_ms"], server_ms=now)
        elif not player.room:
            raise ValueError
        elif not player.room.locked:
            player.room.prepare(player, msg, now)
        elif kind == "ready":
            player.room.ready(player, msg["lead_ms"], now)
        elif kind == "progress":
            if msg["song_ms"] == player.duration:
                raise ValueError
            player.report(msg["song_ms"], msg["mm"], msg["x"], msg["y"], now)
        elif kind == "finish":
            player.report(player.duration, msg["mm"], player.x, player.y, now)
        else:
            raise ValueError

    async def handle(self, ws):
        if ws.request.path == "/race/library":
            await self.library.handle(ws)
            return
        if ws.request.path == "/race/file":
            if self.file_sockets < MAX_PLAYERS:
                self.file_sockets += 1
                try:
                    await self.files.handle(ws, now_ms)
                finally:
                    self.file_sockets -= 1
            return
        now = now_ms()
        player = Player(ws, now, now + TIMEOUT_MS)
        if len(self.players) >= MAX_PLAYERS:
            player.send("error", reason="Server full")
            return
        self.players.add(player)
        try:
            while not player.done:
                try:
                    async with asyncio.timeout(0.1):
                        raw = await ws.recv()
                except TimeoutError:
                    player.check(now_ms())
                    continue
                now = now_ms()
                player.check(now)
                if not player.done:
                    self.receive(player, raw, now)
        except (ValueError, RecursionError):
            player.drop("Invalid race message", now_ms())
        except ConnectionClosed:
            player.check(now_ms())
        finally:
            player.drop("Disconnected", now_ms())
            if player in self.queue:
                self.queue.remove(player)
            # Godot may discard unread packets if it polls a result and close frame
            # together. Let it consume the terminal message and close first.
            try:
                async with asyncio.timeout(1):
                    await ws.wait_closed()
            except TimeoutError:
                pass
            finally:
                self.players.remove(player)


def race_server(lobby, host, port, origins):
    def check_path(connection, request):
        if request.path == "/race/library" and lobby.library:
            if lobby.library.full():
                return connection.respond(503, "Library busy\n")
            connection.protocol.max_message_size = CHUNK
        elif request.path == "/race/file":
            connection.protocol.max_message_size = CHUNK
        elif request.path != "/race":
            return connection.respond(404, "Not found\n")

    # WebSocket DEBUG traces would contain the single-use tickets and file data.
    logger = logging.getLogger("orbeat.server")
    logger.setLevel(logging.INFO)
    return serve(
        lobby.handle,
        host,
        port,
        process_request=check_path,
        logger=logger,
        origins=[None, *origins],
        max_size=8192,
        max_queue=8,
        compression=None,
        open_timeout=5,
        close_timeout=1,
        ping_interval=5,
        ping_timeout=30,
    )


async def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8787)
    parser.add_argument(
        "--origin", action="append", default=[], help="allowed browser Origin (repeatable)"
    )
    parser.add_argument(
        "--library", metavar="DIR", help="enable the persistent public song library in DIR"
    )
    args = parser.parse_args()
    async with race_server(Lobby(args.library), args.host, args.port, args.origin) as server:
        await server.serve_forever()


if __name__ == "__main__":
    asyncio.run(main())
