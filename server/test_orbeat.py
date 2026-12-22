"""Wire tests with real sockets and a controllable server clock."""

import asyncio
import hashlib
import json
import unittest
from unittest.mock import patch

from orbeat import Lobby, race_server
from websockets.asyncio.client import connect
from websockets.exceptions import ConnectionClosedError, InvalidStatus

ORIGIN = "https://example.test"
ENTRY = {"v": 2, "type": "queue", "key": "a" * 64, "duration_ms": 10_000, "name": "A"}
OFFER = {
    "title": "Synthetic",
    "map_id": "full.normal",
    "digest": "b" * 64,
    "key": hashlib.sha256(f"race4:{'b' * 64}:full.normal".encode()).hexdigest(),
    "duration_ms": 10_000,
    "size": 0,
    "sha256": "",
}


class WireCase(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        clock = patch("orbeat.now_ms", return_value=100_000)
        self.clock = clock.start()
        self.addCleanup(clock.stop)
        self.lobby = Lobby()
        self.server = await race_server(self.lobby, "127.0.0.1", 0, [ORIGIN])
        self.url = f"ws://127.0.0.1:{self.server.sockets[0].getsockname()[1]}/race"

    async def asyncTearDown(self):
        self.server.close()
        await self.server.wait_closed()
        self.assertFalse(self.lobby.rooms or self.lobby.queue or self.lobby.players)
        self.assertFalse(self.lobby.file_sockets or self.lobby.files.active)
        self.assertFalse(self.lobby.files.tickets or self.lobby.files.reserved)

    async def receive(self, ws, kind):
        raw = await asyncio.wait_for(ws.recv(), 2)
        self.assertIsInstance(raw, str)
        self.assertLessEqual(len(raw.encode()), 8192)
        msg = json.loads(raw)
        self.assertEqual(msg["v"], 2)
        self.assertEqual(msg["type"], kind, msg)
        return msg

    async def send(self, ws, kind, **fields):
        await ws.send(json.dumps({"v": 2, "type": kind, **fields}))

    async def connect(self, kind, **fields):
        ws = await connect(self.url, proxy=None)
        await self.send(ws, kind, **fields)
        return ws

    async def create(self, offer=OFFER):
        host = await self.connect("create", name="A", offer=offer)
        room = await self.receive(host, "room")
        self.assertEqual(room["offer"], offer)
        self.assertEqual((room["host"], room["id"]), (0, 0))
        self.assertRegex(room["code"], "^[A-HJ-NP-Z2-9]{6}$")
        return host, room["code"]

    async def publish(self, players):
        messages = [await self.receive(ws, "room") for ws in players]
        for msg in messages:
            self.assertEqual(msg["seats"], messages[0]["seats"])
        return messages

    async def join(self, players, code):
        guest = await self.connect("join", name="A", code=code)
        messages = await self.publish([*players, guest])
        self.assertEqual(len(messages[0]["seats"]), len(players) + 1)
        return guest, messages[-1]["id"]

    async def load(self, players):
        for ws in players:
            await self.send(ws, "loaded", key=OFFER["key"], duration_ms=10_000)
            await self.publish(players)

    async def lock(self, players):
        await self.send(players[0], "lock")
        for i, ws in enumerate(players):
            msg = await self.receive(ws, "matched")
            self.assertEqual(msg["id"], i)
            self.assertTrue(all(s["loaded"] and not s["asking"] for s in msg["seats"]))
        self.assertFalse(self.lobby.rooms or self.lobby.files.reserved or self.lobby.files.tickets)


class RaceTests(WireCase):
    async def queue(self, **fields):
        ws = await connect(self.url, proxy=None)
        await ws.send(json.dumps(ENTRY | fields))
        return ws

    async def match(self):
        a = await self.queue()
        self.assertEqual(await self.receive(a, "waiting"), {"v": 2, "type": "waiting"})
        b = await self.queue(name="B")
        for i, ws in enumerate((a, b)):
            msg = await self.receive(ws, "matched")
            self.assertEqual(msg["id"], i)
            self.assertEqual([s["name"] for s in msg["seats"]], ["A", "B"])
        return a, b

    async def ping(self, ws, t=0):
        await self.send(ws, "ping", client_ms=t)
        pong = await self.receive(ws, "pong")
        self.assertEqual((pong["client_ms"], pong["server_ms"]), (t, self.clock.return_value))

    async def start(self, players, elapsed=200):
        for i, ws in enumerate(players):
            for t in range(5):
                await self.ping(ws, t)
            await self.send(ws, "ready", lead_ms=800 if i == 1 else 100)
        self.zero = self.clock.return_value + 2800
        for ws in players:
            self.assertEqual((await self.receive(ws, "start"))["start_ms"], self.zero)
        self.clock.return_value = self.zero + elapsed

    async def race(self):
        players = await self.match()
        await self.start(players)
        return players

    async def private_race(self, count):
        host, code = await self.create()
        players = [host]
        for i in range(1, count):
            guest, seat = await self.join(players, code)
            self.assertEqual(i, seat)
            players.append(guest)
        await self.load(players)
        await self.lock(players)
        await self.start(players)
        return players

    async def forfeit(self, a, b):
        self.assertEqual((await self.receive(a, "result"))["outcome"], "forfeit_loss")
        self.assertEqual((await self.receive(b, "result"))["outcome"], "forfeit_win")

    async def progress(self, ws, song, mm, x=-4500, y=2000):
        await self.send(ws, "progress", song_ms=song, mm=mm, x=x, y=y)

    async def test_browser_origin_and_path(self):
        async with connect(self.url, origin=ORIGIN, proxy=None) as ws:
            await ws.send(json.dumps(ENTRY))
            await self.receive(ws, "waiting")
        for suffix in ("s", "/file?token=invalid"):
            with self.assertRaises(InvalidStatus) as wrong_path:
                await connect(self.url + suffix, proxy=None)
            self.assertEqual(wrong_path.exception.response.status_code, 404)
        for suffix in ("", "/file"):
            with self.assertRaises(InvalidStatus) as wrong_origin:
                await connect(self.url + suffix, origin="https://other.test", proxy=None)
            self.assertEqual(wrong_origin.exception.response.status_code, 403)

    async def test_bad_frames_and_fields(self):
        for raw in (
            b"binary",
            "{",
            "[]",
            '{"v":2}',
            '{"v":2,"type":[]}',
            json.dumps(ENTRY).replace('"v": 2', '"v": 1,"v": 2'),
        ):
            async with connect(self.url, proxy=None) as ws:
                await ws.send(raw)
                await self.receive(ws, "error")
        for fields in (
            {"key": "A" * 64},
            {"key": "a" * 63},
            {"name": ""},
            {"name": "a" * 17},
            {"name": "🤖"},
            {"duration_ms": True},
            {"duration_ms": 0},
            {"duration_ms": 600_001},
            {"v": 1},
            {"v": 2.0},
            {"path": "ignored"},
        ):
            ws = await self.queue(**fields)
            await self.receive(ws, "error")
            await ws.close()
        async with connect(self.url, proxy=None) as ws:
            await ws.send("x" * 8193)
            with self.assertRaises(ConnectionClosedError) as too_large:
                await ws.recv()
            self.assertEqual(too_large.exception.rcvd.code, 1009)

    async def test_private_room_rejects_previous_ruleset(self):
        key = hashlib.sha256(f"race3:{OFFER['digest']}:{OFFER['map_id']}".encode()).hexdigest()
        ws = await self.connect("create", name="A", offer=dict(OFFER, key=key))
        await self.receive(ws, "error")
        await ws.close()

    async def test_immutable_offer_validation(self):
        for fields in (
            {"title": ""},
            {"title": "x" * 161},
            {"title": "\n"},
            {"title": "x\u202ey"},
            {"map_id": "full.hard"},
            {"key": "a" * 64},
            {"digest": "z" * 64},
            {"duration_ms": 600001},
            {"size": -1},
            {"size": True},
            {"size": 1},
            {"size": 83886081, "sha256": "a" * 64},
            {"sha256": "a" * 64},
            {"extra": 1},
        ):
            ws = await self.connect("create", name="A", offer=OFFER | fields)
            await self.receive(ws, "error")
            await ws.close()
        host, code = await self.create()
        for fields in ({"key": "b" * 64}, {"duration_ms": 10_001}, {"duration_ms": 10_000.0}):
            guest, _ = await self.join([host], code)
            await self.send(
                guest, "loaded", **({"key": OFFER["key"], "duration_ms": 10_000} | fields)
            )
            await self.receive(guest, "error")
            await self.publish([host])
        await self.send(host, "lock")
        await self.receive(host, "notice")

    async def test_cap_reuse_and_lock_race(self):
        host, code = await self.create()
        players = [host]
        for _ in range(15):
            guest, _ = await self.join(players, code)
            players.append(guest)
        full = await self.connect("join", name="B", code=code)
        self.assertIn("full", (await self.receive(full, "error"))["reason"])
        await players.pop(5).close()
        seats = (await self.publish(players))[0]["seats"]
        self.assertNotIn(5, [s["id"] for s in seats])
        await self.load(players)
        guest, seat = await self.join(players, code)
        self.assertEqual(seat, 5)
        await self.send(host, "lock")
        await self.receive(host, "notice")
        await guest.close()
        await self.publish(players)
        await self.send(host, "lock")
        await self.receive(host, "matched")
        await self.receive(await self.connect("join", name="B", code=code), "error")
        await players[1].close()
        await self.receive(host, "error")

    async def test_queue_only_matches_exact_content_and_duration(self):
        for fields in ({"key": "b" * 64}, {"duration_ms": 10_001}):
            await self.receive(await self.queue(**fields), "waiting")
        a, b = await self.match()
        self.assertEqual(len(self.lobby.queue), 2)
        await self.send(a, "request")
        await self.receive(a, "error")
        await self.receive(b, "error")

    async def test_fresh_probes_required(self):
        a = await self.queue()
        await self.receive(a, "waiting")
        for t in range(5):
            await self.ping(a, t)
        b = await self.queue()
        for ws in (a, b):
            await self.receive(ws, "matched")
        await self.send(a, "ready", lead_ms=100)
        await self.receive(a, "error")
        await self.receive(b, "error")

    async def test_countdown_disconnect_aborts_everyone(self):
        a, b = await self.match()
        await self.start([a, b], elapsed=-1)
        await a.close()
        await self.receive(b, "error")

    async def test_progress_burst_is_bounded(self):
        a, b = await self.race()
        for song in range(100, 109):
            await self.progress(a, song, song * 10)
        await self.forfeit(a, b)

    async def test_early_finish_and_invalid_progress_forfeit(self):
        a, b = await self.race()
        await self.send(a, "finish", mm=200)
        await self.forfeit(a, b)
        for args in (
            (451, 500),
            (200, 15076),
            (200, -1),
            (200, 1.5),
            (0, 0),
            (200, 1, 4501),
            (200, 1, 0, -2001),
            (200, 1, False),
        ):
            a, b = await self.race()
            await self.progress(a, *args)
            await self.forfeit(a, b)

    async def test_no_cumulative_rounding_bonus_or_regression(self):
        for song, mm in ((450, 20826), (200, 3000), (325, 1999)):
            a, b = await self.race()
            await self.progress(a, 200, 2000)
            if song == 450:
                await self.progress(a, 325, 11450)
            await self.progress(a, song, mm)
            await self.forfeit(a, b)

    async def complete(self, players, scores):
        for ws in players:
            await self.ping(ws)
        for song in (4000, 8000):
            self.clock.return_value = self.zero + song
            await asyncio.gather(*(self.ping(ws, song) for ws in players))
            for i, ws in enumerate(players):
                await self.progress(ws, song, song * 20, 4500 - i, -2000 + i)
            for ws in players:
                rows = (await self.receive(ws, "pack"))["rows"]
                self.assertEqual(
                    [r["song_ms"] for r in rows if not r["dnf"]], [song] * len(players)
                )
        self.clock.return_value = self.zero + 9900
        for ws, score in zip(players, scores, strict=True):
            await self.send(ws, "finish", mm=score)
        await asyncio.gather(*(self.ping(ws) for ws in players))
        self.assertFalse(any(p.done for p in self.lobby.players if not p.dnf))
        self.clock.return_value = self.zero + 10_000
        results = []
        for ws in players:
            msg = json.loads(await asyncio.wait_for(ws.recv(), 2))
            if msg["type"] == "pack":
                msg = await self.receive(ws, "result")
            self.assertEqual(msg["type"], "result")
            self.assertEqual([r["mm"] for r in msg["rows"] if not r["dnf"]], scores)
            results.append((msg["outcome"], msg["rank"]))
        return results

    async def test_public_finish_waits_for_server_end(self):
        results = await self.complete(await self.race(), [200001, 200000])
        self.assertEqual(results, [("win", 1), ("loss", 2)])

    async def test_pack_shows_a_pass_then_two_departures_end_race(self):
        players = await self.private_race(3)
        for song, distances in [(200, [5000, 4000, 3000]), (325, [7500, 8800, 6000])]:
            self.clock.return_value = self.zero + song
            for i, ws in enumerate(players):
                await self.progress(ws, song, distances[i], x=i * 1000, y=-song)
            for ws in players:
                rows = (await self.receive(ws, "pack"))["rows"]
                self.assertEqual([r["mm"] for r in rows], distances)
                self.assertEqual([r["x"] for r in rows], [0, 1000, 2000])
                self.assertTrue(all(r["y"] == -song for r in rows))
        await players[0].close()
        await players[2].close()
        result = await self.receive(players[1], "result")
        self.assertEqual((result["rank"], result["outcome"]), (1, "forfeit_win"))
        self.assertEqual([r["dnf"] for r in result["rows"]], [True, False, True])

    async def test_sixteen_seat_race_tied_standings_after_lock(self):
        players = await self.private_race(16)
        self.assertEqual(len({p.hue for p in self.lobby.players}), 16)
        scores = [200000, 200000] + list(range(199999, 199985, -1))
        results = await self.complete(players, scores)
        self.assertEqual(results, [("draw", 1)] * 2 + [("loss", n) for n in range(3, 17)])

    async def test_host_drop_and_bad_report_continue_to_finish(self):
        host, bad, a, b = await self.private_race(4)
        await host.close()
        await self.progress(bad, 200, 1, -4501)
        self.assertEqual((await self.receive(bad, "result"))["outcome"], "forfeit_loss")
        for ws in (a, b):
            rows = (await self.receive(ws, "pack"))["rows"]
            self.assertEqual([r["dnf"] for r in rows], [True, True, False, False])
        self.assertEqual(await self.complete([a, b], [200000, 200000]), [("draw", 1)] * 2)

    async def test_focus_stall_with_live_ping_still_forfeits(self):
        a, b = await self.race()
        for ws in (a, b):
            await self.ping(ws)
        await self.progress(b, 200, 15075)
        for ws in (a, b):
            rows = (await self.receive(ws, "pack"))["rows"]
            self.assertEqual(
                rows[1], {"id": 1, "song_ms": 200, "mm": 15075, "x": -4500, "y": 2000, "dnf": False}
            )
        self.clock.return_value += 4800
        await self.forfeit(a, b)

    async def test_heartbeat_expiry_and_rate_limit_cleanup(self):
        host, _ = await self.create()
        self.clock.return_value += 29_999
        await self.ping(host)
        self.clock.return_value += 30_000
        await self.receive(host, "error")
        self.assertFalse(self.lobby.rooms)
        host, _ = await self.create()
        for i in range(1, 30):
            self.clock.return_value += 20_000
            await self.ping(host, i)
        self.clock.return_value += 20_000
        await self.receive(host, "error")
        queue = await self.queue()
        await self.receive(queue, "waiting")
        for t in range(20):
            await self.send(queue, "ping", client_ms=t)
            await self.receive(queue, "pong" if t < 19 else "error")
        self.assertFalse(self.lobby.queue)


if __name__ == "__main__":
    unittest.main()
