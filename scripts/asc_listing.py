import hashlib
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

import jwt

REPO = Path(__file__).resolve().parent.parent
BUNDLE_ID = "com.theovelikov.murmur"
API = "https://api.appstoreconnect.apple.com"

NAME = "Murmur: Private Voice to Text"
SUBTITLE = "Talk, then paste anywhere"
KEYWORDS = "dictation,dictate,speech,transcribe,transcription,keyboard,offline,memo,action button,notes"
PROMO = "Press the Action Button, talk, and paste. Murmur turns your voice into clean, punctuated text, and the speech recognition runs right on your iPhone."
PRIVACY_URL = "https://theovelikov.github.io/murmur/privacy.html"
SUPPORT_URL = "https://github.com/theovelikov/murmur/issues"
MARKETING_URL = "https://github.com/theovelikov/murmur"
COPYRIGHT = "2026 Theo Velikov"
CONTACT = {"contactFirstName": "Theo", "contactLastName": "Velikov", "contactEmail": "theo.velikov@gmail.com"}


def env():
    values = {}
    for line in (Path.home() / ".config/appstoreconnect/env").read_text().splitlines():
        if "=" in line:
            k, v = line.split("=", 1)
            values[k.strip()] = v.strip()
    return values


def token():
    e = env()
    key = (Path.home() / f".config/appstoreconnect/AuthKey_{e['ASC_KEY_ID']}.p8").read_text()
    now = int(time.time())
    return jwt.encode(
        {"iss": e["ASC_ISSUER_ID"], "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"},
        key,
        algorithm="ES256",
        headers={"kid": e["ASC_KEY_ID"], "typ": "JWT"},
    )


TOKEN = token()


def call(method, path, body=None):
    req = urllib.request.Request(
        path if path.startswith("http") else API + path,
        data=json.dumps(body).encode() if body is not None else None,
        method=method,
        headers={"Authorization": "Bearer " + TOKEN, "Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(req) as r:
            raw = r.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        raise SystemExit(f"{method} {path} -> {e.code}\n{e.read().decode()[:2000]}")


def patch(kind, ident, attributes=None, relationships=None):
    data = {"type": kind, "id": ident}
    if attributes:
        data["attributes"] = attributes
    if relationships:
        data["relationships"] = relationships
    return call("PATCH", f"/v1/{kind}/{ident}", {"data": data})


def description():
    text = (REPO / "docs/APP_STORE_RELEASE.md").read_text()
    block = text.split("- **Description:**", 1)[1].split("- **Keywords", 1)[0]
    lines = [re.sub(r"^\s*>\s?", "", line) for line in block.strip().splitlines()]
    return "\n".join(lines).strip()


def review_notes():
    text = (REPO / "docs/APP_STORE_RELEASE.md").read_text()
    block = text.split("## 5.", 1)[1].split("\n---", 1)[0]
    lines = [re.sub(r"^\s*>\s?", "", line) for line in block.splitlines() if line.lstrip().startswith(">")]
    return re.sub(r"\*\*|`", "", "\n".join(lines)).strip()


def app_id():
    apps = call("GET", f"/v1/apps?filter[bundleId]={BUNDLE_ID}")["data"]
    return apps[0]["id"]


def editable_app_info(app):
    infos = call("GET", f"/v1/apps/{app}/appInfos")["data"]
    return next(i for i in infos if i["attributes"].get("appStoreState") != "READY_FOR_SALE")


def editable_version(app):
    versions = call("GET", f"/v1/apps/{app}/appStoreVersions?filter[platform]=IOS")["data"]
    return next(v for v in versions if v["attributes"]["appStoreState"] in ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED"))


def set_app_info(app):
    info = editable_app_info(app)
    loc = call("GET", f"/v1/appInfos/{info['id']}/appInfoLocalizations")["data"][0]
    patch("appInfoLocalizations", loc["id"], {"name": NAME, "subtitle": SUBTITLE, "privacyPolicyUrl": PRIVACY_URL})
    patch("appInfos", info["id"], relationships={
        "primaryCategory": {"data": {"type": "appCategories", "id": "PRODUCTIVITY"}},
        "secondaryCategory": {"data": {"type": "appCategories", "id": "UTILITIES"}},
    })
    patch("apps", app, {"contentRightsDeclaration": "DOES_NOT_USE_THIRD_PARTY_CONTENT"})
    rating = call("GET", f"/v1/appInfos/{info['id']}/ageRatingDeclaration")["data"]
    answers = {}
    for field, value in rating["attributes"].items():
        if field in ("kidsAgeBand", "ageRatingOverride", "ageRatingOverrideV2", "koreaAgeRatingOverride", "developerAgeRatingInfoUrl", "gracRatingClassificationNumber"):
            continue
        answers[field] = False if field in BOOLEAN_RATINGS or isinstance(value, bool) else "NONE"
    patch("ageRatingDeclarations", rating["id"], answers)
    print("app info, categories, content rights, age rating set")


BOOLEAN_RATINGS = {
    "gambling", "unrestrictedWebAccess", "lootBox", "messagingAndChat", "parentalControls",
    "ageAssurance", "userGeneratedContent", "advertising", "healthOrWellnessTopics", "seventeenPlus",
    "datingAndRelationships", "sharedLocation", "socialMedia", "socialMediaAgeRestricted",
}


def set_version(app):
    version = editable_version(app)
    patch("appStoreVersions", version["id"], {"copyright": COPYRIGHT})
    loc = call("GET", f"/v1/appStoreVersions/{version['id']}/appStoreVersionLocalizations")["data"][0]
    patch("appStoreVersionLocalizations", loc["id"], {
        "description": description(),
        "keywords": KEYWORDS,
        "promotionalText": PROMO,
        "supportUrl": SUPPORT_URL,
        "marketingUrl": MARKETING_URL,
    })
    detail = call("GET", f"/v1/appStoreVersions/{version['id']}/appStoreReviewDetail")["data"]
    attributes = {**CONTACT, "demoAccountRequired": False, "notes": review_notes()}
    phone = os.environ.get("ASC_CONTACT_PHONE")
    if phone:
        attributes["contactPhone"] = phone
    if detail:
        patch("appStoreReviewDetails", detail["id"], attributes)
    else:
        call("POST", "/v1/appStoreReviewDetails", {"data": {
            "type": "appStoreReviewDetails",
            "attributes": attributes,
            "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": version["id"]}}},
        }})
    print("version text, keywords, review notes set")
    return version, loc


def set_free(app):
    points = call("GET", f"/v1/apps/{app}/appPricePoints?filter[territory]=USA&limit=200")["data"]
    free = next(p for p in points if float(p["attributes"]["customerPrice"]) == 0)
    call("POST", "/v1/appPriceSchedules", {
        "data": {
            "type": "appPriceSchedules",
            "relationships": {
                "app": {"data": {"type": "apps", "id": app}},
                "baseTerritory": {"data": {"type": "territories", "id": "USA"}},
                "manualPrices": {"data": [{"type": "appPrices", "id": "${free}"}]},
            },
        },
        "included": [{
            "type": "appPrices",
            "id": "${free}",
            "attributes": {"startDate": None},
            "relationships": {"appPricePoint": {"data": {"type": "appPricePoints", "id": free["id"]}}},
        }],
    })
    print("price set to free")


def upload_screenshots(loc):
    sets = call("GET", f"/v1/appStoreVersionLocalizations/{loc['id']}/appScreenshotSets")["data"]
    target = next((s for s in sets if s["attributes"]["screenshotDisplayType"] == "APP_IPHONE_67"), None)
    if target is None:
        target = call("POST", "/v1/appScreenshotSets", {"data": {
            "type": "appScreenshotSets",
            "attributes": {"screenshotDisplayType": "APP_IPHONE_67"},
            "relationships": {"appStoreVersionLocalization": {"data": {"type": "appStoreVersionLocalizations", "id": loc["id"]}}},
        }})["data"]
    existing = call("GET", f"/v1/appScreenshotSets/{target['id']}/appScreenshots")["data"]
    if existing:
        print(f"{len(existing)} screenshots already there")
        return
    for path in sorted((REPO / "docs/screenshots").glob("*.png")):
        data = path.read_bytes()
        shot = call("POST", "/v1/appScreenshots", {"data": {
            "type": "appScreenshots",
            "attributes": {"fileName": path.name, "fileSize": len(data)},
            "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": target["id"]}}},
        }})["data"]
        for op in shot["attributes"]["uploadOperations"]:
            chunk = data[op["offset"]:op["offset"] + op["length"]]
            headers = {h["name"]: h["value"] for h in op["requestHeaders"]}
            urllib.request.urlopen(urllib.request.Request(op["url"], data=chunk, method=op["method"], headers=headers))
        patch("appScreenshots", shot["id"], {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()})
        print("uploaded", path.name)


def attach_build(app, version):
    builds = call("GET", f"/v1/builds?filter[app]={app}&sort=-uploadedDate&limit=1")["data"]
    if not builds:
        print("no build yet")
        return
    build = builds[0]
    state = build["attributes"]["processingState"]
    print("build", build["attributes"]["version"], state)
    if state != "VALID":
        return
    call("PATCH", f"/v1/appStoreVersions/{version['id']}/relationships/build", {"data": {"type": "builds", "id": build["id"]}})
    print("build attached to version")


def main():
    app = app_id()
    steps = sys.argv[1:] or ["info", "version", "price", "screenshots", "build"]
    version = loc = None
    if "info" in steps:
        set_app_info(app)
    if {"version", "screenshots", "build"} & set(steps):
        version, loc = set_version(app) if "version" in steps else (editable_version(app), None)
        if loc is None:
            loc = call("GET", f"/v1/appStoreVersions/{version['id']}/appStoreVersionLocalizations")["data"][0]
    if "price" in steps:
        set_free(app)
    if "screenshots" in steps:
        upload_screenshots(loc)
    if "build" in steps:
        attach_build(app, version)


if __name__ == "__main__":
    main()
