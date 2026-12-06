#!/bin/bash
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
archive="$repo/build/Murmur.xcarchive"
SKIP_BENCH=0

for arg in "$@"; do
  case "$arg" in
    --skip-bench) SKIP_BENCH=1 ;;
    *) echo "Usage: $0 [--skip-bench]" >&2; exit 2 ;;
  esac
done

if [ "$SKIP_BENCH" -eq 0 ]; then
  echo "==> Step 1/3 Running full Murmur benchmark suite"
  bash "$repo/scripts/eval/benchmark.sh" --full --skip-release-build
fi

echo ""
echo "==> Step 2/3 Building Release archive (generic/platform=iOS)"
rm -rf "$archive"
xcodebuild archive \
  -project "$repo/Murmur.xcodeproj" \
  -scheme Murmur \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$archive" \
  -derivedDataPath "$repo/build/archive-derived" \
  > "$repo/build/archive.log" 2>&1 || {
    echo "Archive failed! Tail of build/archive.log:" >&2
    tail -n 40 "$repo/build/archive.log" >&2
    exit 1
  }

echo ""
echo "==> Step 3/3 Validating .xcarchive structure & App Store requirements"
app="$archive/Products/Applications/Murmur.app"
python3 - "$app" <<'PY'
import os, plistlib, subprocess, sys
from pathlib import Path

app = Path(sys.argv[1])
assert app.exists(), f"Missing {app}"

bundles = [
    ("Murmur.app", app),
    ("MurmurKeyboard.appex", app / "PlugIns/MurmurKeyboard.appex"),
    ("MurmurMessages.appex", app / "PlugIns/MurmurMessages.appex"),
    ("MurmurWidgets.appex", app / "PlugIns/MurmurWidgets.appex"),
]

errors = []
for name, b in bundles:
    if not b.exists():
        errors.append(f"Missing bundle: {name}")
        continue
    if not (b / "PrivacyInfo.xcprivacy").exists():
        errors.append(f"Missing PrivacyInfo.xcprivacy in {name}")
    plist = plistlib.loads((b / "Info.plist").read_bytes())
    ver = plist.get("CFBundleShortVersionString")
    build = plist.get("CFBundleVersion")
    print(f"  [OK] {name:24s} v{ver} ({build})  privacy=yes")

for name in ("Murmur.app", "PlugIns/MurmurKeyboard.appex", "PlugIns/MurmurMessages.appex"):
    b = app if name == "Murmur.app" else app / name
    for res in ("DeveloperTerms.txt", "BrandCasing.txt"):
        if not (b / res).exists():
            errors.append(f"Missing {res} in {name}")

app_plist = plistlib.loads((app / "Info.plist").read_bytes())
for key in ("NSMicrophoneUsageDescription", "NSSpeechRecognitionUsageDescription", "ITSAppUsesNonExemptEncryption", "UIRequiresFullScreen"):
    if key not in app_plist:
        errors.append(f"Missing {key} in Murmur.app/Info.plist")

models = app / "Frameworks/MurmurModels.framework/Models"
if not models.exists():
    errors.append("Missing bundled Models in MurmurModels.framework")

total_bytes = sum(f.stat().st_size for f in app.rglob("*") if f.is_file())
print(f"\n  Bundle size (uncompressed): {total_bytes / 1_048_576:.1f} MB")
if total_bytes > 4 * 1024 * 1024 * 1024:
    errors.append("App bundle exceeds 4 GB App Store limit")

if errors:
    print("\nARCHIVE VALIDATION FAILED:")
    for e in errors:
        print(f"  - {e}")
    sys.exit(1)

print("\nARCHIVE VALIDATION PASSED!")
print("Next: open build/Murmur.xcarchive in Xcode Organizer -> Distribute App -> App Store Connect")
PY
