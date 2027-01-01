#!/usr/bin/env bash
# The same complete validation runs on ordinary macOS CI and the release Runner.
set -euo pipefail
major=${1:?expected iOS SDK major required}
xcodebuild -version
swift --version
sdk=$(xcrun --sdk iphonesimulator --show-sdk-version)
[[ "${sdk%%.*}" == "$major" ]]
if command -v ffmpeg >/dev/null; then
    SCROLLSEE_AV_TEST=1 SCROLLSEE_FFMPEG="$(command -v ffmpeg)" swift test
else
    swift test
fi
xcodebuild -project ScrollSee.xcodeproj -scheme ScrollSee -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/scrollsee-validation CODE_SIGNING_ALLOWED=NO build
python3 - <<'PY'
import pathlib, plistlib
app = pathlib.Path('/tmp/scrollsee-validation/Build/Products/Debug-iphonesimulator/ScrollSee.app')
share = app / 'PlugIns/Share.appex'
with (share / 'Info.plist').open('rb') as f:
    info = plistlib.load(f)
with (app / 'Info.plist').open('rb') as f:
    main = plistlib.load(f)
extension = info['NSExtension']
assert extension['NSExtensionPointIdentifier'] == 'com.apple.share-services'
assert extension['NSExtensionPrincipalClass'].endswith('.ShareViewController')
assert extension['NSExtensionAttributes']['NSExtensionActivationRule']['NSExtensionActivationSupportsWebURLWithMaxCount'] == 1
assert info['SharedGroup'] == main['SharedGroup']
assert (share / info['CFBundleExecutable']).is_file()
PY
# Keep stable iOS 26 selection unchanged; for iOS 27 choose the exact SDK
# runtime and prefer iPhone 17 (regular portrait layout, not a foldable).
runtime=".iOS-${sdk//./-}"
device=$(xcrun simctl list devices available -j | jq -er --arg major "$major" --arg runtime "$runtime" '
    [.devices | to_entries[] |
      select(if $major == "27" then (.key | endswith($runtime)) else (.key | contains(".iOS-26-")) end) |
      .value[] | select(.isAvailable and (.name | startswith("iPhone")))] |
    (map(select($major == "27" and .name == "iPhone 17")) +
     map(select(.name | test("^iPhone [0-9]+( Pro)?$"))) + .) |
    first.udid')
xcrun simctl list devices available | grep -F "$device"
xcrun simctl bootstatus "$device" -b
# Capture only the app's native navigation diagnostics when a UI test fails.
if ! xcodebuild -project ScrollSee.xcodeproj -scheme ScrollSee -destination "platform=iOS Simulator,id=$device" -derivedDataPath /tmp/scrollsee-validation -resultBundlePath "$RUNNER_TEMP/scrollsee-ui.xcresult" -only-testing:ScrollSeeUITests/TutorialTests/testWebCaptureAndFrames -only-testing:ScrollSeeUITests/TutorialTests/testAppearanceSwitchPersists -only-testing:ScrollSeeUITests/TutorialTests/testDeletePreviewConfirmsAndRemovesRecent -only-testing:ScrollSeeUITests/TutorialTests/testEdgeSwipeClosesPresentedScreens -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO test; then
    xcrun simctl spawn "$device" log show --last 10m --style compact --predicate 'subsystem == "com.holly.ScrollSee" AND category == "NativePageBack"' || true
    exit 1
fi
