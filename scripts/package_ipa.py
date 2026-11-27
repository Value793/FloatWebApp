#!/usr/bin/env python3
"""Package an existing iPhone .app; retain modes and validate the resulting IPA."""
import pathlib
import plistlib
import stat
import sys
import zipfile

app = pathlib.Path(sys.argv[1]).resolve(strict=True)
output = pathlib.Path(sys.argv[2]).resolve()
if app.suffix != '.app' or not app.is_dir():
    raise SystemExit('Expected an existing .app bundle')
with (app / 'Info.plist').open('rb') as source:
    info = plistlib.load(source)
executable = app / info['CFBundleExecutable']
if not executable.is_file() or not executable.stat().st_mode & stat.S_IXUSR:
    raise SystemExit('App executable missing or not executable')
output.parent.mkdir(parents=True, exist_ok=True)
with zipfile.ZipFile(output, 'w', zipfile.ZIP_DEFLATED) as archive:
    for path in sorted(app.rglob('*')):
        name = 'Payload/' + app.name + '/' + path.relative_to(app).as_posix()
        if path.is_symlink():
            entry = zipfile.ZipInfo(name)
            entry.create_system = 3
            entry.external_attr = (stat.S_IFLNK | 0o777) << 16
            archive.writestr(entry, path.readlink().as_posix())
        elif path.is_file():
            archive.write(path, name)
with zipfile.ZipFile(output) as archive:
    failed = archive.testzip()
    if failed:
        raise SystemExit('IPA CRC failed: ' + failed)
    archive.getinfo('Payload/' + app.name + '/' + info['CFBundleExecutable'])
print(output.name, output.stat().st_size, 'bytes', info['CFBundleIdentifier'])
