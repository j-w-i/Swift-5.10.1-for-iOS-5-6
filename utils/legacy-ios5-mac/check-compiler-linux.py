#!/usr/bin/env python3
"""Run the fork's legacy_ios5* compiler tests with a Linux-hosted frontend.

Usage: check-compiler-linux.py FRONTEND OUT [NAME_FILTER]

They target Apple platforms and carry their own SDK stand-ins, so they need no Mac, but lit skips them on a
Linux host (REQUIRES: objc_interop). This executes their RUN lines with lit's substitutions. FileCheck,
split-file and llvm-nm come from PATH or $LLVM_TOOLS (Ubuntu: /usr/lib/llvm-18/bin, package llvm-18-tools).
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
    ('%target-swift-frontend', swift), ('%swift(?![-\\w])', swift), ('%python', sys.executable),
    ('%FileCheck', 'FileCheck'), ('%llvm-nm', 'llvm-nm'),
]
passed = failed = 0
for test in sorted(repo.glob('test/*/legacy_ios5*.swift')):
    if wanted not in test.name:
        continue
    lines = re.findall(r'^// RUN: (.*)$', test.read_text(), re.M)
    work = out / test.stem
    work.mkdir()
    if any(re.search('%target-(?!swift-frontend)', line) for line in lines):
        print('SKIP %s: needs a host standard library' % test.name)
        continue
    ok = True
    for number, line in enumerate(lines, 1):
        for pattern, replacement in substitutions:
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
