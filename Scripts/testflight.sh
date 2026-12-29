#!/bin/bash
# Keep signing files and distribution logs off the checkout and out of artifacts.
set -euo pipefail
umask 077
: "${APP_ID:?Set APP_ID in the testflight environment}"
: "${GROUP_ID:?Set GROUP_ID in the testflight environment}"
: "${DEVELOPMENT_TEAM:?Set DEVELOPMENT_TEAM in the testflight environment}"
work=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/scrollsee.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
archive="$work/ScrollSee.xcarchive"
build="$((100 + GITHUB_RUN_NUMBER)).${GITHUB_RUN_ATTEMPT}"
export RELEASE_VERSION="${RELEASE_VERSION:-1.0}"
signing=(CODE_SIGNING_ALLOWED=NO)
upload=false
if [[ -n "${ASC_KEY_ID:-}${ASC_ISSUER_ID:-}${ASC_PRIVATE_KEY:-}" ]]; then
    : "${ASC_KEY_ID:?Missing ASC_KEY_ID}"
    : "${ASC_ISSUER_ID:?Missing ASC_ISSUER_ID}"
    : "${ASC_PRIVATE_KEY:?Missing ASC_PRIVATE_KEY}"
    [[ "$ASC_KEY_ID" =~ ^[A-Za-z0-9]+$ ]] || { echo 'Invalid ASC_KEY_ID'; exit 1; }
    key="$work/AuthKey_${ASC_KEY_ID}.p8"
    printf '%s\n' "$ASC_PRIVATE_KEY" | tr -d '\r' > "$key"
    unset ASC_PRIVATE_KEY
    openssl pkey -in "$key" -noout -passin pass: 2>/dev/null || {
        echo 'Invalid ASC_PRIVATE_KEY. Paste the entire multiline .p8 file.'; exit 1;
    }
    auth=(-allowProvisioningUpdates -authenticationKeyPath "$key"
          -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
    signing=(CODE_SIGN_STYLE=Automatic "${auth[@]}")
    upload=true
elif [[ "${GITHUB_EVENT_NAME:-}" == workflow_dispatch ]]; then
    echo '::error::Set ASC_KEY_ID, ASC_ISSUER_ID and ASC_PRIVATE_KEY before requesting an upload.'
    exit 1
fi

xcodebuild -quiet -project ScrollSee.xcodeproj -scheme ScrollSee -configuration Release \
    -destination 'generic/platform=iOS' -derivedDataPath "$work/DerivedData" \
    -archivePath "$archive" "APP_ID=$APP_ID" "GROUP_ID=$GROUP_ID" \
    "DEVELOPMENT_TEAM=$DEVELOPMENT_TEAM" "MARKETING_VERSION=$RELEASE_VERSION" "CURRENT_PROJECT_VERSION=$build" \
    "${signing[@]}" archive

python3 - "$archive" "$build" "$work/ExportOptions.plist" <<'PY'
import os, pathlib, plistlib, sys
app = pathlib.Path(sys.argv[1]) / 'Products/Applications/ScrollSee.app'
version = os.environ['RELEASE_VERSION']
for suffix in ('', 'Broadcast', 'Share'):
    bundle = app / 'PlugIns' / (suffix + '.appex') if suffix else app
    info = plistlib.loads((bundle / 'Info.plist').read_bytes())
    expected_id = os.environ['APP_ID'] + ('.' + suffix if suffix else '')
    if (info['CFBundleIdentifier'] != expected_id or info['SharedGroup'] != os.environ['GROUP_ID']
            or info['CFBundleVersion'] != sys.argv[2] or info['CFBundleShortVersionString'] != version
            or not (bundle / info['CFBundleExecutable']).is_file()):
        sys.exit(f'Invalid archive metadata for {bundle.name}')
options = dict(method='app-store-connect', destination='upload', signingStyle='automatic',
               teamID=os.environ['DEVELOPMENT_TEAM'], manageAppVersionAndBuildNumber=True,
               uploadSymbols=True)
pathlib.Path(sys.argv[3]).write_bytes(plistlib.dumps(options))
PY

if [[ "$upload" == false ]]; then
    echo '::warning::Unsigned archive verified. No TestFlight upload. Configure the three ASC secrets in testflight.'
    echo 'Unsigned archive verified. **Not uploaded** — see Docs/TestFlight.md.' >> "$GITHUB_STEP_SUMMARY"
    exit 0
fi
xcodebuild -quiet -exportArchive -archivePath "$archive" -exportPath "$work/export" \
    -exportOptionsPlist "$work/ExportOptions.plist" "${auth[@]}"
echo 'uploaded=true' >> "$GITHUB_OUTPUT"
