#!/bin/bash
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
archive="$repo/build/Murmur.xcarchive"
destination="${1:-upload}"

case "$destination" in
  upload|export) ;;
  *) echo "Usage: $0 [upload|export]" >&2; exit 2 ;;
esac

source "$HOME/.config/appstoreconnect/env"
key="$HOME/.config/appstoreconnect/AuthKey_${ASC_KEY_ID}.p8"
[ -f "$key" ] || { echo "Missing $key" >&2; exit 1; }
[ -d "$archive" ] || { echo "Missing $archive; run scripts/archive-release.sh first" >&2; exit 1; }

options="$repo/build/ExportOptions-$destination.plist"
cat > "$options" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>$destination</string>
  <key>teamID</key><string>34CC6R646C</string>
  <key>signingStyle</key><string>automatic</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>uploadSymbols</key><true/>
</dict>
</plist>
PLIST

env PATH=/usr/bin:/bin:/usr/sbin:/sbin xcodebuild -exportArchive \
  -archivePath "$archive" \
  -exportPath "$repo/build/export" \
  -exportOptionsPlist "$options" \
  -allowProvisioningUpdates \
  -authenticationKeyPath "$key" \
  -authenticationKeyID "$ASC_KEY_ID" \
  -authenticationKeyIssuerID "$ASC_ISSUER_ID"
