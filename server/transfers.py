"""Single-use capabilities and bounded, anonymous storage for private rooms."""

import asyncio
import hashlib
import secrets
import tempfile

from websockets.exceptions import ConnectionClosed, ConnectionClosedOK

CHUNK = 32768
GROUP = 8
WINDOW_GROUPS = 8
MAX_FILE = 80 * 1024**2
MAX_STORAGE = 160 * 1024**2
MAX_ACTIVE = 16
MAX_DOWNLOADS = 20
IDLE_SECONDS = 10
TOTAL_SECONDS = 300


class Transfers:
    def __init__(self):
        self.reserved = 0
        self.active = 0
        self.tickets = {}

    def approve(self, room, guest, now):
        if room.downloads >= MAX_DOWNLOADS:
            guest.drop("Room download limit reached", now)
            return
        if room.spool is None:
            size = room.offer["size"]
            if self.reserved + size > MAX_STORAGE:
                guest.drop("Server storage full", now)
                return
            try:
                room.spool = tempfile.TemporaryFile(buffering=0)  # noqa: SIM115 - owned until release()
            except OSError:
                room.members[0].drop("Cannot store song", now)
                return
            self.reserved += size
            self.issue(room.members[0], now)
        if room.uploaded:
            self.issue(guest, now)

    def issue(self, player, now):
        player.token = secrets.token_hex(32)
        self.tickets[player.token] = player
        player.expires = now + 30_000
        player.send("ticket", token=player.token, upload=player.id == 0)

    def cancel(self, player):
        self.tickets.pop(player.token, None)
        player.token = ""
        if player.transfer:
            player.transfer.cancel()
            player.transfer = None

    def release(self, room):
        for player in room.members.values():
            self.cancel(player)
        if room.spool is not None:
            self.reserved -= room.offer["size"]
            room.spool.close()
            room.spool = None

    async def handle(self, ws, now_ms):
        try:
            async with asyncio.timeout(5):
                token = await ws.recv()
        except (TimeoutError, ConnectionClosed):
            return
        if not isinstance(token, str):
            return
        window = 1
        if token.startswith("window8:"):
            token = token.removeprefix("window8:")
            window = WINDOW_GROUPS
        player = self.tickets.pop(token, None)
        if not player:
            return
        player.check(now_ms())
        if player.done:
            return
        player.token = ""
        room = player.room
        if self.active >= MAX_ACTIVE:
            player.drop("Server busy", now_ms())
            return
        if player.id != 0:
            if room.downloads >= MAX_DOWNLOADS:
                player.drop("Room download limit reached", now_ms())
                return
            room.downloads += 1
        self.active += 1
        player.transfer = asyncio.current_task()
        try:
            async with asyncio.timeout(TOTAL_SECONDS):
                await transfer(ws, room, upload=player.id == 0, window=window)
        except asyncio.CancelledError:
            return
        except (ConnectionClosed, OSError, ValueError):
            player.transfer = None
            player.drop("Song transfer failed", now_ms())
            return
        finally:
            player.transfer = None
            self.active -= 1
        if player.id == 0:
            room.uploaded = True
            for guest in room.members.values():
                if guest.request_id and not guest.asking:
                    self.issue(guest, now_ms())
        else:
            player.downloaded = True


def read_chunk(spool, offset, length):
    spool.seek(offset)
    data = spool.read(length)
    if len(data) != length:
        raise OSError
    return data


async def transfer(ws, room, upload, window):
    size = room.offer["size"]
    digest = hashlib.sha256()
    spool = room.spool
    outstanding = 0
    for start in range(0, size, GROUP * CHUNK):
        end = min(start + GROUP * CHUNK, size)
        async with asyncio.timeout(IDLE_SECONDS):
            for offset in range(start, end, CHUNK):
                length = min(CHUNK, size - offset)
                if upload:
                    data = await ws.recv()
                    if not isinstance(data, bytes) or len(data) != length:
                        raise ValueError
                    if spool.write(data) != length:
                        raise OSError
                else:
                    data = read_chunk(spool, offset, length)
                    await ws.send(data)
                digest.update(data)
            if end == size and digest.hexdigest() != room.offer["sha256"]:
                raise ValueError
            if upload:
                await ws.send("ok")
            else:
                outstanding += 1
                if outstanding == window:
                    await read_ack(ws)
                    outstanding -= 1
    if upload:
        await await_sender_close(ws)
    for _ in range(outstanding):
        async with asyncio.timeout(IDLE_SECONDS):
            await read_ack(ws)


async def read_ack(ws):
    if await ws.recv() != "ok":
        raise ValueError


async def await_sender_close(ws):
    try:
        async with asyncio.timeout(2):
            await ws.recv()
            raise ValueError
    except (ConnectionClosedOK, TimeoutError):
        pass
