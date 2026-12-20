#!/usr/bin/env python3
"""Check the IDE's scripts with the IDE engine of a package.

    python3 tools/ci/ide_checks.py XT7-A-linux-x86_64

<package> is a folder made by tools/package.py, with the IDE engine
(xt7a) and its Toolset and Plugins. The engine runs each check with -ui,
without the IDE, so no window opens and no display is needed.

1. Every script of the Toolset and Plugins is compiled
   (tools/ci/ide-compile-check.livecodescript) and the errors are compared
   with tools/ci/ide-compile-baseline.txt. A script that does not compile
   has no handlers at all in the IDE, which nothing else would notice
   (OXT Lite 7's Application Overview menu of controls), so an error that
   is not in the baseline fails the check.
2. Each tests/ide/*.livecodescript is run against the package's Toolset.
   A test writes a PASS or FAIL line for each thing it checks, then DONE;
   any FAIL, or no DONE, fails the check.

The exit code is 0 when everything passed.
"""

import glob
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, '..', '..'))
COMPILE_CHECK = os.path.join(HERE, 'ide-compile-check.livecodescript')
BASELINE = os.path.join(HERE, 'ide-compile-baseline.txt')
TESTS = os.path.join(REPO, 'tests', 'ide')
ENGINE_NAMES = ('xt7a', 'xt7a.exe')


def find_engine(package):
    for name in ENGINE_NAMES:
        path = os.path.join(package, name)
        if os.path.isfile(path):
            return path
    raise SystemExit('no IDE engine (%s) in %s' % (' or '.join(ENGINE_NAMES), package))


def read_baseline(path=BASELINE):
    with open(path, encoding='utf-8') as f:
        return [line.rstrip('\n') for line in f if line.strip() and not line.startswith('#')]


def compare(found, allowed):
    """(new, gone): the errors not in the baseline, and the baseline's
    errors that are no longer found."""
    return ([e for e in found if e not in allowed], [e for e in allowed if e not in found])


def run(engine, script, env, timeout):
    full = dict(os.environ)
    full.update(env)
    return subprocess.run([engine, '-ui', script], env=full, cwd=os.path.dirname(engine),
                          stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=timeout)


def compile_check(engine, package, work):
    out = os.path.join(work, 'errors.txt')
    proc = run(engine, COMPILE_CHECK, {'OXT_CHECK_ROOT': package, 'OXT_CHECK_OUT': out}, 900)
    summary = [line for line in proc.stdout.decode('utf-8', 'replace').splitlines()
               if line.startswith(('SUMMARY', 'FATAL'))]
    print('\n'.join(summary))
    if proc.returncode != 0 or not os.path.isfile(out):
        print('the compile check did not run (exit code %d)' % proc.returncode)
        return False
    with open(out, encoding='utf-8') as f:
        found = [line.rstrip('\n') for line in f if line.strip()]
    new, gone = compare(found, read_baseline())
    for error in new:
        print('::error title=IDE script does not compile::%s' % error)
    for error in gone:
        print('no longer found, take it out of %s: %s' % (os.path.relpath(BASELINE, REPO), error))
    return not new


def ide_tests(engine, package, work):
    ok = True
    for script in sorted(glob.glob(os.path.join(TESTS, '*.livecodescript'))):
        name = os.path.basename(script)
        out = os.path.join(work, name + '.txt')
        try:
            run(engine, script, {'XT7A_TOOLSET': os.path.join(package, 'Toolset'),
                                 'XT7A_TEST_OUT': out}, 120)
        except subprocess.TimeoutExpired:
            pass
        lines = []
        if os.path.isfile(out):
            with open(out, encoding='utf-8', errors='replace') as f:
                lines = [line.rstrip('\n') for line in f if line.strip()]
        failed = [line for line in lines if not line.startswith(('PASS', 'DONE'))]
        if failed or 'DONE' not in lines:
            ok = False
            print('%s: FAILED' % name)
            for line in failed:
                print('::error title=%s::%s' % (name, line))
            if 'DONE' not in lines:
                print('::error title=%s::the test did not finish' % name)
        else:
            print('%s: %d passed' % (name, len(lines) - 1))
    return ok


def main(argv):
    if len(argv) != 1:
        print(__doc__)
        return 2
    package = os.path.abspath(argv[0])
    engine = find_engine(package)
    with tempfile.TemporaryDirectory() as work:
        compiled = compile_check(engine, package, work)
        tested = ide_tests(engine, package, work)
    return 0 if compiled and tested else 1


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
