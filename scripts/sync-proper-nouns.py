#!/usr/bin/env python3
"""Sync unambiguous brand/product proper-noun casings from simple-icons and cspell-dicts.

Outputs Core/BrandCasing.txt for O(1) local TermCasing (casing-only, NOT CTC acoustic boosting)
so common English words can never be hijacked while tech/consumer brands get exact official casing.
"""
import json
import re
import sys
import urllib.request
from pathlib import Path

SIMPLE_ICONS_URL = "https://raw.githubusercontent.com/simple-icons/simple-icons/master/data/simple-icons.json"
CSPELL_COMPANIES_URL = "https://raw.githubusercontent.com/streetsidesoftware/cspell-dicts/main/dictionaries/companies/src/companies.txt"

# Everyday words, acronyms, or ambiguous brand names that must NEVER be unconditionally recased
# (these belong in Cleanup.contextualTerms where Haiku uses sentence context instead).
BLOCKLIST = {
    "apple", "cursor", "linear", "stripe", "notion", "slack", "discord", "target", "chase",
    "uber", "oracle", "signal", "spark", "mint", "square", "block", "box", "zoom", "teams",
    "prime", "steam", "brave", "safari", "chrome", "edge", "opera", "arc", "whisper", "meta",
    "delta", "united", "visa", "master", "shell", "ford", "dodge", "ram", "coach", "gap",
    "guess", "vans", "crocs", "ring", "nest", "hue", "echo", "bun", "deno", "neon", "convex",
    "clerk", "resend", "modal", "railway", "render", "sonnet", "haiku", "opus", "swift",
    "rust", "dart", "ruby", "perl", "scala", "julia", "crystal", "elixir", "amber", "ember",
    "meteor", "ionic", "expo", "flask", "echo", "fiber", "rocket", "diesel", "prism", "prisma",
    "drizzle", "turbo", "vite", "rollup", "parcel", "gulp", "grunt", "bower", "yarn", "pnpm",
    "make", "cmake", "ninja", "bazel", "buck", "pants", "loom", "miro", "pitch", "gamma",
    "craft", "bear", "things", "drafts", "spark", "canary", "newton", "tempo", "front",
    "drift", "intercom", "segment", "amplitude", "heap", "mixpanel", "clarity", "hotjar",
    "pulse", "status", "launch", "atlas", "compass", "realm", "stitch", "charts", "realm",
    "mirror", "frame", "framer", "sketch", "abstract", "zeplin", "principle", "origami",
    "medium", "ghost", "anchor", "pocket", "kindle", "audible", "prime", "paramount", "peacock",
    "discovery", "history", "lifetime", "oxygen", "bravo", "syfy", "vice", "vox", "slate",
    "salon", "wired", "verge", "polygon", "curbed", "eater", "racked", "thrillist", "bustle",
    "chase", "ally", "chime", "current", "step", "stash", "acorns", "robinhood", "public",
    "affirm", "klarna", "afterpay", "bolt", "fast", "checkout", "paddle", "chargebee",
    "wise", "mercury", "ramp", "brex", "carta", "gusto", "rippling", "deel", "remote",
    "lattice", "culture", "lever", "greenhouse", "ashby", "gem", "dovetail", "maze",
    "academia", "advent", "agenda", "alchemy", "alchemy", "amnesty", "analytics", "android",
    "anthropic", "arcade", "arena", "ascent", "aspect", "atomic", "aurora", "avatar",
    "vanta", "drata", "sprinto", "secureframe", "lacework", "snyk", "wiz", "orca",
    "ok", "go", "c", "r", "d", "v", "x", "q", "ai", "ml", "ui", "ux", "id", "os", "io",
    "app", "web", "net", "dev", "pro", "plus", "max", "mini", "air", "one", "two", "three",
    "four", "five", "six", "seven", "eight", "nine", "ten", "zero", "free", "open", "live",
    "play", "game", "games", "music", "video", "photo", "photos", "cloud", "drive", "mail",
    "docs", "sheets", "slides", "forms", "sites", "meet", "chat", "voice", "maps", "earth",
    "books", "news", "store", "pay", "wallet", "pass", "tv", "home", "watch", "fit", "health",
    "todo", "notes", "reminders", "calendar", "contacts", "files", "finder", "terminal",
    "code", "studio", "server", "client", "desktop", "mobile", "browser", "search", "engine",
    "data", "base", "flow", "work", "space", "hub", "lab", "labs", "forge", "craft", "build",
    "ship", "deploy", "host", "pages", "workers", "edge", "mesh", "grid", "core", "kit",
    "sdk", "api", "cli", "ide", "vm", "db", "sql", "xml", "css", "html", "http", "https",
    "ssh", "ftp", "dns", "vpn", "cdn", "sso", "jwt", "tls", "ssl", "tcp", "udp", "ip",
    "mac", "win", "nix", "gnu", "bsd", "iso", "arm", "amd", "ati", "ibm", "sap", "hp",
    "ge", "gm", "bp", "bt", "ee", "o2", "lg", "sk", "ea", "2k", "3m", "42",
    "ebay",  # handled explicitly below if desired, wait eBay is great!
}
BLOCKLIST.discard("ebay")

# High-value canonical brand casings to always guarantee even if upstream format varies
GUARANTEED = [
    "1Password", "AirPods", "AppStore", "BigQuery", "Bitbucket", "ChatGPT", "ClickHouse",
    "Cloudflare", "CodePen", "CodeSandbox", "CoreML", "DataDog", "DeepSeek", "DocuSign",
    "DoorDash", "DuckDB", "eBay", "FaceTime", "FastAPI", "GitHub", "GitLab", "GoFundMe",
    "GraphQL", "GrubHub", "HubSpot", "iCloud", "iMessage", "iOS", "iPad", "iPadOS", "iPhone",
    "JavaScript", "JetBrains", "LaunchDarkly", "LinkedIn", "MacBook", "macOS", "MailChimp",
    "MongoDB", "MySQL", "Next.js", "Node.js", "OneDrive", "OneNote", "OpenAI", "OpenTelemetry",
    "PagerDuty", "PayPal", "PlayStation", "PostHog", "PostgreSQL", "PowerPoint", "PyTorch",
    "QuickBooks", "ReactNative", "SharePoint", "SoundCloud", "SpaceX", "StackBlitz",
    "StackOverflow", "StubHub", "SwiftUI", "TensorFlow", "TikTok", "TripAdvisor", "TypeScript",
    "visionOS", "watchOS", "WebAssembly", "WebKit", "WhatsApp", "WhisperKit", "WordPress",
    "YouTube",
]
# Prefer canonical official spellings where simple-icons has exact ones
PREFERRED_OVERRIDE = {
    "datadog": "Datadog",
    "grubhub": "Grubhub",
    "mailchimp": "Mailchimp",
    "appstore": "App Store",
    "stackoverflow": "Stack Overflow",
    "reactnative": "React Native",
    "coreml": "Core ML",
}


def load_english_words() -> set[str]:
    words = set()
    for p in ("/usr/share/dict/words", "/usr/share/dict/web2"):
        path = Path(p)
        if path.exists():
            for line in path.read_text(errors="ignore").splitlines():
                w = line.strip().lower()
                if w:
                    words.add(w)
    # Add common plurals/inflections of dictionary words
    extra = set()
    for w in list(words):
        if len(w) >= 3:
            extra.add(w + "s")
            extra.add(w + "es")
            extra.add(w + "ed")
            extra.add(w + "ing")
    words |= extra
    return words


def has_internal_brand_casing(term: str) -> bool:
    """True for CamelCase / PascalCamel / iPrefix / digit+Letter / .js style brand names."""
    if "." in term and any(c.isalpha() for c in term):
        return True
    # e.g. iPhone, eBay, macOS, GitHub, YouTube, OpenAI, PyTorch, 1Password
    if len(term) >= 2 and term[0].islower() and any(c.isupper() for c in term[1:]):
        return True
    if any(c.isdigit() for c in term) and any(c.isupper() for c in term):
        return True
    # Internal uppercase after a lowercase letter (e.g. GitHub, YouTube, DoorDash, ChatGPT)
    for a, b in zip(term, term[1:]):
        if a.islower() and b.isupper():
            return True
    return False


def is_clean_single_brand(term: str, english: set[str], allow_title_case: bool = False) -> bool:
    if not term or " " in term:
        return False
    if len(term) < 4 or len(term) > 28:
        return False
    # Only clean ASCII word/dot/hyphen/apostrophe characters
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9.\-']*[A-Za-z0-9]", term):
        return False
    # Reject ALL-CAPS acronyms (handled explicitly in DeveloperTerms.txt to avoid false caps)
    if term.isupper():
        return False
    low = term.lower()
    if low in BLOCKLIST or low in english:
        return False
    if has_internal_brand_casing(term):
        if "." in term:
            suffix = term.rsplit(".", 1)[-1].lower()
            if suffix not in {"js", "ts", "io", "net", "py", "rs", "ml", "ai"}:
                return False
        return True
    if allow_title_case and re.fullmatch(r"[A-Z][a-z]{4,24}", term):
        return True
    return False


def fetch_json(url: str):
    req = urllib.request.Request(url, headers={"User-Agent": "murmur-vocab-sync"})
    with urllib.request.urlopen(req, timeout=20) as resp:
        return json.loads(resp.read().decode("utf-8"))


def fetch_lines(url: str) -> list[str]:
    req = urllib.request.Request(url, headers={"User-Agent": "murmur-vocab-sync"})
    with urllib.request.urlopen(req, timeout=20) as resp:
        return resp.read().decode("utf-8").splitlines()


def main():
    repo = Path(__file__).resolve().parent.parent
    out_path = repo / "Core" / "BrandCasing.txt"
    english = load_english_words()
    print(f"Loaded {len(english):,} English dictionary entries for collision filtering")

    candidates: dict[str, str] = {}

    # 1. simple-icons
    icons = fetch_json(SIMPLE_ICONS_URL)
    items = icons if isinstance(icons, list) else icons.get("icons", [])
    si_kept = 0
    for item in items:
        title = (item.get("title") or "").strip()
        if is_clean_single_brand(title, english, allow_title_case=True):
            candidates[title.lower()] = title
            si_kept += 1
    print(f"simple-icons: kept {si_kept} unambiguous brand-cased terms from {len(items)}")

    # 2. cspell-dicts companies
    comp_lines = fetch_lines(CSPELL_COMPANIES_URL)
    cs_kept = 0
    for line in comp_lines:
        term = line.strip()
        if not term or term.startswith("#"):
            continue
        if is_clean_single_brand(term, english) and term.lower() not in candidates:
            candidates[term.lower()] = term
            cs_kept += 1
    print(f"cspell companies: added {cs_kept} additional unambiguous brand-cased terms from {len(comp_lines)}")

    # 3. Apply guaranteed core brands & preferred overrides
    for term in GUARANTEED:
        low = term.lower()
        if low in PREFERRED_OVERRIDE:
            continue
        if " " not in term:
            candidates[low] = term
    for low, canonical in PREFERRED_OVERRIDE.items():
        if " " not in canonical:
            candidates[low] = canonical
        else:
            candidates.pop(low, None)

    ordered = sorted(candidates.values(), key=lambda s: s.lower())
    out_path.write_text("\n".join(ordered) + "\n", encoding="utf-8")
    print(f"Wrote {len(ordered)} brand-casing terms to {out_path}")
    print("Sample:", ", ".join(ordered[:25]))


if __name__ == "__main__":
    main()
