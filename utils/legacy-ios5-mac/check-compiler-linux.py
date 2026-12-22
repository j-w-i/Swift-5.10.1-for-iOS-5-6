#!/usr/bin/env python3
"""Run the fork's legacy_ios5* compiler tests with a Linux-hosted frontend.

Usage: check-compiler-linux.py FRONTEND OUT [NAME_FILTER]

They target Apple platforms and carry their own SDK stand-ins, so they need no Mac, but lit skips them on a
Linux host (REQUIRES: objc_interop). This executes their RUN lines with lit's substitutions. FileCheck,
split-file and llvm-nm come from PATH or $LLVM_TOOLS (Ubuntu: /usr/lib/llvm-18/bin, package llvm-18-tools).
$RESOURCE_DIR, the OUT/resource directory of a check-overlays-linux.sh armv7 run, supplies the iOS standard library and
layouts that some tests need; without it those are skipped.
"""
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

if len(sys.argv) not in (3, 4):
    raise SystemExit(__doc__)
frontend, out = (Path(arg).resolve() for arg in sys.argv[1:3])
wanted = sys.argv[3] if len(sys.argv) == 4 else ''
repo = Path(__file__).resolve().parents[2]
if out.exists():
    raise SystemExit('Refusing existing output: ' + str(out))
out.mkdir(parents=True)
os.environ['PATH'] = os.pathsep.join([os.environ.get('LLVM_TOOLS', '/usr/lib/llvm-18/bin'), os.environ['PATH']])
for tool in ('FileCheck', 'split-file', 'llvm-nm'):
    if not shutil.which(tool):
        raise SystemExit('missing tool: ' + tool)
# The C++ driver answers to swiftc; the frontend must be asked for by name.
driver = out / 'bin/swiftc'
driver.parent.mkdir()
driver.symlink_to(frontend)

swift = '%s -frontend' % frontend
substitutions = [
    ('%empty-directory\\(([^)]*)\\)', r'rm -rf \1 && mkdir -p \1'),
    ('%swiftc_driver', str(driver) + ' -disallow-use-new-driver'),
    ('%target-swift-frontend', swift), ('%python', sys.executable),
    ('%FileCheck', 'FileCheck'), ('%llvm-nm', 'llvm-nm'),
]
needs_resources = {'legacy_ios5_linebreak', 'legacy_ios5_class_marking_opt_in', 'legacy_ios5_cdecl_imported_declaration'}
resources = None
if 'RESOURCE_DIR' in os.environ:
    resources = out / 'resource'
    resources.mkdir()
    for entry in Path(os.environ['RESOURCE_DIR']).resolve().iterdir():
        (resources / entry.name).symlink_to(entry)
    if not (resources / 'legacy-collection').exists():
        # Included by the importer on iOS 5; the tests' SDKs declare what they need themselves.
        (resources / 'legacy-collection/Headers').mkdir(parents=True)
        (resources / 'legacy-collection/Headers/UIKitLegacyCollection.h').write_text('')
passed = failed = 0
for test in sorted(repo.glob('test/*/legacy_ios5*.swift')):
    if wanted not in test.name:
        continue
    lines = re.findall(r'^// RUN: (.*)$', test.read_text(), re.M)
    work = out / test.stem
    work.mkdir()
    compiler = swift
    if test.stem in needs_resources:
        if not resources:
            print('SKIP %s: set RESOURCE_DIR' % test.name)
            continue
        compiler += ' -resource-dir %s' % resources
    ok = True
    for number, line in enumerate(lines, 1):
        for pattern, replacement in substitutions + [
                (r'%target-swift-emit-(silgen|ir)', compiler + r' -emit-\1 -target armv7-apple-ios5.0 -sdk ""'),
                (r'%swift(?![-\w])', compiler)]:
            line = re.sub(pattern, lambda m: m.expand(replacement), line)
        for name, value in (('%t', work / 't'), ('%S', test.parent), ('%s', test)):
            line = re.sub(re.escape(name) + r'(?!\w)', lambda _: str(value), line)
        # `not` is lit's inverter: the command must fail, and not by crashing.
        inverted = line.startswith('not ')
        if inverted:
            line = '{ ' + re.sub(r'^not (.*?)(?= 2>&1| \||$)', r'\1; s=$?; [ $s -gt 0 ] && [ $s -lt 126 ]; }', line, count=1)
        result = subprocess.run(['bash', '-o', 'pipefail', '-c', line], cwd=work, text=True, capture_output=True)
        if result.returncode:
            ok = False
            (work / ('run%d.log' % number)).write_text(line + '\n\n' + result.stdout + result.stderr)
            print('FAIL %s RUN %d (log: %s)' % (test.name, number, work / ('run%d.log' % number)))
            break
    if ok:
        print('PASS %s (%d commands)' % (test.name, len(lines)))
    passed += ok
    failed += not ok
print('%d passed, %d failed' % (passed, failed))
raise SystemExit(1 if failed or not passed else 0)
