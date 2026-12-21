#!/usr/bin/env python3
"""Run LiveCode 7's own engine tests (tests/lcs) with an engine of a build
and compare the failures with a baseline.

    python3 tools/ci/lcs_tests.py <engine> [--baseline FILE] [--log FILE]

<engine> is the standalone engine of a build (standalone-community in
linux-<arch>-bin), which runs tests/lcs/_testrunner.livecodescript with -ui,
as tests/lcs/Makefile's livecodescript-check does: no window opens and no
display is needed. The runner starts the engine again for each test file
and prints one line for each test handler ("PASS:  core/logic/logic:
TestAnd [8/8]"), then a summary.

The tests ran in LiveCode's CI in 2015; until this script nothing in XT7-A
ran them. They run in a copy of tests/lcs in a temporary folder, because
some of them write files where they run (tests/lcs/Test.txt).

The baseline (default tools/ci/lcs-tests-baseline.txt) lists the tests
known to fail, one "<file>: <test>" per line; "? " before one: it may fail
(a test that needs the internet). The check fails when a test fails that
is not in the baseline, when the runner prints no summary or runs out of
time; a test of the baseline that passed is listed, to be removed from it.
The exit code is 0 when the check passed.
"""

import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, '..', '..'))
TESTS = os.path.join(REPO, 'tests', 'lcs')
BASELINE = os.path.join(HERE, 'lcs-tests-baseline.txt')
RUNNER = '_testrunner.livecodescript'
# The runner asks tput for its colours and prints whatever comes back, an
# error included: with no TERM (as on a CI runner) every result line read
# "PASStput: No value for $TERM and no -T specified". A dumb terminal has
# no colours, so tput prints nothing.
RUNNER_TERM = 'dumb'

# colours, and the shift-in (\x0f) that the runner's "reset" prints after them
ANSI = re.compile(r'\x1b\[[0-9;]*m|\x1b\(B|[\x00-\x08\x0e-\x1f]')
# TesterRunPrintResults: "<outcome>: <file>: <test> [<ok>/<all>]"
RESULT = re.compile(r'^(PASS|FAIL|XPASS|XFAIL|SKIP):\s+(.+?): (\S+) \[\d+/\d+\]\s*$')
# TesterRunPrintSummary: "<n> OF <m> TESTS FAILED", "ALL <m> TESTS PASSED"...
SUMMARY = re.compile(r'^(\d+ OF \d+ TESTS FAILED|ALL \d+ TESTS (PASSED|BEHAVED AS EXPECTED)'
                     r'|All \d+ tests (passed|behaved as expected))\s*$')


def read_baseline(path):
    """{name: True if it may fail (a "? " entry), False if it fails}"""
    known = {}
    with open(path, encoding='utf-8') as f:
        for line in f:
            line = line.split(' #', 1)[0].strip()
            if not line or line.startswith('#'):
                continue
            maybe = line.startswith('? ')
            if maybe:
                line = line[2:].strip()
            known[line] = maybe
    return known


def parse(output):
    """[(outcome, "<file>: <test>")] for each test the runner reported (a
    test reported twice, as the runner does for a failure, counts once),
    and whether it printed its summary."""
    results, seen, summary = [], set(), False
    for line in ANSI.sub('', output).splitlines():
        line = line.strip()
        if SUMMARY.match(line):
            summary = True
            continue
        m = RESULT.match(line)
        if not m:
            continue
        name = '%s: %s' % (m.group(2), m.group(3))
        if name in seen:
            continue
        seen.add(name)
        results.append((m.group(1), name))
    return results, summary


def compare(results, known):
    """(new failures, baseline entries that passed)"""
    failed = [n for o, n in results if o in ('FAIL', 'XPASS')]
    new = [n for n in failed if n not in known]
    ran = set(n for o, n in results)
    fixed = [n for n, maybe in sorted(known.items())
             if not maybe and n in ran and n not in failed]
    return new, fixed


def run(engine, timeout):
    """Runs the tests in a copy of tests/lcs; (status, output), status None
    when the runner ran out of time."""
    work = tempfile.mkdtemp(prefix='xt7a-lcs-')
    try:
        folder = os.path.join(work, 'lcs')
        shutil.copytree(TESTS, folder)
        env = dict(os.environ)
        for var in ('DISPLAY', 'WAYLAND_DISPLAY'):
            env.pop(var, None)
        env['TERM'] = RUNNER_TERM
        try:
            p = subprocess.run([os.path.abspath(engine), '-ui', RUNNER, 'run'], cwd=folder, env=env,
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=timeout)
            return p.returncode, p.stdout.decode('utf-8', 'replace')
        except subprocess.TimeoutExpired as e:
            return None, (e.stdout or b'').decode('utf-8', 'replace')
    finally:
        shutil.rmtree(work, ignore_errors=True)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    ap.add_argument('engine', help='the standalone engine of a build')
    ap.add_argument('--baseline', default=BASELINE)
    ap.add_argument('--log', help='write the runner\'s whole output here')
    ap.add_argument('--timeout', type=int, default=900, help='seconds (default: %(default)s)')
    args = ap.parse_args(argv)
    if not os.path.isfile(args.engine):
        print('no engine: %s' % args.engine)
        return 2
    known = read_baseline(args.baseline)
    status, output = run(args.engine, args.timeout)
    if args.log:
        with open(args.log, 'w', encoding='utf-8') as f:
            f.write(ANSI.sub('', output))
    results, summary = parse(output)
    counts = {}
    for outcome, name in results:
        counts[outcome] = counts.get(outcome, 0) + 1
    print('LiveCode Script tests (tests/lcs): %d tests: %s' % (
        len(results), ', '.join('%d %s' % (counts[o], o.lower()) for o in sorted(counts))))
    for outcome, name in results:
        if outcome in ('FAIL', 'XPASS'):
            print('  %-5s %s%s' % (outcome, name,
                                   ' (in the baseline)' if name in known else ''))
    new, fixed = compare(results, known)
    ok = True
    if status is None:
        print('error: the runner ran out of time (%d s)' % args.timeout)
        ok = False
    elif not summary:
        print('error: the runner stopped without its summary (exit status %s)' % status)
        ok = False
    if not results:
        print('error: no test ran; the runner\'s last lines were:')
        for line in ANSI.sub('', output).splitlines()[-10:]:
            print('  | ' + line)
        ok = False
    if new:
        print('%d failed that are not in the baseline (%s):' % (len(new), args.baseline))
        for name in new:
            print('  NEW   ' + name)
        ok = False
    if fixed:
        print('Baseline entries that passed (remove them from the baseline):')
        for name in fixed:
            print('  FIXED ' + name)
    print('LiveCode Script tests: %s' % ('passed' if ok else 'FAILED'))
    return 0 if ok else 1


if __name__ == '__main__':
    sys.exit(main())
