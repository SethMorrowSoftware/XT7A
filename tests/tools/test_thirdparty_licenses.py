"""thirdparty/licenses/README.md names every bundled binary library and each
notice it links to is there: python3 -m unittest discover -s tests/tools

Some folders of thirdparty/ hold other projects' libraries as binaries.
Passing them on needs their licences beside them, so a library added to one
of those folders without a row in the README fails here."""

import os
import re
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
THIRDPARTY = os.path.join(ROOT, 'thirdparty')
LICENSES = os.path.join(THIRDPARTY, 'licenses')
# the folders of binaries, and the heading of each one's section
FOLDERS = {
    'SteamOS-libraries': '## `thirdparty/SteamOS-libraries/`',
    'Haiku-libraries-x64': '## `thirdparty/Haiku-libraries-x64/`',
    'ARM-libraries-Linux32': '## `thirdparty/ARM-libraries-Linux32/`',
    'ARM-libraries-Linux64': '## `thirdparty/ARM-libraries-Linux32/`',
}
def readme():
    with open(os.path.join(LICENSES, 'README.md'), encoding='utf-8') as f:
        return f.read()


def section(text, heading):
    start = text.index(heading)
    end = text.find('\n## ', start + 1)
    return text[start:end if end != -1 else len(text)]


def libraries(folder):
    """The file names of the libraries in a folder (libfoo.so.1.2.3)."""
    names = set()
    for _, _, files in os.walk(os.path.join(THIRDPARTY, folder)):
        names.update(n for n in files if '.so' in n and n.startswith(('lib', 'ld-')))
    return names


class ThirdPartyLicensesTest(unittest.TestCase):

    def test_every_bundled_library_has_a_row(self):
        text = readme()
        for folder, heading in FOLDERS.items():
            if not os.path.isdir(os.path.join(THIRDPARTY, folder)):
                continue
            part = section(text, heading)
            found = libraries(folder)
            self.assertTrue(found, '%s holds no library: is the pattern still right?' % folder)
            # a row names a library by its short name (`libfoo.so.1`), which
            # also covers the same library under its full one (libfoo.so.1.2.3)
            rows = set(re.findall(r'`((?:lib|ld-)[^`]+)`', part))
            for name in sorted(found):
                self.assertTrue(any(name == row or name.startswith(row + '.') for row in rows),
                                'thirdparty/%s/%s has no row in thirdparty/licenses/README.md'
                                % (folder, name))

    def test_every_notice_and_text_the_readme_links_is_there(self):
        links = set(re.findall(r'\]\(((?:notices|texts)/[^)]+)\)', readme()))
        self.assertGreater(len(links), 40)
        for link in sorted(links):
            path = os.path.join(LICENSES, *link.split('/'))
            self.assertTrue(os.path.isfile(path) and os.path.getsize(path) > 200, link)

    def test_every_notice_is_linked(self):
        text = readme()
        for name in sorted(os.listdir(os.path.join(LICENSES, 'notices'))):
            self.assertIn('notices/' + name, text, name)

    def test_each_folder_points_to_the_licences(self):
        for folder in list(FOLDERS) + ['ARM-libraries-arm64', 'standalones']:
            if os.path.isdir(os.path.join(THIRDPARTY, folder)):
                self.assertTrue(os.path.isfile(os.path.join(THIRDPARTY, folder, 'LICENSES.md')), folder)

    def test_the_old_windows_openssl_and_curl_stay_out(self):
        # OpenSSL 1.1.1g and curl 7.51.0, copied from LiveCode 9.6.3: the
        # Windows libraries come from prebuilt/versions/xt7a's set instead
        self.assertFalse(os.path.exists(os.path.join(THIRDPARTY, 'Windows-libraries-x64')))
        with open(os.path.join(ROOT, 'build-win-x64.bat'), encoding='utf-8') as f:
            bat = f.read()
        self.assertIn('tools\\prebuilts.py fetch win32-x64', bat)
        self.assertNotIn('WIN_LIB_STORE', bat)


if __name__ == '__main__':
    unittest.main()
