import asyncio
import io
import json
import sqlite3
import tempfile
import threading
import zipfile
from contextlib import closing
from unittest.mock import patch

from catalog_package import validate_package
from course import course_key
from orbeat import Lobby, race_server
from test_catalog_package import HARD, pack, seal, sha, song
from test_orbeat import ORIGIN, WireCase
from transfers import CHUNK, GROUP, MAX_FILE, WINDOW_GROUPS
from websockets.asyncio.client import connect
from websockets.exceptions import InvalidStatus
from websockets.protocol import State

LIST = {"type": "list", "offset": 0}


def put(offer):
    return {"type": "put", "offer": offer, "permission": True}


async def receive(ws):
    return json.loads(await asyncio.wait_for(ws.recv(), 3))


class CatalogTests(WireCase):
    async def asyncSetUp(self):
        self.storage = self.enterContext(tempfile.TemporaryDirectory())
        self.data, self.offer = pack(seal(song()))
        await self.start_server()

    async def start_server(self):
        self.lobby = Lobby(self.storage)
        self.server = await race_server(self.lobby, "127.0.0.1", 0, [ORIGIN])
        self.url = f"ws://127.0.0.1:{self.server.sockets[0].getsockname()[1]}/race"

    async def asyncTearDown(self):
        await super().asyncTearDown()
        self.assertEqual((self.lobby.library.active, self.lobby.library.uploads), (0, 0))

    def library(self):
        return connect(self.url + "/library", origin=ORIGIN, proxy=None)

    async def request(self, message):
        async with self.library() as ws:
            await ws.send(json.dumps(message) if isinstance(message, dict) else message)
            result = await receive(ws)
            self.assertIs(ws.state, State.OPEN)
            return result

    async def send_file(self, ws, data):
        outstanding = 0
        for pos in range(0, len(data), CHUNK * GROUP):
            for start in range(pos, min(len(data), pos + CHUNK * GROUP), CHUNK):
                await ws.send(data[start : start + CHUNK])
            outstanding += 1
            if outstanding == WINDOW_GROUPS:
                self.assertEqual(await asyncio.wait_for(ws.recv(), 3), "ok")
                outstanding -= 1
        for _ in range(outstanding):
            self.assertEqual(await asyncio.wait_for(ws.recv(), 3), "ok")

    async def upload(self, data, offer):
        async with self.library() as ws:
            await ws.send(json.dumps(put(offer)))
            self.assertEqual(await receive(ws), {"type": "send"})
            await self.send_file(ws, data)
            return await receive(ws)

    async def download(self, offer, data, test_window=False):
        async with self.library() as ws:
            await ws.send(json.dumps({"type": "get", "digest": offer["digest"]}))
            self.assertEqual(await receive(ws), {"type": "file", "offer": offer})
            outstanding = 0
            for index, start in enumerate(range(0, len(data), CHUNK), 1):
                self.assertEqual(await asyncio.wait_for(ws.recv(), 3), data[start : start + CHUNK])
                if index % GROUP == 0 or start + CHUNK >= len(data):
                    outstanding += 1
                    if test_window and outstanding < WINDOW_GROUPS:
                        continue
                    if test_window:
                        with self.assertRaises(TimeoutError):
                            await asyncio.wait_for(ws.recv(), 0.03)
                        test_window = False
                    for _ in range(outstanding):
                        await ws.send("ok")
                    outstanding = 0
            self.assertFalse(test_window)
            self.assertIs(ws.state, State.OPEN)

    async def test_disabled_by_default_exact_path_and_origin_only(self):
        async with race_server(Lobby(), "127.0.0.1", 0, []) as disabled:
            other = f"ws://127.0.0.1:{disabled.sockets[0].getsockname()[1]}/race/library"
            for url, origin, status in (
                (other, None, 404),
                (self.url + "/library?put", ORIGIN, 404),
                (self.url + "/library", "https://other.test", 403),
            ):
                with self.assertRaises(InvalidStatus) as rejected:
                    await connect(url, origin=origin, proxy=None)
                self.assertEqual(rejected.exception.response.status_code, status)

    async def test_library_connection_limit_does_not_take_private_seats(self):
        with patch("catalog.MAX_ACTIVE", 1):
            async with self.library() as first:
                await first.send(json.dumps(LIST))
                self.assertEqual((await receive(first))["total"], 0)
                with self.assertRaises(InvalidStatus) as rejected:
                    await self.library()
                self.assertEqual(rejected.exception.response.status_code, 503)
                host, _ = await self.create()
                await host.close()

    async def test_explicit_permission_and_strict_one_request(self):
        for message in (
            {"type": "put", "offer": self.offer},
            *(dict(put(self.offer), permission=p) for p in (False, 1, "true", None)),
            dict(put(self.offer), extra=True),
            put(dict(self.offer, title="bad\u202e")),
            put(dict(self.offer, key="0" * 64)),
            put(dict(self.offer, size=0, sha256="")),
            put(dict(self.offer, size=MAX_FILE + 1)),
            put(dict(self.offer, duration_ms=1000.0)),
            b"data",
            "not json",
            "[1]",
            "{}",
            json.dumps(put(self.offer)).replace(
                '"permission": true', '"permission":false,"permission":true'
            ),
            '{"type":"list","offset":0,"offset":1}',
            dict(LIST, offset=True),
            dict(LIST, offset=-1),
            {"type": "get", "digest": "../song"},
            {"type": "get", "digest": "A" * 64},
        ):
            with self.subTest(message=message):
                self.assertEqual((await self.request(message))["type"], "error")
        async with self.library() as ws:
            await ws.send(json.dumps(LIST))
            self.assertEqual((await receive(ws))["total"], 0)
            await ws.send(json.dumps(put(self.offer)))
            with self.assertRaises(TimeoutError):
                await asyncio.wait_for(ws.recv(), 0.03)
        self.assertEqual((await self.request(LIST))["items"], [])

    async def test_upload_restart_get_exact_duplicate_and_window_with_short_tail(self):
        data, offer = pack(seal(song(seconds=132)), zipfile.ZIP_STORED)
        self.assertGreater(len(data), CHUNK * GROUP * WINDOW_GROUPS)
        self.assertEqual(await self.upload(data, offer), {"type": "published", "offer": offer})
        await self.asyncTearDown()
        await self.start_server()
        self.assertEqual(
            await self.request(LIST), {"type": "page", "items": [offer], "total": 1, "offset": 0}
        )
        await self.download(offer, data, test_window=True)
        self.assertEqual(await self.request(put(offer)), {"type": "duplicate", "offer": offer})
        self.assertEqual((await self.request(LIST))["total"], 1)

    async def test_stored_offer_rekeys_on_list_download_and_all_duplicate_paths(self):
        await self.upload(self.data, self.offer)
        library = self.lobby.library
        digest = self.offer["digest"]
        stale = dict(self.offer, key=sha(f"race4:{digest}:full.easy".encode()))
        with closing(sqlite3.connect(library.path)) as db:
            with db:
                db.execute("UPDATE packages SET offer = ?", (json.dumps(stale),))
            self.assertEqual((await self.request(LIST))["items"], [self.offer])
            await self.download(self.offer, self.data)
            self.assertEqual((await self.request(put(stale)))["type"], "error")
            duplicate = {"type": "duplicate", "offer": self.offer}
            hard = dict(self.offer, map_id="full.hard", key=course_key(digest, "full.hard"))
            self.assertEqual(await self.request(put(hard)), duplicate)
            self.assertEqual(library.publish(io.BytesIO(self.data), hard), duplicate)
            self.assertEqual(await self.upload(*pack(seal(song("Repacked")))), duplicate)
            (raw,) = db.execute("SELECT offer FROM packages").fetchone()
            self.assertEqual(json.loads(raw), stale)

    async def test_manifest_offer_checks_and_invalid_unselected_chart(self):
        digest = "0" * 64
        for update in (
            {"digest": digest, "key": course_key(digest, "full.easy")},
            {"sha256": digest},
            {"title": "Another"},
            {"duration_ms": 999},
            {"map_id": "full.expert", "key": course_key(self.offer["digest"], "full.expert")},
        ):
            with self.subTest(update=update):
                result = await self.upload(self.data, dict(self.offer, **update))
                self.assertEqual(result["type"], "error")
        files = song()
        files[HARD]["notes"][0]["lane"] = 4
        self.assertEqual((await self.upload(*pack(seal(files))))["type"], "error")
        self.assertEqual((await self.request(LIST))["total"], 0)
        self.assertEqual(
            (await self.request({"type": "get", "digest": self.offer["digest"]}))["type"], "error"
        )

    async def test_failed_transfer_busy_timeout_and_interruption_never_publish(self):
        for chunk in ("text", b"bad", self.data + b"x"):
            async with self.library() as ws:
                await ws.send(json.dumps(put(self.offer)))
                self.assertEqual((await receive(ws))["type"], "send")
                await ws.send(chunk)
                self.assertEqual((await receive(ws))["type"], "error")
        with patch("catalog.MAX_UPLOADS", 1):
            async with self.library() as first:
                await first.send(json.dumps(put(self.offer)))
                self.assertEqual((await receive(first))["type"], "send")
                self.assertEqual((await self.request(put(self.offer)))["type"], "error")
        with patch("catalog.IDLE_SECONDS", 0.05):
            async with self.library() as slow:
                await slow.send(json.dumps(put(self.offer)))
                self.assertEqual((await receive(slow))["type"], "send")
                self.assertEqual((await receive(slow))["type"], "error")
        self.assertEqual((await self.request(LIST))["items"], [])

    async def test_get_requires_ack_even_for_short_tail(self):
        await self.upload(self.data, self.offer)
        async with self.library() as ws:
            await ws.send(json.dumps({"type": "get", "digest": self.offer["digest"]}))
            self.assertEqual((await receive(ws))["type"], "file")
            self.assertEqual(await ws.recv(), self.data)
            await ws.send(b"ok")
            self.assertEqual((await receive(ws))["type"], "error")

    async def test_same_audio_compares_all_tiers_but_different_audio_never_compares(self):
        await self.upload(self.data, self.offer)
        with patch("catalog.similar", return_value=True) as compare:
            result = await self.upload(*pack(seal(song("Repacked"))))
            self.assertEqual(result, {"type": "duplicate", "offer": self.offer})
            notes = {"full.easy": [(125, 1)], "full.hard": [(125, 1)]}
            compare.assert_called_once_with(notes, notes)
            compare.reset_mock()
            self.assertEqual((await self.upload(*pack(seal(song(tone=1)))))["type"], "published")
            compare.assert_not_called()
        self.assertEqual((await self.request(LIST))["total"], 2)

    async def test_duplicate_race_while_private_control_and_listing_remain_responsive(self):
        started, resume = threading.Event(), threading.Event()

        def slow_validation(spool, offer):
            started.set()
            if not resume.wait(3):
                raise TimeoutError
            return validate_package(spool, offer)

        with patch("catalog.validate_package", slow_validation):
            async with self.library() as first, self.library() as second:
                for ws in (first, second):
                    await ws.send(json.dumps(put(self.offer)))
                    self.assertEqual((await receive(ws))["type"], "send")
                await asyncio.gather(*(self.send_file(ws, self.data) for ws in (first, second)))
                try:
                    self.assertTrue(await asyncio.to_thread(started.wait, 1))
                    host, _ = await self.create()
                    await self.send(host, "ping", client_ms=9)
                    self.assertEqual((await self.receive(host, "pong"))["client_ms"], 9)
                    await host.close()
                    self.assertEqual((await self.request(LIST))["total"], 0)
                finally:
                    resume.set()
                results = await asyncio.gather(receive(first), receive(second))
        self.assertCountEqual([r["type"] for r in results], ["published", "duplicate"])
        self.assertEqual((await self.request(LIST))["items"], [self.offer])

    async def test_private_transfer_is_not_publication(self):
        host, code = await self.create(self.offer)
        guest, seat = await self.join([host], code)
        await self.send(guest, "request")
        state, _ = await self.publish([host, guest])
        await self.send(host, "approve", id=seat, request_id=state["seats"][1]["request_id"])
        await self.publish([host, guest])
        ticket = await self.receive(host, "ticket")
        async with connect(self.url + "/file", proxy=None) as ws:
            await ws.send(ticket["token"])
            await self.send_file(ws, self.data)
        download = await self.receive(guest, "ticket")
        async with connect(self.url + "/file", proxy=None) as ws:
            await ws.send(download["token"])
            self.assertEqual(await ws.recv(), self.data)
            await ws.send("ok")
        self.assertEqual((await self.request(LIST))["items"], [])
        self.assertEqual(
            (await self.request({"type": "get", "digest": self.offer["digest"]}))["type"], "error"
        )
        await host.close()
        await guest.close()

    async def test_stable_pages_and_storage_limits(self):
        with patch("catalog.MAX_STORAGE", len(self.data) - 1):
            self.assertEqual((await self.upload(self.data, self.offer))["type"], "error")
        offers = []
        for index in range(13):
            data, offer = pack(seal(song("🎶" * 159 + chr(65 + index), tone=index)))
            self.assertEqual((await self.upload(data, offer))["type"], "published")
            offers.append(offer)
        self.assertEqual(
            await self.request(LIST),
            {"type": "page", "offset": 0, "total": 13, "items": offers[:12]},
        )
        self.assertEqual((await self.request(dict(LIST, offset=12)))["items"], offers[12:])
        with patch("catalog.MAX_PACKAGES", 13):
            self.assertEqual((await self.upload(*pack(seal(song(tone=14)))))["type"], "error")
        with patch("catalog.MAX_VERSIONS", 1), patch("catalog.similar", return_value=False):
            self.assertEqual((await self.upload(self.data, self.offer))["type"], "error")

    async def test_transaction_rolls_back_short_write(self):
        def truncate(spool, offer):
            result = validate_package(spool, offer)
            spool.truncate(1)
            return result

        with patch("catalog.validate_package", truncate):
            self.assertEqual((await self.upload(self.data, self.offer))["type"], "error")
        self.assertEqual((await self.request(LIST))["total"], 0)
        self.assertEqual((await self.upload(self.data, self.offer))["type"], "published")
        await self.download(self.offer, self.data)
