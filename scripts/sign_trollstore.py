#!/usr/bin/env python3
"""Ad-hoc sign the TrollStore bundle while preserving its private entitlements."""
import pathlib
import plistlib
import subprocess
import sys

app = pathlib.Path(sys.argv[1]).resolve(strict=True)
entitlements = pathlib.Path(sys.argv[2]).resolve(strict=True)
if app.suffix != '.app' or not app.is_dir():
    raise SystemExit('Expected an existing .app bundle')
with entitlements.open('rb') as source:
    expected = plistlib.load(source)

frameworks = app / 'Frameworks'
if frameworks.exists():
    for binary in sorted(frameworks.rglob('*.dylib')):
        subprocess.run(['codesign', '--force', '--sign', '-', '--timestamp=none', str(binary)], check=True)
    for framework in sorted(frameworks.rglob('*.framework'), key=lambda path: len(path.parts), reverse=True):
        subprocess.run(['codesign', '--force', '--sign', '-', '--timestamp=none', str(framework)], check=True)
subprocess.run(['codesign', '--force', '--sign', '-', '--timestamp=none',
                '--generate-entitlement-der', '--entitlements', str(entitlements), str(app)], check=True)
subprocess.run(['codesign', '--verify', '--strict', '--verbose=2', str(app)], check=True)
result = subprocess.run(['codesign', '-d', '--entitlements', ':-', str(app)],
                        stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=True)
embedded = plistlib.loads(result.stdout)
for key, value in expected.items():
    if embedded.get(key) != value:
        raise SystemExit('Embedded entitlement mismatch: ' + key)
print('Verified embedded TrollStore entitlements:', len(expected))
