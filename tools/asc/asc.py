#!/usr/bin/env python3
"""App Store Connect API tasks of the app, with a team API key.

  python tools/asc/asc.py check                     # read only: key, bundle IDs, app record, asset packs, groups
  python tools/asc/asc.py upload-asset-pack build/asset-pack/model.aar [--wait]              # translation model
  python tools/asc/asc.py upload-asset-pack build/asset-pack/asr.aar --pack asr [--wait]   # speech models

The key comes from the environment: ASC_KEY_ID, ASC_ISSUER_ID and either ASC_KEY_P8 (the .p8 text) or
ASC_KEY_FILE (its path). Nothing secret is printed. Requires PyJWT with cryptography (requirements.txt).

upload-asset-pack follows "Uploading and versioning Apple hosted background assets" of the API documentation:
asset pack record (once), version record, upload reservation, the parts, commit, then (--wait) processing.
"""

import argparse
import hashlib
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

import jwt

API = "https://api.appstoreconnect.apple.com"
BUNDLE_ID = "ai.voxnexus.mt"
EXTENSION_ID = "ai.voxnexus.mt.downloader"
APP_GROUP = "group.ai.voxnexus.mt"
ASSET_PACK_IDS = ("model", "asr")  # AppleHostedModel.translation and .speech


class Asc:
    def __init__(self):
        key_id = os.environ.get("ASC_KEY_ID", "").strip()
        issuer = os.environ.get("ASC_ISSUER_ID", "").strip()
        key = os.environ.get("ASC_KEY_P8", "")
        if not key and os.environ.get("ASC_KEY_FILE"):
            with open(os.environ["ASC_KEY_FILE"], encoding="ascii") as f:
                key = f.read()
        if not (key_id and issuer and key.strip()):
            sys.exit("set ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_P8 or ASC_KEY_FILE")
        self.key_id, self.issuer, self.key = key_id, issuer, key
        self.token, self.expires = None, 0

    def _auth(self):
        now = int(time.time())
        if not self.token or now > self.expires - 60:
            self.expires = now + 15 * 60
            payload = {"iss": self.issuer, "iat": now, "exp": self.expires, "aud": "appstoreconnect-v1"}
            self.token = jwt.encode(payload, self.key, algorithm="ES256", headers={"kid": self.key_id, "typ": "JWT"})
        return "Bearer " + self.token

    def call(self, method, path, body=None, query=None):
        url = API + path
        if query:
            url += "?" + urllib.parse.urlencode(query)
        data = json.dumps(body).encode() if body is not None else None
        req = urllib.request.Request(url, data=data, method=method)
        req.add_header("Authorization", self._auth())
        if data is not None:
            req.add_header("Content-Type", "application/json")
        try:
            with urllib.request.urlopen(req, timeout=60) as r:
                raw = r.read()
        except urllib.error.HTTPError as e:
            detail = e.read().decode(errors="replace")
            try:
                errors = json.loads(detail).get("errors", [])
                detail = "; ".join(f"{x.get('status')} {x.get('code')}: {x.get('detail')}" for x in errors)
            except ValueError:
                pass
            raise SystemExit(f"{method} {path}: HTTP {e.code} {detail}")
        return json.loads(raw) if raw else {}


def find_app(asc, bundle_id):
    apps = asc.call("GET", "/v1/apps", query={"filter[bundleId]": bundle_id, "fields[apps]": "name,bundleId,sku"})
    for app in apps.get("data", []):
        if app["attributes"]["bundleId"] == bundle_id:
            return app
    return None


def check(asc, args):
    ok = True
    ids = asc.call("GET", "/v1/bundleIds", query={"filter[identifier]": f"{BUNDLE_ID},{EXTENSION_ID}",
                                                  "fields[bundleIds]": "identifier,seedId,platform"})
    found = {b["attributes"]["identifier"]: b["attributes"] for b in ids.get("data", [])}
    print("API key: works")
    for ident in (BUNDLE_ID, EXTENSION_ID):
        b = found.get(ident)
        if b:
            print(f"bundle ID {ident}: registered (team {b.get('seedId')}, {b.get('platform')})")
        else:
            print(f"bundle ID {ident}: not registered" + ("" if ident == EXTENSION_ID
                                                          else "  <- register it in Certificates, IDs & Profiles"))
            ok = ok and ident == EXTENSION_ID
    app = find_app(asc, BUNDLE_ID)
    if not app:
        print(f"app record for {BUNDLE_ID}: missing  <- create the app in App Store Connect")
        return 1
    a = app["attributes"]
    print(f"app record: \"{a['name']}\" (Apple ID {app['id']}, SKU {a.get('sku')})")
    packs = asc.call("GET", f"/v1/apps/{app['id']}/backgroundAssets",
                     query={"fields[backgroundAssets]": "assetPackIdentifier,archived,usedBytes"})
    if not packs.get("data"):
        print("asset packs: none yet")
    for pack in packs.get("data", []):
        a = pack["attributes"]
        print(f"asset pack {a['assetPackIdentifier']}: {a.get('usedBytes') or 0} bytes"
              + (", archived" if a.get("archived") else ""))
        versions = asc.call("GET", f"/v1/backgroundAssets/{pack['id']}/versions",
                            query={"include": "internalBetaRelease", "limit": 20})
        internal = {x["id"]: x["attributes"].get("state") for x in versions.get("included", [])
                    if x["type"] == "backgroundAssetVersionInternalBetaReleases"}
        for v in versions.get("data", []):
            rel = (v.get("relationships", {}).get("internalBetaRelease") or {}).get("data") or {}
            beta = internal.get(rel.get("id"), "-")
            attrs = v["attributes"]
            print(f"  version {attrs.get('version')}: {attrs.get('state')}, internal testing {beta}")
    groups = asc.call("GET", f"/v1/apps/{app['id']}/betaGroups", query={"fields[betaGroups]": "name,isInternalGroup"})
    internal = [g["attributes"]["name"] for g in groups.get("data", []) if g["attributes"].get("isInternalGroup")]
    print("internal TestFlight groups: " + (", ".join(internal) if internal else "none  <- create one in TestFlight"))
    print(f"app group {APP_GROUP}: not visible through the API; Xcode signing fails if it is not registered")
    return 0 if ok else 1


def upload_asset_pack(asc, args):
    path = args.file
    pack_ident = args.pack
    size = os.path.getsize(path)
    app = find_app(asc, BUNDLE_ID)
    if not app:
        sys.exit(f"no app record for {BUNDLE_ID}")
    packs = asc.call("GET", f"/v1/apps/{app['id']}/backgroundAssets",
                     query={"filter[assetPackIdentifier]": pack_ident})
    if packs.get("data"):
        pack_id = packs["data"][0]["id"]
    else:
        pack_id = asc.call("POST", "/v1/backgroundAssets", {"data": {
            "type": "backgroundAssets",
            "attributes": {"assetPackIdentifier": pack_ident},
            "relationships": {"app": {"data": {"type": "apps", "id": app["id"]}}},
        }})["data"]["id"]
        print(f"created asset pack {pack_ident}")
    version = asc.call("POST", "/v1/backgroundAssetVersions", {"data": {
        "type": "backgroundAssetVersions",
        "relationships": {"backgroundAsset": {"data": {"type": "backgroundAssets", "id": pack_id}}},
    }})["data"]
    print(f"asset pack {pack_ident}: version {version['attributes'].get('version')}")
    upload = asc.call("POST", "/v1/backgroundAssetUploadFiles", {"data": {
        "type": "backgroundAssetUploadFiles",
        "attributes": {"assetType": "ASSET", "fileName": os.path.basename(path), "fileSize": size},
        "relationships": {"backgroundAssetVersion": {"data": {"type": "backgroundAssetVersions",
                                                              "id": version["id"]}}},
    }})["data"]
    md5 = hashlib.md5()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            md5.update(chunk)
    ops = upload["attributes"]["uploadOperations"]
    with open(path, "rb") as f:
        for i, op in enumerate(ops, 1):
            f.seek(op["offset"])
            part = f.read(op["length"])
            put(op, part)
            print(f"part {i}/{len(ops)} uploaded ({op['length']} bytes)", flush=True)
    checksum = md5.hexdigest()
    asc.call("PATCH", f"/v1/backgroundAssetUploadFiles/{upload['id']}", {"data": {
        "type": "backgroundAssetUploadFiles",
        "id": upload["id"],
        "attributes": {"uploaded": True, "sourceFileChecksums": {"file": {"algorithm": "MD5", "hash": checksum}}},
    }})
    print(f"committed {os.path.basename(path)} ({size} bytes, md5 {checksum})")
    if not args.wait:
        return 0
    deadline = time.time() + args.timeout
    while time.time() < deadline:
        v = asc.call("GET", f"/v1/backgroundAssetVersions/{version['id']}")["data"]["attributes"]
        state = v.get("state")
        print(f"state: {state}", flush=True)
        if state == "COMPLETE":
            return 0
        if state == "FAILED":
            print(json.dumps(v.get("stateDetails"), indent=2))
            return 1
        time.sleep(30)
    print("still processing; App Store Connect sends an email when it is done")
    return 0


def put(op, data, attempts=4):
    for attempt in range(1, attempts + 1):
        req = urllib.request.Request(op["url"], data=data, method=op.get("method", "PUT"))
        for h in op.get("requestHeaders") or []:
            req.add_header(h["name"], h["value"])
        try:
            with urllib.request.urlopen(req, timeout=600) as r:
                r.read()
            return
        except (urllib.error.URLError, TimeoutError) as e:
            if attempt == attempts:
                raise SystemExit(f"upload of part at offset {op['offset']} failed: {e}")
            time.sleep(5 * attempt)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    sub.add_parser("check", help="read-only check of the key, bundle IDs, app record and asset packs")
    up = sub.add_parser("upload-asset-pack", help="upload an asset pack archive as the next version of its pack")
    up.add_argument("file", help="the .aar from scripts/make-asset-pack.sh or scripts/make-asr-asset-pack.sh")
    up.add_argument("--pack", choices=ASSET_PACK_IDS, default="model",
                    help="the asset pack ID of the archive: model (default) or asr")
    up.add_argument("--wait", action="store_true", help="wait until App Store Connect has processed it")
    up.add_argument("--timeout", type=int, default=3600, help="seconds to wait (default 3600)")
    args = p.parse_args()
    asc = Asc()
    return check(asc, args) if args.cmd == "check" else upload_asset_pack(asc, args)


if __name__ == "__main__":
    sys.exit(main())
