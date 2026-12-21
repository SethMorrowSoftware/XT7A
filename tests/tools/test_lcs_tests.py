"""tools/ci/lcs_tests.py, which runs LiveCode 7's engine tests (tests/lcs)
in CI against a baseline: how it reads the runner's output and the
baseline, what fails the check, and that build-linux.yml runs it.

    python3 -m unittest discover -s tests/tools"""

import os
import re
import sys
import tempfile
import unittest
from unittest import mock

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, 'tools', 'ci'))

import lcs_tests  # noqa: E402

BAR = '=' * 64


def output(lines, summary='1 OF 4 TESTS FAILED'):
    """What the runner prints: its results, coloured as on a terminal
    (tput's colour, then its reset, which ends in a shift-in), then the
    summary unless it is None."""
    text = ''.join('\x1b[32m%s\x1b[m\x0f:  %s\n' % tuple(x.split(':  ', 1)) for x in lines)
    if summary:
        text += '%s\n%s\n\t1 expected failures\n%s\n' % (BAR, summary, BAR)
    return text


class ParseTest(unittest.TestCase):

    def test_every_outcome_with_the_terminal_codes(self):
        results, summary = lcs_tests.parse(output([
            'PASS:  core/logic/logic: TestAnd [8/8]',
            'FAIL:  core/network/network: TestNetwork4 [0/1]',
            'XFAIL:  trivial: TestTrivialBroken [0/1]',
            'SKIP:  core/files/files: TestRegistryKeys [3/3]']))
        self.assertTrue(summary)
        self.assertEqual(results, [('PASS', 'core/logic/logic: TestAnd'),
                                   ('FAIL', 'core/network/network: TestNetwork4'),
                                   ('XFAIL', 'trivial: TestTrivialBroken'),
                                   ('SKIP', 'core/files/files: TestRegistryKeys')])

    def test_a_failure_printed_twice_counts_once(self):
        # the runner lists a failed test again after the others
        results, _ = lcs_tests.parse(output(['FAIL:  a/b: TestX [0/1]', 'PASS:  a/b: TestY [1/1]',
                                             'FAIL:  a/b: TestX [0/1]']))
        self.assertEqual(results, [('FAIL', 'a/b: TestX'), ('PASS', 'a/b: TestY')])

    def test_every_summary_the_runner_prints(self):
        for summary in ('3 OF 2866 TESTS FAILED', 'All 2866 tests passed',
                        'All 2866 tests behaved as expected'):
            self.assertTrue(lcs_tests.parse(output(['PASS:  a: TestA [1/1]'], summary))[1], summary)
        self.assertFalse(lcs_tests.parse(output(['PASS:  a: TestA [1/1]'], None))[1])

    def test_the_summaries_are_the_runners(self):
        with open(os.path.join(ROOT, 'tests', 'lcs', '_testrunner.livecodescript'), encoding='utf-8-sig') as f:
            runner = f.read()
        self.assertIn('put "All" && tTotal && "tests passed" into tSummaryString', runner)
        self.assertIn('put "All" && tTotal && "tests behaved as expected" into tSummaryString', runner)
        self.assertIn('put pAnalysis["fail"] && "OF" && tTotal && "TESTS FAILED" into tSummaryString', runner)

    def test_other_lines_are_left_alone(self):
        results, summary = lcs_tests.parse('[stub] Loaded library: libpango-1.0.so.0\nnot ok - x\n')
        self.assertEqual(results, [])
        self.assertFalse(summary)


class BaselineTest(unittest.TestCase):

    def read(self, text):
        with tempfile.NamedTemporaryFile('w', suffix='.txt', delete=False, encoding='utf-8') as f:
            f.write(text)
        try:
            return lcs_tests.read_baseline(f.name)
        finally:
            os.remove(f.name)

    def test_entries_comments_and_maybes(self):
        known = self.read('# a comment\n\na/b: TestX  # why\n? c/d: TestY\n')
        self.assertEqual(known, {'a/b: TestX': False, 'c/d: TestY': True})

    def test_the_baseline_names_tests_that_exist(self):
        known = lcs_tests.read_baseline(lcs_tests.BASELINE)
        self.assertTrue(known)
        for name in known:
            path, test = name.split(': ')
            with open(os.path.join(ROOT, 'tests', 'lcs', path + '.livecodescript'), encoding='utf-8-sig') as f:
                self.assertRegex(f.read(), r'(?im)^\s*on %s\s*$' % re.escape(test), name)


class CompareTest(unittest.TestCase):

    def test_a_new_failure_and_a_fixed_entry(self):
        results = [('FAIL', 'a: TestNew'), ('FAIL', 'a: TestKnown'), ('PASS', 'a: TestFixed'),
                   ('PASS', 'a: TestMaybe'), ('XPASS', 'a: TestXpass')]
        known = {'a: TestKnown': False, 'a: TestFixed': False, 'a: TestMaybe': True,
                 'a: TestNotRun': False}
        new, fixed = lcs_tests.compare(results, known)
        self.assertEqual(new, ['a: TestNew', 'a: TestXpass'])
        # a "may fail" entry that passed, and one that did not run, stay
        self.assertEqual(fixed, ['a: TestFixed'])


class MainTest(unittest.TestCase):

    def main(self, status, out):
        engine = os.path.abspath(__file__)  # a file that exists
        with mock.patch.object(lcs_tests, 'run', lambda e, t: (status, out)), \
                mock.patch('sys.stdout'):
            return lcs_tests.main([engine])

    def test_failures_in_the_baseline_pass(self):
        self.assertEqual(self.main(0, output(['PASS:  a: TestA [1/1]',
                                              'FAIL:  core/network/network: TestNetwork4 [0/1]'])), 0)

    def test_a_new_failure_fails(self):
        self.assertEqual(self.main(0, output(['FAIL:  a: TestA [0/1]'])), 1)

    def test_no_summary_fails(self):
        self.assertEqual(self.main(0, output(['PASS:  a: TestA [1/1]'], None)), 1)

    def test_out_of_time_fails(self):
        self.assertEqual(self.main(None, output(['PASS:  a: TestA [1/1]'])), 1)

    def test_nothing_ran_fails(self):
        self.assertEqual(self.main(0, output([], 'All 0 tests passed')), 1)

    def test_no_engine(self):
        with mock.patch('sys.stdout'):
            self.assertEqual(lcs_tests.main(['/no/such/engine']), 2)


class RunTest(unittest.TestCase):
    """The runner prints what tput gives it as its colours, an error too:
    with no TERM, as on a CI runner, no result line could be read."""

    def env_of_run(self, environ):
        seen = {}

        def fake_run(cmd, cwd, env, **kw):
            seen.update(env)
            return mock.Mock(returncode=0, stdout=b'')
        with mock.patch.dict(os.environ, environ, clear=True), \
                mock.patch.object(lcs_tests.subprocess, 'run', fake_run):
            lcs_tests.run(os.path.abspath(__file__), 10)
        return seen

    def test_the_runner_has_a_terminal_with_no_colours(self):
        for environ in ({}, {'TERM': 'xterm-256color', 'DISPLAY': ':0'}):
            env = self.env_of_run(environ)
            self.assertEqual(env.get('TERM'), 'dumb')
            self.assertNotIn('DISPLAY', env)

    def test_tput_prints_nothing_for_that_terminal(self):
        import shutil
        import subprocess
        if not shutil.which('tput'):
            self.skipTest('no tput here')
        env = dict(os.environ, TERM=lcs_tests.RUNNER_TERM)
        for args in (['colors'], ['sgr0'], ['bold'], ['setaf', '1']):
            p = subprocess.run(['tput'] + args, env=env, stdout=subprocess.PIPE,
                               stderr=subprocess.STDOUT)
            out = p.stdout.decode()
            # "colors" answers -1 or nothing; the rest print nothing
            self.assertIn(out.strip(), ('', '-1', '0'), args)


class WorkflowTest(unittest.TestCase):

    def test_build_linux_runs_them_on_x86_64(self):
        with open(os.path.join(ROOT, '.github', 'workflows', 'build-linux.yml'), encoding='utf-8') as f:
            text = f.read()
        step = text[text.index('- name: LiveCode Script tests\n'):]
        step = step[:step.index('\n\n')]
        self.assertIn("if: matrix.arch == 'x86_64'", step)
        self.assertIn('python3 tools/ci/lcs_tests.py linux-${{ matrix.arch }}-bin/standalone-community', step)
        # after the build, before the package that is uploaded
        self.assertLess(text.index('- name: Build\n'), text.index('- name: LiveCode Script tests\n'))


if __name__ == '__main__':
    unittest.main()
