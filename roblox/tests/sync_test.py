"""Tests for tools/sync_roblox.py against a pretend Roblox on this machine.

    python3 -m unittest tests/sync_test.py     (from the roblox/ folder)
"""

import json
import pathlib
import re
import sys
import tempfile
import threading
import unittest
from email.parser import BytesParser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

HERE = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(HERE / "tools"))
import sync_roblox  # noqa: E402

KEY = "not-a-real-key"
CATALOG = {
    "products": [
        {"key": "glimmers_80", "name": "80 Glimmers", "description": "Looks.", "price": 79},
        {"key": "premium_pass", "name": "Premium Lantern Pass", "description": "A track.", "price": 399},
    ],
    "passes": [{"key": "founder", "name": "Founder's Pack", "description": "Early.", "price": 599}],
    "badges": [{"key": f"b{i}", "name": f"Badge {i}", "description": "Done."} for i in range(7)],
    "audio": ["effects", "hearth"],
    "images": [{"key": "mona_lisa", "name": "Mona Lisa"}],
}


class Pretend:
    """What Roblox holds, and how it feels today."""

    def __init__(self):
        self.products, self.passes, self.badges, self.assets = [], [], [], []
        self.free_badges = 5
        self.owner = {"id": 42, "type": "User"}
        self.fail = {}  # path part -> list of (status, body), used up in order
        self.moderation = "Approved"
        self.seen = []
        self.next_id = 1000

    def new_id(self):
        self.next_id += 1
        return self.next_id


def form(handler):
    size = int(handler.headers.get("Content-Length") or 0)
    raw = handler.rfile.read(size)
    kind = handler.headers.get("Content-Type", "")
    message = BytesParser().parsebytes(b"Content-Type: " + kind.encode() + b"\r\n\r\n" + raw)
    out = {}
    for part in message.get_payload():
        name = part.get_param("name", header="content-disposition")
        data = part.get_payload(decode=True)
        out[name] = data if part.get_filename() else data.decode()
        if part.get_filename():
            out[name + ".type"] = part.get_content_type()
    return out


def serve(world):
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *_):
            pass

        def answer(self, status, body):
            data = json.dumps(body).encode()
            self.send_response(status)
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def page(self, name, rows, query):
            # Two to a page, so the tool has to turn it.
            at = int(query.get("pageToken", ["0"])[0] or 0)
            token = str(at + 2) if at + 2 < len(rows) else ""
            self.answer(200, {name: rows[at : at + 2], "nextPageToken": token})

        def handle_one(self, method):
            url = urlparse(self.path)
            path, query = url.path, parse_qs(url.query)
            body = form(self) if method == "POST" else {}
            world.seen.append((method, path, body))
            for part, answers in world.fail.items():
                if part in f"{method} {path}" and answers:
                    return self.answer(*answers.pop(0))
            public = path.startswith(("/games/", "/badges/", "/apis/universes/v1/places"))
            if not public and self.headers.get("x-api-key") != KEY:
                return self.answer(401, {"message": "Invalid API Key"})
            if path == "/apis/universes/v1/places/99/universe":
                return self.answer(200, {"universeId": 7})
            if path == "/games/v1/games":
                return self.answer(200, {"data": [{"id": 7, "creator": world.owner}]})
            if path == "/apis/developer-products/v2/universes/7/developer-products/creator":
                return self.page("developerProducts", world.products, query)
            if path == "/apis/game-passes/v1/universes/7/game-passes/creator":
                return self.page("gamePasses", world.passes, query)
            if path == "/badges/v1/universes/7/badges":
                at = int(query.get("cursor", ["0"])[0] or 0)
                more = str(at + 2) if at + 2 < len(world.badges) else None
                return self.answer(200, {"data": world.badges[at : at + 2], "nextPageCursor": more})
            if method == "POST" and path == "/apis/developer-products/v2/universes/7/developer-products":
                made = {"productId": world.new_id(), "name": body["name"]}
                world.products.append(made)
                return self.answer(200, made)
            if method == "POST" and path == "/apis/game-passes/v1/universes/7/game-passes":
                made = {"gamePassId": world.new_id(), "name": body["name"]}
                world.passes.append(made)
                return self.answer(200, made)
            if method == "POST" and path == "/apis/legacy-badges/v1/universes/7/badges":
                if world.free_badges == 0:
                    return self.answer(400, {"errors": [{"code": 16, "message": "The badge costs 100 Robux."}]})
                world.free_badges -= 1
                made = {"id": world.new_id(), "name": body["name"]}
                world.badges.append(made)
                return self.answer(200, made)
            if method == "POST" and path == "/apis/assets/v1/assets":
                made = {"id": world.new_id(), "polls": 0, "request": json.loads(body["request"])}
                world.assets.append(made)
                return self.answer(200, {"path": f"operations/{made['id']}"})
            found = re.fullmatch(r"/apis/assets/v1/operations/(\d+)", path)
            if found:
                asset = next((a for a in world.assets if a["id"] == int(found[1])), None)
                if not asset:
                    return self.answer(404, {"message": "NotFound"})
                asset["polls"] += 1
                if asset["polls"] < 2:
                    return self.answer(200, {"path": path, "done": False})
                return self.answer(
                    200,
                    {
                        "done": True,
                        "response": {
                            "assetId": str(asset["id"] + 5000),
                            "moderationResult": {"moderationState": world.moderation},
                        },
                    },
                )
            self.answer(404, {"message": "NotFound"})

        def do_GET(self):
            self.handle_one("GET")

        def do_POST(self):
            self.handle_one("POST")

    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


class Sync(unittest.TestCase):
    def setUp(self):
        self.world = Pretend()
        self.server = serve(self.world)
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = pathlib.Path(folder.name)
        for name in ("assets/icons", "assets/audio", "paintings", "src/shared", "tools"):
            (self.root / name).mkdir(parents=True)
        for kind in ("products", "passes", "badges"):
            for thing in CATALOG[kind]:
                (self.root / "assets/icons" / f"{thing['key']}.png").write_bytes(b"\x89PNG" + thing["key"].encode())
        for name in CATALOG["audio"]:
            (self.root / "assets/audio" / f"{name}.ogg").write_bytes(b"OggS" + name.encode())
        (self.root / "paintings/mona_lisa.jpg").write_bytes(b"\xff\xd8 mona")

    def run_tool(self, parts=None, key=KEY, place="99"):
        base = f"http://127.0.0.1:{self.server.server_address[1]}"
        hosts = {name: f"{base}/{name}" for name in ("apis", "games", "badges")}
        self.lines = []
        return sync_roblox.sync(
            sync_roblox.Roblox(key, hosts, wait=lambda _: None),
            place,
            CATALOG,
            sync_roblox.Files(self.root, self.root / "paintings"),
            parts or sync_roblox.PARTS,
            self.lines.append,
        )

    def ids(self):
        return json.loads((self.root / "tools/roblox_ids.json").read_text())

    def posts(self, part):
        return [body for method, path, body in self.world.seen if method == "POST" and part in path]

    def test_makes_everything_once(self):
        ok = self.run_tool()
        self.assertTrue(ok, self.lines)
        made = self.posts("developer-products")
        self.assertEqual([m["name"] for m in made], ["80 Glimmers", "Premium Lantern Pass"])
        self.assertEqual(made[0]["price"], "79")
        self.assertEqual(made[0]["isForSale"], "true")
        self.assertEqual(made[0]["imageFile"], b"\x89PNGglimmers_80")
        self.assertEqual(made[0]["imageFile.type"], "image/png")
        self.assertEqual(self.posts("game-passes")[0]["name"], "Founder's Pack")
        ids = self.ids()
        self.assertEqual(ids["products"]["glimmers_80"], self.world.products[0]["productId"])
        self.assertEqual(ids["passes"]["founder"], self.world.passes[0]["gamePassId"])
        self.assertEqual(ids["audio"]["effects"]["id"], self.world.assets[0]["id"] + 5000)
        request = self.world.assets[0]["request"]
        self.assertEqual(request["assetType"], "Audio")
        self.assertEqual(request["creationContext"], {"creator": {"userId": "42"}})
        self.assertEqual(self.world.assets[2]["request"]["assetType"], "Image")
        self.assertEqual(self.posts("assets")[0]["fileContent.type"], "audio/ogg")
        self.assertEqual(self.posts("assets")[2]["fileContent.type"], "image/jpeg")

        self.world.seen.clear()
        self.world.free_badges = 5
        self.assertTrue(self.run_tool())
        self.assertEqual({m["name"] for m in self.posts("badges")}, {"Badge 5", "Badge 6"}, "only what was left")
        self.assertEqual(len(self.posts("")), 2)

    def test_badges_never_cost_anything(self):
        self.run_tool(["badges"])
        for body in self.posts("badges"):
            self.assertEqual(body["expectedCost"], "0")
            self.assertRegex(body["idempotencyKey"], r"^[0-9a-f-]{36}$")
            self.assertEqual(body["paymentSourceType"], "1")
        self.assertEqual(len(self.ids()["badges"]), 5)
        self.assertTrue(any("2 badges left" in line and "tomorrow" in line for line in self.lines), self.lines)

    def test_a_badge_turned_down_does_not_hold_up_the_rest(self):
        self.world.fail["POST /apis/legacy-badges"] = [(400, {"errors": [{"code": 15, "message": "The name is not allowed."}]})]
        self.run_tool(["badges"])
        self.assertEqual(len(self.ids()["badges"]), 5)
        self.assertTrue(any("The name is not allowed" in line for line in self.lines), self.lines)

    def test_notes_an_open_pull_request_holds(self):
        self.run_tool()
        held = self.ids()
        notes = sync_roblox.merge({"universe": 7, "products": {"glimmers_80": 1, "old": 2}}, held)
        self.assertEqual(notes["products"], {**held["products"], "old": 2})
        self.assertEqual(notes["audio"], held["audio"])
        self.assertEqual(sync_roblox.merge(held, {}), held)
        # Of another experience: only what belongs to the account.
        other = sync_roblox.merge({"universe": 8, "products": {"glimmers_80": 1}}, held)
        self.assertEqual(other["products"], {"glimmers_80": 1})
        self.assertEqual(other["audio"], held["audio"])

    def test_a_groups_game(self):
        self.world.owner = {"id": 8, "type": "Group"}
        self.run_tool(["badges", "audio"])
        self.assertEqual(self.posts("badges")[0]["paymentSourceType"], "2")
        self.assertEqual(self.world.assets[0]["request"]["creationContext"], {"creator": {"groupId": "8"}})

    def test_takes_up_what_is_there(self):
        # Made by an earlier run whose notes were lost.
        self.world.products = [{"productId": i, "name": f"Other {i}"} for i in range(3)] + [
            {"productId": 500, "name": "80 Glimmers"}
        ]
        self.world.badges = [{"id": 600 + i, "name": f"Badge {i}"} for i in range(4)]
        self.run_tool(["shop", "badges"])
        self.assertEqual(self.ids()["products"]["glimmers_80"], 500)
        self.assertEqual(self.ids()["badges"]["b3"], 603)
        self.assertEqual([m["name"] for m in self.posts("developer-products")], ["Premium Lantern Pass"])
        self.assertEqual(len(self.posts("badges")), 3)

    def test_notes_are_kept_when_it_breaks_half_way(self):
        self.world.fail["POST /apis/assets"] = [(200, {"path": "operations/1"})]  # an operation that is not there
        self.assertFalse(self.run_tool(["audio"]))
        ids = self.ids()
        self.assertNotIn("effects", ids["audio"])
        self.assertIn("hearth", ids["audio"], "the rest goes on")
        self.assertTrue(self.run_tool(["audio"]))
        self.assertEqual(len(self.world.assets), 2, "hearth was not sent twice")

    def test_a_changed_file_is_sent_again(self):
        self.run_tool(["audio"])
        before = self.ids()["audio"]
        (self.root / "assets/audio/hearth.ogg").write_bytes(b"OggS a new tune")
        self.run_tool(["audio"])
        self.assertEqual(self.ids()["audio"]["effects"], before["effects"])
        self.assertNotEqual(self.ids()["audio"]["hearth"], before["hearth"])

    def test_what_moderation_turns_down_stays_out(self):
        self.world.moderation = "Rejected"
        self.assertFalse(self.run_tool(["images"]))
        self.assertEqual(self.ids()["images"], {})
        self.assertTrue(any("mona_lisa" in line and "turned" in line for line in self.lines), self.lines)

    def test_busy_roblox_is_asked_again(self):
        self.world.fail["POST /apis/developer-products"] = [(429, {}), (429, {})]
        self.world.fail["GET /apis/game-passes"] = [(503, {})]
        self.assertTrue(self.run_tool(["shop"]), self.lines)
        self.assertEqual(len(self.world.products), 2)

    def test_a_making_that_may_have_worked_is_not_repeated(self):
        self.world.fail["POST /apis/game-passes"] = [(504, {"message": "timed out"})]
        self.assertFalse(self.run_tool(["shop"]))
        self.assertEqual(len(self.posts("game-passes")), 1)
        self.assertEqual(len(self.ids()["products"]), 2, "the rest is kept")

    def test_a_key_without_the_permission(self):
        self.assertFalse(self.run_tool(key="wrong"))
        said = "\n".join(self.lines)
        self.assertIn("permission", said)
        self.assertIn("developer-product:write", said)
        self.assertNotIn("wrong", said, "never the key itself")

    def test_another_experience_starts_its_own_list(self):
        self.run_tool()
        notes = self.ids()
        notes["universe"] = 3
        (self.root / "tools/roblox_ids.json").write_text(json.dumps(notes))
        self.world.products, self.world.passes, self.world.badges = [], [], []
        self.world.free_badges = 5
        sent = len(self.world.assets)
        self.run_tool()
        self.assertEqual(len(self.world.products), 2)
        self.assertEqual(len(self.world.assets), sent, "sounds and pictures belong to the account")

    def test_writes_the_games_list(self):
        self.run_tool()
        text = (self.root / "src/shared/AssetIds.luau").read_text()
        self.assertTrue(text.startswith("--!strict\n"))
        self.assertIn(f"glimmers_80 = {self.ids()['products']['glimmers_80']},", text)
        self.assertIn(f"mona_lisa = {self.ids()['images']['mona_lisa']['id']},", text)

    def test_an_empty_list_is_what_the_repository_has(self):
        text = sync_roblox.asset_ids({})
        self.assertEqual(text, (HERE / "src/shared/AssetIds.luau").read_text())


if __name__ == "__main__":
    unittest.main()
