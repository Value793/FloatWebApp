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
import json
import subprocess
import sys

sdk_version = tuple(int(part) for part in subprocess.check_output(
    ['xcrun', '--sdk', 'iphonesimulator', '--show-sdk-version'], text=True
).strip().split('.'))
runtimes = json.loads(subprocess.check_output(
    ['xcrun', 'simctl', 'list', 'runtimes', '--json'], text=True
))['runtimes']
devices_by_runtime = json.loads(subprocess.check_output(
    ['xcrun', 'simctl', 'list', 'devices', 'available', '--json'], text=True
))['devices']

compatible = []
installed = []
for runtime in runtimes:
    identifier = runtime.get('identifier', '')
    if '.iOS-' not in identifier:
        continue
    version_text = runtime.get('version', '')
    try:
        version = tuple(int(part) for part in version_text.split('.'))
    except ValueError:
        continue
    installed.append(version_text)
    if runtime.get('isAvailable') and version <= sdk_version:
        compatible.append((version, identifier, version_text))

for version, identifier, version_text in sorted(compatible, reverse=True):
    for device in devices_by_runtime.get(identifier, []):
        if device.get('isAvailable') and device.get('name', '').startswith('iPhone'):
            print(f"Selected {device['name']} / iOS {version_text} for simulator SDK {'.'.join(map(str, sdk_version))}", file=sys.stderr)
            print(device['udid'])
            raise SystemExit(0)

raise SystemExit(
    f"No available iPhone simulator compatible with SDK {'.'.join(map(str, sdk_version))}; "
    f"installed iOS runtimes: {', '.join(installed) or 'none'}"
)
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
