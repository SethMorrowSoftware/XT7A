"""Tests for util/stubs_to_def.pl and the OpenSSL 3 stubs: python3 -m unittest discover -s tests/tools"""

import os
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
STUBS = os.path.join(ROOT, 'thirdparty', 'libopenssl', 'ssl.stubs')
SCRIPT = os.path.join(ROOT, 'util', 'stubs_to_def.pl')


def stub_names(path):
    names = []
    with open(path, encoding='utf-8') as f:
        for line in f:
            m = re.match(r'\s*\??\s*([A-Za-z_][A-Za-z0-9_]*)\s*:', line)
            if m and m.group(1) not in names:
                names.append(m.group(1))
    return names


@unittest.skipUnless(shutil.which('perl'), 'perl is not installed')
class StubsToDefTest(unittest.TestCase):

    def make_def(self, stubs):
        with tempfile.TemporaryDirectory() as tmp:
            out = os.path.join(tmp, 'revsecurity.def')
            subprocess.run(['perl', SCRIPT, stubs, out], check=True)
            with open(out, 'rb') as f:
                return f.read().decode('ascii')

    def test_exports_every_stub_once_in_order(self):
        text = self.make_def(STUBS)
        lines = text.split('\r\n')
        self.assertEqual(lines[:2], ['LIBRARY REVSECURITY', 'EXPORTS'])
        body = [l for l in lines[2:] if l.strip()]
        self.assertEqual([l.split()[0] for l in body], stub_names(STUBS))
        self.assertEqual([int(l.split('@')[1]) for l in body], list(range(1, len(body) + 1)))

    def test_takes_optional_entries_and_skips_the_rest(self):
        with tempfile.TemporaryDirectory() as tmp:
            stubs = os.path.join(tmp, 'x.stubs')
            with open(stubs, 'w') as f:
                f.write('crypto revsecurity.so revsecurity.dylib revsecurity.dll\n'
                        '\tA_one: () -> ()\n\t? B_two: (pointer) -> (integer)\n'
                        '# <openssl/x.h>\n\n\tA_one: () -> ()\n')
            text = self.make_def(stubs)
        self.assertEqual(text, 'LIBRARY REVSECURITY\r\nEXPORTS\r\n    A_one    @1\r\n    B_two    @2\r\n')

    def test_refuses_a_file_with_no_functions(self):
        with tempfile.TemporaryDirectory() as tmp:
            stubs = os.path.join(tmp, 'x.stubs')
            with open(stubs, 'w') as f:
                f.write('crypto revsecurity.so\n')
            r = subprocess.run(['perl', SCRIPT, stubs, os.path.join(tmp, 'o.def')], capture_output=True)
        self.assertNotEqual(r.returncode, 0)


class OpenSSL3StubsTest(unittest.TestCase):

    def test_stubs_use_the_openssl_3_names(self):
        names = stub_names(STUBS)
        # OpenSSL 3 renamed these; the old names are only macros there, which
        # revsecurity cannot export.
        for old in ('EVP_CIPHER_key_length', 'EVP_CIPHER_CTX_key_length',
                    'EVP_CIPHER_CTX_block_size', 'SSL_get_peer_certificate'):
            self.assertNotIn(old, names)
        for new in ('EVP_CIPHER_get_key_length', 'EVP_CIPHER_CTX_get_key_length',
                    'EVP_CIPHER_CTX_get_block_size', 'SSL_get1_peer_certificate',
                    'OSSL_PROVIDER_load'):
            self.assertIn(new, names)

    def test_windows_builds_the_def_from_the_stubs(self):
        with open(os.path.join(ROOT, 'thirdparty', 'libopenssl', 'libopenssl.gyp'), encoding='utf-8') as f:
            gyp = f.read()
        self.assertIn("'ModuleDefinitionFile': '<(SHARED_INTERMEDIATE_DIR)/src/revsecurity.def'", gyp)
        self.assertIn("'../../util/stubs_to_def.pl'", gyp)
        self.assertNotIn('prebuilt\\\\lib\\\\win32', gyp)


if __name__ == '__main__':
    unittest.main()
