#!/bin/bash
set -euo pipefail
TARGET="${1:?Specify FloatWebApp or FloatWebPiP}"
case "$TARGET" in
    FloatWebApp) BUNDLE_ID=com.yg.floatweb ;;
    FloatWebPiP) BUNDLE_ID=com.yg.floatweb.pip ;;
    *) echo "Unknown target: $TARGET" >&2; exit 2 ;;
esac
mkdir -p build
SIMULATOR_ID="$(python3 - <<'PY'
import json, subprocess
all_devices = json.loads(subprocess.check_output(['xcrun', 'simctl', 'list', 'devices', 'available', '--json']))['devices']
for runtime, devices in reversed(sorted(all_devices.items())):
    if '.iOS-' not in runtime:
        continue
    for device in devices:
        if device.get('isAvailable') and device['name'].startswith('iPhone'):
            print(device['udid'])
            raise SystemExit(0)
raise SystemExit('No available iPhone simulator runtime')
PY
)"
echo "Running $TARGET startup checks on simulator $SIMULATOR_ID"
xcrun simctl bootstatus "$SIMULATOR_ID" -b
xcodebuild test \
    -project FloatWebApp.xcodeproj \
    -scheme "$TARGET" \
    -destination "platform=iOS Simulator,id=$SIMULATOR_ID" \
    -configuration Debug \
    -derivedDataPath build/SimulatorDerivedData \
    -resultBundlePath "build/${TARGET}Startup.xcresult" \
    -parallel-testing-enabled NO \
    ARCHS="$(uname -m)" \
    ONLY_ACTIVE_ARCH=YES \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGN_IDENTITY="" \
    COMPILER_INDEX_STORE_ENABLE=NO \
    | tee "build/${TARGET}Startup.log"
xcrun simctl launch "$SIMULATOR_ID" "$BUNDLE_ID"
sleep 2
xcrun simctl io "$SIMULATOR_ID" screenshot "build/${TARGET}Homepage.png"
