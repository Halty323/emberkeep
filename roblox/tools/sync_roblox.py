#!/usr/bin/env python3
"""Makes what Emberkeep sells and shows on Roblox, and notes the ids.

Through Open Cloud it makes the shop's products and the Founder's Pack, the
badges, and uploads the sounds and the paintings. What to make comes from the
game's own lists (tools/catalog.luau); pictures and sounds from assets/.

    lune run tools/catalog.luau > catalog.json
    ROBLOX_API_KEY=... ROBLOX_PLACE_ID=... python3 tools/sync_roblox.py catalog.json

The "Roblox shop, sounds and pictures" workflow runs it from the Actions tab.
It is safe to run again: what exists is found by its name or in
tools/roblox_ids.json, and only what is missing is made. It never changes or
deletes anything on Roblox, so a price you set in Creator Hub stays, and it
never spends Robux (badges are only made while the day's free ones last).
"""

import argparse
import hashlib
import json
import os
import pathlib
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

HERE = pathlib.Path(__file__).resolve().parent.parent
HOSTS = {
    "apis": "https://apis.roblox.com",
    "games": "https://games.roblox.com",
    "badges": "https://badges.roblox.com",
}
PARTS = ["shop", "badges", "audio", "images"]
KINDS = ["products", "passes", "badges", "audio", "images"]
SCOPES = {
    "products": "developer-product:read and developer-product:write",
    "passes": "game-pass:read and game-pass:write",
    "badges": "legacy-universe.badge:manage-and-spend-robux",
    "audio": "asset:read and asset:write",
    "images": "asset:read and asset:write",
}


class Refused(Exception):
    """Roblox said no. `status` is 0 when it could not be reached."""

    def __init__(self, status, text):
        super().__init__(text)
        self.status = status


def said(body):
    """The words in one of Roblox's error answers, whichever shape it has."""
    try:
        data = json.loads(body)
    except ValueError:
        return body.decode("utf-8", "replace").strip()[:200]
    if isinstance(data, dict):
        errors = data.get("errors")
        if isinstance(errors, list) and errors and isinstance(errors[0], dict):
            data = errors[0]
        for name in ("message", "errorMessage", "error"):
            if isinstance(data.get(name), str) and data[name]:
                return data[name][:200]
    return json.dumps(data)[:200]


class Roblox:
    def __init__(self, key, hosts=None, wait=time.sleep):
        self.key = key
        self.hosts = hosts or HOSTS
        self.wait = wait

    def call(self, host, path, query=None, fields=None, file=None):
        """GETs, or POSTs a form when given `fields`. `file` is (field, name, type, bytes)."""
        url = self.hosts[host] + path
        if query:
            url += "?" + urllib.parse.urlencode(query)
        headers, data = {"User-Agent": "emberkeep-sync"}, None
        if host == "apis":
            headers["x-api-key"] = self.key
        if fields is not None:
            mark = uuid.uuid4().hex
            data = b""
            for name, value in fields.items():
                data += f'--{mark}\r\nContent-Disposition: form-data; name="{name}"\r\n\r\n{value}\r\n'.encode()
            if file:
                field, name, kind, content = file
                data += (
                    f'--{mark}\r\nContent-Disposition: form-data; name="{field}"; filename="{name}"\r\n'
                    f"Content-Type: {kind}\r\n\r\n"
                ).encode()
                data += content + b"\r\n"
            data += f"--{mark}--\r\n".encode()
            headers["Content-Type"] = f"multipart/form-data; boundary={mark}"
        for attempt in range(6):
            if attempt:
                self.wait(2**attempt)
            try:
                with urllib.request.urlopen(urllib.request.Request(url, data, headers), timeout=120) as answer:
                    return json.loads(answer.read() or b"{}")
            except urllib.error.HTTPError as problem:
                refusal = Refused(problem.code, said(problem.read()))
                # Too fast: always worth another try. Anything else that may
                # have been carried out is not sent twice.
                again = problem.code == 429 or (problem.code >= 500 and data is None)
            except (urllib.error.URLError, OSError) as problem:
                refusal = Refused(0, str(problem))
                again = data is None
            if not again:
                break
        raise refusal

    def pages(self, host, path, name, token="pageToken", following="nextPageToken", **query):
        rows, at = [], None
        while True:
            answer = self.call(host, path, {**query, **({token: at} if at else {})})
            rows += answer.get(name) or []
            at = answer.get(following)
            if not at:
                return rows


class Files:
    def __init__(self, root=HERE, paintings=HERE.parent / "assets" / "paintings"):
        self.root, self.paintings = pathlib.Path(root), pathlib.Path(paintings)
        self.notes = self.root / "tools" / "roblox_ids.json"
        self.luau = self.root / "src" / "shared" / "AssetIds.luau"

    def icon(self, key):
        path = self.root / "assets" / "icons" / f"{key}.png"
        return path.name, "image/png", path.read_bytes()

    def asset(self, kind, key):
        if kind == "audio":
            path = self.root / "assets" / "audio" / f"{key}.ogg"
            return path.name, "audio/ogg", path.read_bytes()
        path = self.paintings / f"{key}.jpg"
        return path.name, "image/jpeg", path.read_bytes()


def asset_ids(notes):
    """AssetIds.luau, as the game reads it."""
    lines = [
        "--!strict",
        "-- Made by tools/sync_roblox.py, which creates these on Roblox and writes",
        '-- their ids here (README, "Shop, sounds and paintings"). Do not edit by',
        "-- hand: the next run would write over it. An empty table is fine: what has",
        "-- no id yet is left out of the game.",
        "",
        "export type Ids = { [string]: number }",
        "",
        "return {",
    ]
    for kind in KINDS:
        rows = notes.get(kind) or {}
        if not rows:
            lines.append(f"\t{kind} = {{}} :: Ids,")
            continue
        lines.append(f"\t{kind} = {{")
        for key in sorted(rows):
            value = rows[key]
            lines.append(f"\t\t{key} = {value['id'] if isinstance(value, dict) else value},")
        lines.append("\t} :: Ids,")
    return "\n".join([*lines, "}", ""])


def merge(notes, earlier):
    """Adds what an earlier run noted, in a pull request not merged yet."""
    same = notes.get("universe") in (None, earlier.get("universe"))
    out = dict(notes)
    if same and earlier.get("universe"):
        out["universe"] = earlier["universe"]
    for kind in KINDS:
        if kind in earlier and (same or kind in ("audio", "images")):
            out[kind] = {**notes.get(kind, {}), **earlier[kind]}
    return out


def sync(roblox, place, catalog, files, parts, say):
    """Makes what is missing. Returns whether nothing went wrong."""
    notes = json.loads(files.notes.read_text()) if files.notes.exists() else {}
    fine = True

    def keep():
        for kind in KINDS:
            notes.setdefault(kind, {})
        files.notes.write_text(json.dumps(notes, indent=2, sort_keys=True) + "\n")
        files.luau.write_text(asset_ids(notes))

    def trouble(what, kind, problem):
        nonlocal fine
        fine = False
        say(f"PROBLEM  {what}: {problem or 'no reason given'} (HTTP {problem.status})")
        if problem.status in (401, 403):
            say(f"         The API key may lack a permission. This needs {SCOPES[kind]}, for the Emberkeep experience.")

    try:
        universe = roblox.call("apis", f"/universes/v1/places/{place}/universe")["universeId"]
        if not universe:
            raise Refused(404, "no experience has this start place")
        owner = roblox.call("games", "/v1/games", {"universeIds": universe})["data"][0]["creator"]
    except (Refused, KeyError, IndexError, TypeError) as problem:
        say(f"PROBLEM  finding the experience of ROBLOX_PLACE_ID: {problem}")
        return False
    group = owner["type"] == "Group"
    if notes.get("universe") != universe:
        for kind in ("products", "passes", "badges"):
            notes[kind] = {}
        notes["universe"] = universe
    keep()

    def make_all(kind, there, make):
        """Notes what is there by name, and makes the rest."""
        names = {row["name"]: row for row in there}
        ids = {"products": "productId", "passes": "gamePassId", "badges": "id"}[kind]
        paid = []  # badges that are not free today, or were turned down
        for thing in catalog[kind]:
            key, name = thing["key"], thing["name"]
            if name in names:
                notes[kind][key] = names[name][ids]
                keep()
                continue
            if key in notes[kind]:
                continue  # renamed on Roblox since
            try:
                notes[kind][key] = make(thing)[ids]
            except Refused as problem:
                if kind == "badges" and problem.status == 400:
                    paid.append(f"{name}: {problem}")
                    continue
                trouble(f"making {name}", kind, problem)
                if problem.status in (401, 403):
                    return
                continue
            say(f"made     {name}")
            keep()
        if paid:
            say(f"badges   {len(paid)} badges left. Roblox gives a few free ones a day: run this again tomorrow. It said:")
            for line in paid:
                say(f"         {line}")

    def shop(kind, path, rows):
        def make(thing):
            fields = {name: thing[name] for name in ("name", "description", "price")}
            return roblox.call("apis", path, fields={**fields, "isForSale": "true"}, file=("imageFile", *files.icon(thing["key"])))

        try:
            there = roblox.pages("apis", f"{path}/creator", rows, pageSize=50)
        except Refused as problem:
            trouble(f"reading the {kind} there are", kind, problem)
            return
        make_all(kind, there, make)

    def badges():
        def make(thing):
            return roblox.call(
                "apis",
                f"/legacy-badges/v1/universes/{universe}/badges",
                fields={
                    "name": thing["name"],
                    "description": thing["description"],
                    "paymentSourceType": 2 if group else 1,
                    "expectedCost": 0,  # refused rather than paid for
                    "isActive": "true",
                    "idempotencyKey": uuid.uuid4(),
                },
                file=("files", *files.icon(thing["key"])),
            )

        try:
            there = roblox.pages(
                "badges", f"/v1/universes/{universe}/badges", "data", token="cursor", following="nextPageCursor", limit=100
            )
        except Refused as problem:
            trouble("reading the badges there are", "badges", problem)
            return
        make_all("badges", there, make)

    def upload(kind, key, name):
        nonlocal fine
        file = files.asset(kind, key)
        digest = hashlib.sha256(file[2]).hexdigest()[:16]
        if notes[kind].get(key, {}).get("sha") == digest:
            return True
        request = {
            "assetType": "Audio" if kind == "audio" else "Image",
            "displayName": f"Emberkeep {name}"[:50],
            "description": "For Emberkeep.",
            "creationContext": {"creator": {"groupId" if group else "userId": str(owner["id"])}},
        }
        try:
            answer = roblox.call("apis", "/assets/v1/assets", fields={"request": json.dumps(request)}, file=("fileContent", *file))
            for _ in range(40):
                if answer.get("done"):
                    break
                roblox.wait(3)
                answer = roblox.call("apis", f"/assets/v1/{answer['path']}") | {"path": answer["path"]}
        except Refused as problem:
            trouble(f"uploading {file[0]}", kind, problem)
            return problem.status not in (401, 403)
        made = answer.get("response") or {}
        if not made.get("assetId"):
            fine = False
            say(f"PROBLEM  uploading {file[0]}: {said(json.dumps(answer.get('error') or 'Roblox is still working on it').encode())}")
            return True
        if (made.get("moderationResult") or {}).get("moderationState") == "Rejected":
            fine = False
            say(f"PROBLEM  {file[0]} was turned down by Roblox's moderation. See Creator Hub for why.")
            return True
        notes[kind][key] = {"id": int(made["assetId"]), "sha": digest}
        keep()
        say(f"uploaded {file[0]}")
        return True

    if "shop" in parts:
        shop("products", f"/developer-products/v2/universes/{universe}/developer-products", "developerProducts")
        shop("passes", f"/game-passes/v1/universes/{universe}/game-passes", "gamePasses")
    if "badges" in parts:
        badges()
    if "audio" in parts:
        for name in catalog["audio"]:
            if not upload("audio", name, name):
                break
    if "images" in parts:
        for thing in catalog["images"]:
            if not upload("images", thing["key"], thing["name"]):
                break
    keep()
    for kind in KINDS:
        say(f"{kind:8} {len(notes[kind])} of {len(catalog[kind])} ready")
    return fine


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("catalog", help="what tools/catalog.luau printed")
    parser.add_argument("--only", choices=PARTS, action="append", help="one part, instead of all of them")
    parser.add_argument("--earlier", help="another roblox_ids.json, whose ids count too")
    args = parser.parse_args()
    key, place = os.environ.get("ROBLOX_API_KEY", "").strip(), os.environ.get("ROBLOX_PLACE_ID", "").strip()
    if not key or not place.isdigit():
        sys.exit("Set ROBLOX_API_KEY and ROBLOX_PLACE_ID (its number) first.")
    catalog = json.loads(pathlib.Path(args.catalog).read_text())
    files = Files()
    if args.earlier:
        notes = json.loads(files.notes.read_text()) if files.notes.exists() else {}
        files.notes.write_text(json.dumps(merge(notes, json.loads(pathlib.Path(args.earlier).read_text()))))
    sys.exit(0 if sync(Roblox(key), place, catalog, files, args.only or PARTS, print) else 1)


if __name__ == "__main__":
    main()
