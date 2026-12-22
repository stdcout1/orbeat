"""Synthetic, loopback-only consent, capability, transfer and cleanup tests."""

import asyncio
import hashlib
from unittest.mock import patch

from test_orbeat import OFFER, ORIGIN, WireCase
from websockets.asyncio.client import connect
from websockets.exceptions import ConnectionClosed

BLOCK = bytes(range(256)) * 128


def chunks(size):
    for pos in range(0, size, 32768):
        yield BLOCK[: size - pos]


def offer(size):
    digest = hashlib.sha256()
    for chunk in chunks(size):
        digest.update(chunk)
    return OFFER | {"size": size, "sha256": digest.hexdigest()}


class TransferTests(WireCase):
    async def file(self, token):
        ws = await connect(self.url + "/file", origin=ORIGIN, proxy=None)
        await ws.send(token)
        return ws

    async def closed(self, ws):
        with self.assertRaises(ConnectionClosed):
            await asyncio.wait_for(ws.recv(), 2)

    async def ticket(self, ws, upload=False):
        msg = await self.receive(ws, "ticket")
        self.assertIs(msg["upload"], upload)
        self.assertRegex(msg["token"], "^[0-9a-f]{64}$")
        return msg["token"]

    async def approve(self, players, guest, seat):
        await self.send(guest, "request")
        messages = await self.publish(players)
        self.assertEqual([s["id"] for s in messages[0]["seats"] if s["asking"]], [seat])
        request_id = next(s["request_id"] for s in messages[0]["seats"] if s["asking"])
        await self.send(players[0], "approve", id=seat, request_id=request_id)
        messages = await self.publish(players)
        self.assertFalse(any(s["asking"] for s in messages[0]["seats"]))

    async def setup_upload(self, size=32):
        host, code = await self.create(offer(size))
        guest, seat = await self.join([host], code)
        await self.approve([host, guest], guest, seat)
        return host, guest, code, await self.ticket(host, True)

    async def upload(self, token, size):
        ws = await self.file(token)
        for i, chunk in enumerate(chunks(size), 1):
            await ws.send(chunk)
            if i % 8 == 0 or i * 32768 >= size:
                self.assertEqual(await asyncio.wait_for(ws.recv(), 2), "ok")
        await ws.close()

    async def download(self, token, size, check_wait=False):
        ws = await self.file(token)
        for i, expected in enumerate(chunks(size), 1):
            self.assertEqual(await asyncio.wait_for(ws.recv(), 2), expected)
            if i % 8 == 0 or i * 32768 >= size:
                if check_wait:
                    with self.assertRaises(TimeoutError):
                        await asyncio.wait_for(ws.recv(), 0.02)
                await ws.send("ok")
        await self.closed(ws)
        self.assertEqual(ws.close_code, 1000)

    async def test_windowed_reader_must_ack_every_group_including_partial_tail(self):
        size = 64 * len(BLOCK) + 3
        _, guest, _, token = await self.setup_upload(size)
        await self.upload(token, size)
        ticket = await self.ticket(guest)
        ws = await self.file("window8:" + ticket)
        await self.closed(await self.file(ticket))
        for _ in range(64):
            self.assertEqual(await asyncio.wait_for(ws.recv(), 2), BLOCK)
        with self.assertRaises(TimeoutError):
            await asyncio.wait_for(ws.recv(), 0.02)
        await ws.send("ok")
        self.assertEqual(await asyncio.wait_for(ws.recv(), 2), BLOCK[:3])
        for _ in range(7):
            await ws.send("ok")
        with self.assertRaises(TimeoutError):
            await asyncio.wait_for(ws.recv(), 0.02)
        await ws.send("ok")
        await self.closed(ws)
        self.assertEqual(ws.close_code, 1000)

    async def test_upload_once_concurrent_readers_and_lock_cleanup(self):
        size = 8 * 32768 + 3
        host, a, code, token = await self.setup_upload(size)
        b, seat = await self.join([host, a], code)
        players = [host, a, b]
        await self.approve(players, b, seat)
        self.assertEqual(len(self.lobby.files.tickets), 1)
        await self.closed(await self.file(code))
        await self.closed(await self.file(token.encode()))
        await self.upload(token, size)
        await self.closed(await self.file(token))
        t1, t2 = await self.ticket(a), await self.ticket(b)
        self.assertNotEqual(t1, t2)
        await asyncio.gather(self.download(t1, size, True), self.download(t2, size))
        await self.closed(await self.file(t1))
        self.assertEqual(self.lobby.files.reserved, size)
        await self.load(players)
        await self.lock(players)

    async def test_near_limit_stream_with_short_final_chunk(self):
        size = 83886079
        host, guest, _, token = await self.setup_upload(size)
        await self.upload(token, size)
        await self.download(await self.ticket(guest), size)
        await self.load([host, guest])
        await self.lock([host, guest])

    async def test_no_auto_approval_or_requests_for_local_content(self):
        host, code = await self.create()
        guest, _ = await self.join([host], code)
        await self.send(guest, "request")
        await self.receive(guest, "error")
        await self.publish([host])
        host, code = await self.create(offer(1))
        guest, seat = await self.join([host], code)
        await self.send(host, "approve", id=seat, request_id=1)
        await self.receive(host, "notice")
        await self.send(guest, "request")
        await self.publish([host, guest])
        self.assertFalse(self.lobby.files.tickets)
        await self.send(guest, "approve", id=seat, request_id=1)
        await self.receive(guest, "error")
        await self.publish([host])
        guest, _ = await self.join([host], code)
        await self.load([host, guest])
        await self.send(guest, "request")
        await self.receive(guest, "error")
        await self.publish([host])
        self.assertFalse(self.lobby.files.reserved)

    async def test_tamper_wrong_length_or_cancel_upload_closes_room(self):
        for data in (b"x" * 32, b"x" * 31, "x" * 32, None):
            host, guest, _, token = await self.setup_upload()
            ws = await self.file(token)
            if data is not None:
                await ws.send(data)
                await self.closed(ws)
            else:
                await ws.close()
            for player in (host, guest):
                await self.receive(player, "error")
            self.assertFalse(self.lobby.rooms or self.lobby.files.reserved)

    async def test_extra_upload_frame_after_ack_is_not_published(self):
        host, guest, _, token = await self.setup_upload()
        ws = await self.file(token)
        await ws.send(BLOCK[:32])
        self.assertEqual(await ws.recv(), "ok")
        await ws.send(b"extra")
        await self.receive(host, "error")
        await self.receive(guest, "error")
        self.assertFalse(self.lobby.files.reserved or self.lobby.files.tickets)

    async def test_guest_cannot_skip_download_or_reuse_expired_ticket(self):
        host, guest, code, token = await self.setup_upload()
        await self.upload(token, 32)
        token = await self.ticket(guest)
        await self.send(guest, "loaded", key=OFFER["key"], duration_ms=10_000)
        await self.receive(guest, "error")
        await self.publish([host])
        await self.closed(await self.file(token))
        other, seat = await self.join([host], code)
        await self.approve([host, other], other, seat)
        token = await self.ticket(other)
        self.clock.return_value += 20_000
        for ws in (host, other):
            await self.send(ws, "ping", client_ms=1)
            await self.receive(ws, "pong")
        self.clock.return_value += 10_000
        await self.closed(await self.file(token))
        await self.receive(other, "error")
        await self.publish([host])
        self.assertFalse(self.lobby.files.tickets)

    async def test_bad_download_ack_drops_guest_only_and_cannot_retry(self):
        host, guest, code, token = await self.setup_upload()
        await self.upload(token, 32)
        token = await self.ticket(guest)
        ws = await self.file(token)
        self.assertEqual(await ws.recv(), BLOCK[:32])
        await ws.send(b"ok")
        await self.receive(guest, "error")
        await self.publish([host])
        await self.closed(await self.file(token))
        other, seat = await self.join([host], code)
        await self.approve([host, other], other, seat)
        await self.download(await self.ticket(other), 32)
        await self.send(other, "request")
        await self.receive(other, "error")
        await self.publish([host])

    async def test_approval_cannot_follow_a_recycled_seat(self):
        host, code = await self.create(offer(32))
        guest, seat = await self.join([host], code)
        await self.send(guest, "request")
        before, _ = await self.publish([host, guest])
        previous = before["seats"][1]["request_id"]
        await guest.close()
        await self.publish([host])
        other, replacement = await self.join([host], code)
        self.assertEqual(seat, replacement)
        await self.send(other, "request")
        after, _ = await self.publish([host, other])
        self.assertNotEqual(after["seats"][1]["request_id"], previous)
        await self.send(host, "approve", id=seat, request_id=previous)
        await self.receive(host, "notice")
        self.assertFalse(self.lobby.files.tickets)
        self.assertFalse(self.lobby.files.reserved)

    async def test_cancel_and_reuse_seat_revokes_ticket_and_active_socket(self):
        host, guest, code, token = await self.setup_upload()
        await self.upload(token, 32)
        old = await self.ticket(guest)
        await guest.close()
        await self.publish([host])
        other, seat = await self.join([host], code)
        self.assertEqual(seat, 1)
        await self.closed(await self.file(old))
        await self.approve([host, other], other, seat)
        ws = await self.file(await self.ticket(other))
        self.assertEqual(await ws.recv(), BLOCK[:32])
        await other.close()
        await self.publish([host])
        await self.closed(ws)
        self.assertFalse(self.lobby.files.active)
        await host.close()
        host, guest, _, token = await self.setup_upload(9 * 32768)
        ws = await self.file(token)
        for _ in range(8):
            await ws.send(BLOCK)
        self.assertEqual(await ws.recv(), "ok")
        await host.close()
        await self.receive(guest, "error")
        await self.closed(ws)
        self.assertFalse(self.lobby.files.reserved or self.lobby.rooms)

    async def test_egress_cap_across_rejoins(self):
        host, guest, code, token = await self.setup_upload(1)
        await self.upload(token, 1)
        for _ in range(20):
            self.clock.return_value += 1000
            await self.download(await self.ticket(guest), 1)
            await guest.close()
            await self.publish([host])
            guest, seat = await self.join([host], code)
            await self.approve([host, guest], guest, seat)
        await self.receive(guest, "error")
        await self.publish([host])
        self.assertFalse(self.lobby.files.tickets)

    async def test_storage_reservation_and_expiry(self):
        first, second = [await self.setup_upload(83886080) for _ in range(2)]
        self.assertEqual(self.lobby.files.reserved, 160 * 1024**2)
        host, code = await self.create(offer(1))
        guest, seat = await self.join([host], code)
        await self.approve([host, guest], guest, seat)
        await self.receive(guest, "error")
        await self.publish([host])
        self.clock.return_value += 20_000
        for player in first[:2] + second[:2]:
            await self.send(player, "ping", client_ms=1)
            await self.receive(player, "pong")
        self.clock.return_value += 10_000
        for owner, guest, _, token in (first, second):
            await self.closed(await self.file(token))
            await self.receive(owner, "error")
            await self.receive(guest, "error")
        self.assertFalse(self.lobby.files.reserved)

    async def test_active_cap_and_idle_timeout(self):
        held = []
        for _ in range(16):
            _, _, _, token = await self.setup_upload(9 * 32768)
            ws = await self.file(token)
            for _ in range(8):
                await ws.send(BLOCK)
            self.assertEqual(await ws.recv(), "ok")
            held.append(ws)
        self.assertEqual(self.lobby.files.active, 16)
        host, guest, _, token = await self.setup_upload()
        await self.closed(await self.file(token))
        await self.receive(host, "error")
        await self.receive(guest, "error")
        await asyncio.gather(*(ws.close() for ws in held))
        with patch("transfers.IDLE_SECONDS", 0.02):
            host, guest, _, token = await self.setup_upload()
            await self.closed(await self.file(token))
            await self.receive(host, "error")
            await self.receive(guest, "error")
