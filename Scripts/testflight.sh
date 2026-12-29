#!/bin/bash
# Run on a fresh GitHub-hosted macOS runner. Never upload signing files or logs.
set -euo pipefail
umask 077
if [[ "${GITHUB_ACTIONS:-}" != true ||
      ! "${GITHUB_REF:-}" =~ ^refs/tags/testflight-[0-9]{8}-[0-9]+$ ]] ||
   [[ "${GITHUB_EVENT_NAME:-}" != push && ( "${GITHUB_EVENT_NAME:-}" != workflow_dispatch || "${TESTFLIGHT_EXPLICIT_REQUEST:-}" != true ) ]]; then
    echo '::error::TestFlight requires a testflight-YYYYMMDD-N tag push or an explicit tag dispatch.'
    exit 1
fi
work=$(mktemp -d "$RUNNER_TEMP/scrollsee.XXXXXXXX")
archive="$work/ScrollSee.xcarchive"
keychain="$work/signing.keychain-db"
profiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
cleanup() {
    if [[ -e "$keychain" ]]; then security delete-keychain "$keychain" >/dev/null 2>&1 || true; fi
    if [[ -f "$work/installed" ]]; then
        while IFS= read -r id; do rm -f "$profiles/$id.mobileprovision"; done < "$work/installed"
    fi
    rm -rf "$work"
}
trap cleanup EXIT

for name in APP_ID GROUP_ID DEVELOPMENT_TEAM ASC_KEY_ID ASC_ISSUER_ID ASC_PRIVATE_KEY \
            DIST_P12_BASE64 DIST_P12_PASSWORD PROFILE_APP_BASE64 PROFILE_BROADCAST_BASE64 PROFILE_SHARE_BASE64; do
    if [[ -z "${!name:-}" ]]; then
        echo "::error::Missing testflight environment secret $name. Set it and re-run failed jobs."
        exit 1
    fi
done
[[ "$ASC_KEY_ID" =~ ^[A-Za-z0-9]+$ ]] || exit 1
export RELEASE_VERSION="${RELEASE_VERSION:-1.0}"
build="$((100 + GITHUB_RUN_NUMBER)).${GITHUB_RUN_ATTEMPT}"
key="$work/AuthKey_${ASC_KEY_ID}.p8"
printf '%s\n' "$ASC_PRIVATE_KEY" | tr -d '\r' > "$key"
unset ASC_PRIVATE_KEY
openssl pkey -in "$key" -noout -passin pass: 2>/dev/null || { echo '::error::Invalid ASC_PRIVATE_KEY'; exit 1; }

# Only the runner gets the certificate. No cloud provisioning or certificate rotation.
pass=$(openssl rand -hex 32)
security create-keychain -p "$pass" "$keychain"
security set-keychain-settings -lut 3600 "$keychain"
security unlock-keychain -p "$pass" "$keychain"
printf '%s' "$DIST_P12_BASE64" | base64 -D > "$work/distribution.p12"
security import "$work/distribution.p12" -k "$keychain" -P "$DIST_P12_PASSWORD" -T /usr/bin/codesign -T /usr/bin/security > "$work/import.log" 2>&1 || {
    echo '::error::Check the distribution P12 and its password.'; exit 1;
}
unset DIST_P12_BASE64 DIST_P12_PASSWORD
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$pass" "$keychain" > "$work/partition.log" 2>&1
security list-keychains -d user -s "$keychain" "$HOME/Library/Keychains/login.keychain-db"
unset pass
security find-identity -v -p codesigning "$keychain" > "$work/identities"
mkdir -p "$profiles"
python3 Scripts/signing-profiles.py "$work" "$profiles"
unset PROFILE_APP_BASE64 PROFILE_BROADCAST_BASE64 PROFILE_SHARE_BASE64

# Only report fixed categories and source locations, never raw Xcode messages.
diagnose() {
    python3 - "$1" <<'PYTHON'
import pathlib, re, sys
log = pathlib.Path(sys.argv[1]).read_text(errors='replace')
terms = ('no profiles for', 'no profile for team', 'matching', 'not found', 'does not match', 'requires a provisioning profile', 'provisioning profile',
         'signing certificate', 'conflicting provisioning', 'private key', 'entitlement',
         'app groups', 'doesn’t include', 'doesn’t support', 'expired', 'team',
         'code signing', 'codesign', 'errsecinternalcomponent', 'bundle identifier',
         'asset catalog', 'app icon', 'info.plist', 'multiple commands produce',
         'build input file', 'swiftcompile', 'swift compiler', 'linker command',
         'validation failed', 'authentication', 'agreement', 'version', 'permission denied')
for line in log.splitlines():
    if 'error:' in line.lower() or 'failed with' in line.lower():
        print('Diagnostic:', ', '.join(t for t in terms if t in line.lower()) or 'unclassified')
        for target in ('ScrollSee', 'Share', 'Broadcast'):
            if f"target '{target}'" in line:
                print('Target:', target)
        for name, location in re.findall(r'/([A-Za-z0-9_]+[.]swift):(\d+:\d+)', line):
            if any(pathlib.Path('.').rglob(name)):
                print('Source:', name, location)
PYTHON
}

if ! xcodebuild -quiet -project ScrollSee.xcodeproj -scheme ScrollSee -configuration Release \
    -destination 'generic/platform=iOS' -derivedDataPath "$work/DerivedData" \
    -archivePath "$archive" "APP_ID=$APP_ID" "GROUP_ID=$GROUP_ID" \
    "DEVELOPMENT_TEAM=$DEVELOPMENT_TEAM" "MARKETING_VERSION=$RELEASE_VERSION" "CURRENT_PROJECT_VERSION=$build" \
    -xcconfig "$work/Signing.xcconfig" archive > "$work/archive.log" 2>&1; then
    diagnose "$work/archive.log"
    echo '::error::Distribution archive failed.'
    exit 1
fi
python3 - "$archive" "$build" <<'PY'
import os, pathlib, plistlib, sys
app = pathlib.Path(sys.argv[1]) / 'Products/Applications/ScrollSee.app'
for suffix in ('', 'Broadcast', 'Share'):
    bundle = app / 'PlugIns' / (suffix + '.appex') if suffix else app
    info = plistlib.loads((bundle / 'Info.plist').read_bytes())
    sdk = info.get('DTSDKName', '').removeprefix('iphoneos').split('.')[0]
    if not sdk.isdigit() or int(sdk) < 27:
        sys.exit(f'{bundle.name} requires the iOS 27 SDK or newer (ITMS-90725).')
    if not suffix and info.get('ITSAppUsesNonExemptEncryption') is not False:
        sys.exit('Review the export compliance declaration in the archived app before uploading.')
    expected = os.environ['APP_ID'] + ('.' + suffix if suffix else '')
    if (info['CFBundleIdentifier'] != expected or info['SharedGroup'] != os.environ['GROUP_ID']
            or info['CFBundleVersion'] != sys.argv[2] or info['CFBundleShortVersionString'] != os.environ['RELEASE_VERSION']
            or not (bundle / info['CFBundleExecutable']).is_file()):
        sys.exit(f'Invalid archive metadata for {bundle.name}')
PY

if ! xcodebuild -quiet -exportArchive -archivePath "$archive" -exportPath "$work/export" \
    -exportOptionsPlist "$work/ExportOptions.plist" -authenticationKeyPath "$key" \
    -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID" > "$work/export.log" 2>&1; then
    echo '::error::TestFlight export or upload failed. Check Apple delivery status before retrying.'
    diagnose "$work/export.log"
    grep -Eo '(ITMS-[0-9]+|HTTP [45][0-9]{2})' "$work/export.log" | sort -u || true
    exit 1
fi
echo "Version $RELEASE_VERSION ($build) uploaded to TestFlight." >> "$GITHUB_STEP_SUMMARY"
echo 'uploaded=true' >> "$GITHUB_OUTPUT"
