"""Tests for tools/prebuilts.py: python3 -m unittest discover -s tests/tools"""

import io
import json
import os
import pathlib
import shutil
import sys
import tarfile
import tempfile
import unittest
from contextlib import redirect_stdout

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'tools'))
import prebuilts  # noqa: E402


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', encoding='utf-8') as f:
        f.write(text)


class PrebuiltsTest(unittest.TestCase):

    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp = self._tmp.name
        self.addCleanup(self._tmp.cleanup)
        self._env = os.environ.get('XT7A_PREBUILTS_URL')
        self.addCleanup(self._restore_env)

    def _restore_env(self):
        if self._env is None:
            os.environ.pop('XT7A_PREBUILTS_URL', None)
        else:
            os.environ['XT7A_PREBUILTS_URL'] = self._env

    def quiet(self, fn, *args):
        with redirect_stdout(io.StringIO()):
            return fn(*args)

    def make_source(self):
        """A prebuilt/ folder with include/ and two platforms."""
        src = os.path.join(self.tmp, 'src')
        write(os.path.join(src, 'include', 'openssl', 'ssl.h'), '/* ssl */\n')
        write(os.path.join(src, 'lib', 'linux', 'x86_64', 'libcurl.a'), 'curl-x86_64')
        write(os.path.join(src, 'lib', 'linux', 'x86_64', 'libicudata.a.bak-1'), 'old')
        write(os.path.join(src, 'lib', 'linux', 'x86_64', '.DS_Store'), 'finder')
        write(os.path.join(src, 'lib', 'win32', 'x64', 'libcurl_a.lib'), 'curl-win')
        return src

    def pack_and_version(self):
        src = self.make_source()
        out = os.path.join(self.tmp, 'assets')
        sums = self.quiet(prebuilts.pack, src, out)
        versions = os.path.join(self.tmp, 'xt7a')
        write(versions, '# test\nrelease prebuilts-test\n' +
              ''.join('%s %s\n' % (h, n) for n, h in sorted(sums.items())))
        os.environ['XT7A_PREBUILTS_URL'] = pathlib.Path(out).as_uri()
        return out, versions, sums

    def test_pack_makes_one_asset_per_platform_present(self):
        out, _, sums = self.pack_and_version()
        self.assertEqual(sorted(sums), ['prebuilt-include.tar.xz',
                                        'prebuilt-linux-x86_64.tar.xz',
                                        'prebuilt-win32-x64.tar.xz'])
        with tarfile.open(os.path.join(out, 'prebuilt-linux-x86_64.tar.xz')) as tar:
            names = tar.getnames()
            self.assertIn('lib/linux/x86_64/libcurl.a', names)
            self.assertFalse([n for n in names if '.bak' in n or '.DS_Store' in n])
            for member in tar.getmembers():
                self.assertEqual((member.uid, member.mtime), (0, 0))

    def test_pack_is_reproducible(self):
        src = self.make_source()
        first = self.quiet(prebuilts.pack, src, os.path.join(self.tmp, 'a'))
        second = self.quiet(prebuilts.pack, src, os.path.join(self.tmp, 'b'))
        self.assertEqual(first, second)

    def test_fetch_unpacks_the_platform_and_include(self):
        _, versions, _ = self.pack_and_version()
        dest = os.path.join(self.tmp, 'prebuilt')
        self.quiet(prebuilts.fetch, ['linux-x86_64'], versions, dest)
        self.assertTrue(os.path.isfile(os.path.join(dest, 'include', 'openssl', 'ssl.h')))
        with open(os.path.join(dest, 'lib', 'linux', 'x86_64', 'libcurl.a')) as f:
            self.assertEqual(f.read(), 'curl-x86_64')
        self.assertFalse(os.path.exists(os.path.join(dest, 'lib', 'win32')))

    def test_second_fetch_uses_the_stamp(self):
        _, versions, _ = self.pack_and_version()
        dest = os.path.join(self.tmp, 'prebuilt')
        self.quiet(prebuilts.fetch, ['linux-x86_64'], versions, dest)
        os.environ['XT7A_PREBUILTS_URL'] = pathlib.Path(self.tmp, 'nowhere').as_uri()
        out = io.StringIO()
        with redirect_stdout(out):
            prebuilts.fetch(['linux-x86_64'], versions, dest)
        self.assertIn('already unpacked', out.getvalue())

    def test_a_restored_download_cache_is_unpacked_again(self):
        # CI caches prebuilt/downloads only: on a cache hit the archives
        # and stamps are back but prebuilt/lib and prebuilt/include are not.
        _, versions, _ = self.pack_and_version()
        dest = os.path.join(self.tmp, 'prebuilt')
        self.quiet(prebuilts.fetch, ['linux-x86_64'], versions, dest)
        shutil.rmtree(os.path.join(dest, 'lib'))
        shutil.rmtree(os.path.join(dest, 'include'))
        os.environ['XT7A_PREBUILTS_URL'] = pathlib.Path(self.tmp, 'nowhere').as_uri()
        out = io.StringIO()
        with redirect_stdout(out):
            prebuilts.fetch(['linux-x86_64'], versions, dest)
        self.assertNotIn('downloading', out.getvalue())
        self.assertTrue(os.path.isfile(os.path.join(dest, 'include', 'openssl', 'ssl.h')))
        self.assertTrue(os.path.isfile(os.path.join(dest, 'lib', 'linux', 'x86_64', 'libcurl.a')))

    def test_a_stamp_from_before_file_lists_is_not_trusted(self):
        _, versions, sums = self.pack_and_version()
        dest = os.path.join(self.tmp, 'prebuilt')
        self.quiet(prebuilts.fetch, ['linux-x86_64'], versions, dest)
        shutil.rmtree(os.path.join(dest, 'lib'))
        name = 'prebuilt-linux-x86_64.tar.xz'
        write(os.path.join(dest, 'downloads', name + '.unpacked'), sums[name] + '\n')
        self.quiet(prebuilts.fetch, ['linux-x86_64'], versions, dest)
        self.assertTrue(os.path.isfile(os.path.join(dest, 'lib', 'linux', 'x86_64', 'libcurl.a')))

    def test_a_wrong_checksum_is_refused_and_nothing_unpacked(self):
        _, versions, sums = self.pack_and_version()
        with open(versions, encoding='utf-8') as f:
            text = f.read()
        write(versions, text.replace(sums['prebuilt-linux-x86_64.tar.xz'], '0' * 64))
        dest = os.path.join(self.tmp, 'prebuilt')
        with self.assertRaises(SystemExit) as cm:
            self.quiet(prebuilts.fetch, ['linux-x86_64'], versions, dest)
        self.assertIn('SHA-256', str(cm.exception))
        self.assertFalse(os.path.exists(os.path.join(dest, 'lib', 'linux')))
        self.assertFalse(os.path.exists(
            os.path.join(dest, 'downloads', 'prebuilt-linux-x86_64.tar.xz')))

    def test_a_platform_missing_from_the_versions_file_is_an_error(self):
        _, versions, _ = self.pack_and_version()
        with self.assertRaises(SystemExit) as cm:
            self.quiet(prebuilts.fetch, ['mac'], versions, os.path.join(self.tmp, 'p'))
        self.assertIn('prebuilt-mac.tar.xz', str(cm.exception))

    def test_versions_file_needs_a_release_and_well_formed_lines(self):
        path = os.path.join(self.tmp, 'v')
        write(path, '%s prebuilt-mac.tar.xz\n' % ('a' * 64))
        with self.assertRaises(SystemExit):
            prebuilts.read_versions(path)
        write(path, 'release r1\nnot-a-checksum prebuilt-mac.tar.xz\n')
        with self.assertRaises(SystemExit):
            prebuilts.read_versions(path)
        write(path, 'release r1\n\n# comment\n%s prebuilt-mac.tar.xz\n' % ('b' * 64))
        self.assertEqual(prebuilts.read_versions(path),
                         ('r1', {'prebuilt-mac.tar.xz': 'b' * 64}))

    def make_tar(self, name, add):
        path = os.path.join(self.tmp, name)
        with tarfile.open(path, 'w:xz') as tar:
            add(tar)
        return path

    def test_safe_extract_refuses_paths_outside_the_folder(self):
        def add(tar):
            data = b'x'
            info = tarfile.TarInfo('../escape.txt')
            info.size = len(data)
            tar.addfile(info, io.BytesIO(data))
        archive = self.make_tar('bad.tar.xz', add)
        dest = os.path.join(self.tmp, 'dest')
        os.makedirs(dest)
        with self.assertRaises(SystemExit):
            prebuilts.safe_extract(archive, dest)
        self.assertFalse(os.path.exists(os.path.join(self.tmp, 'escape.txt')))

    def test_safe_extract_refuses_links(self):
        def add(tar):
            info = tarfile.TarInfo('lib/link')
            info.type = tarfile.SYMTYPE
            info.linkname = '/etc/passwd'
            tar.addfile(info)
        archive = self.make_tar('link.tar.xz', add)
        dest = os.path.join(self.tmp, 'dest')
        os.makedirs(dest)
        with self.assertRaises(SystemExit):
            prebuilts.safe_extract(archive, dest)
        self.assertFalse(os.path.lexists(os.path.join(dest, 'lib', 'link')))

    def test_asset_url_defaults_to_the_github_release(self):
        os.environ.pop('XT7A_PREBUILTS_URL', None)
        self.assertEqual(
            prebuilts.asset_url('prebuilts-1', 'prebuilt-mac.tar.xz'),
            'https://github.com/saracen36/XT7A/releases/download/'
            'prebuilts-1/prebuilt-mac.tar.xz')
        os.environ['XT7A_PREBUILTS_URL'] = 'https://mirror.example/xt7a/'
        self.assertEqual(prebuilts.asset_url('x', 'a.tar.xz'),
                         'https://mirror.example/xt7a/a.tar.xz')

    def test_without_a_token_the_release_url_is_used(self):
        os.environ.pop('XT7A_PREBUILTS_URL', None)
        req = prebuilts.asset_request('prebuilts-1', 'prebuilt-mac.tar.xz', None)
        self.assertEqual(req.full_url, prebuilts.asset_url('prebuilts-1', 'prebuilt-mac.tar.xz'))
        self.assertFalse(req.has_header('Authorization'))

    def test_a_mirror_wins_over_a_token(self):
        os.environ['XT7A_PREBUILTS_URL'] = 'https://mirror.example/xt7a/'

        def no_api(req):
            raise AssertionError('the API was called')
        req = prebuilts.asset_request('x', 'a.tar.xz', 'secret', urlopen=no_api)
        self.assertEqual(req.full_url, 'https://mirror.example/xt7a/a.tar.xz')
        self.assertFalse(req.has_header('Authorization'))
        self.assertNotIn('Authorization', req.unredirected_hdrs)

    def fake_api(self, assets, seen):
        def urlopen(req):
            seen.append(req)
            return io.BytesIO(json.dumps({'assets': assets}).encode())
        return urlopen

    def test_with_a_token_the_asset_comes_through_the_api(self):
        os.environ.pop('XT7A_PREBUILTS_URL', None)
        seen = []
        assets = [
            {'name': 'prebuilt-include.tar.xz', 'url': 'https://api.github.com/a/1'},
            {'name': 'prebuilt-mac.tar.xz', 'url': 'https://api.github.com/a/2'},
        ]
        req = prebuilts.asset_request('prebuilts-1', 'prebuilt-mac.tar.xz', 'secret',
                                      urlopen=self.fake_api(assets, seen))
        self.assertEqual(seen[0].full_url, 'https://api.github.com/repos/'
                         'saracen36/XT7A/releases/tags/prebuilts-1')
        self.assertEqual(req.full_url, 'https://api.github.com/a/2')
        self.assertEqual(req.get_header('Accept'), 'application/octet-stream')
        # The token is sent to the API only, never along a redirect.
        for r in (seen[0], req):
            self.assertEqual(r.unredirected_hdrs.get('Authorization'), 'Bearer secret')
            self.assertNotIn('Authorization', r.headers)

    def test_an_asset_missing_from_the_release_is_an_error(self):
        os.environ.pop('XT7A_PREBUILTS_URL', None)
        with self.assertRaises(SystemExit):
            prebuilts.asset_request('prebuilts-1', 'prebuilt-mac.tar.xz', 'secret',
                                    urlopen=self.fake_api([], []))

    # -- the "source" line: another repository that holds the same assets

    def source_setup(self, source_line='source other/Repo\n'):
        """Assets packed into a folder, a versions file with a source line,
        and urlopen replaced: this repository answers 404, other/Repo's
        release URL serves the packed files. Returns the URLs asked for."""
        src = self.make_source()
        self.assets = os.path.join(self.tmp, 'assets')
        sums = self.quiet(prebuilts.pack, src, self.assets)
        self.versions = os.path.join(self.tmp, 'xt7a')
        write(self.versions, 'release prebuilts-test\n' + source_line +
              ''.join('%s %s\n' % (h, n) for n, h in sorted(sums.items())))
        os.environ.pop('XT7A_PREBUILTS_URL', None)
        saved = {k: os.environ.pop(k, None) for k in ('GH_TOKEN', 'GITHUB_TOKEN')}
        asked = []
        real = prebuilts.urllib.request.urlopen

        def urlopen(req):
            asked.append(req)
            prefix = 'https://github.com/other/Repo/releases/download/prebuilts-test/'
            if req.full_url.startswith(prefix):
                return open(os.path.join(self.assets, req.full_url[len(prefix):]), 'rb')
            raise prebuilts.urllib.error.HTTPError(req.full_url, 404, 'Not Found', {}, None)

        def restore():
            prebuilts.urllib.request.urlopen = real
            for k, v in saved.items():
                os.environ.pop(k, None)
                if v is not None:
                    os.environ[k] = v
        prebuilts.urllib.request.urlopen = urlopen
        self.addCleanup(restore)
        return asked

    def test_the_source_line_is_read_and_must_be_owner_name(self):
        path = os.path.join(self.tmp, 'v')
        write(path, 'release prebuilts-1\nsource other/Repo\n' + 'a' * 64 + ' x.tar.xz\n')
        self.assertEqual(prebuilts.read_source(path), 'other/Repo')
        self.assertEqual(prebuilts.read_versions(path), ('prebuilts-1', {'x.tar.xz': 'a' * 64}))
        write(path, 'release prebuilts-1\n')
        self.assertIsNone(prebuilts.read_source(path))
        for bad in ('https://example.org/x', 'other', 'other/', '/Repo', 'a/b/c', 'a/..', 'a b/c'):
            write(path, 'release prebuilts-1\nsource %s\n' % bad)
            with self.assertRaises(SystemExit, msg=bad):
                prebuilts.read_source(path)

    def test_the_committed_versions_file_reads(self):
        if not os.path.exists(prebuilts.VERSIONS):
            self.skipTest('no prebuilt/versions/xt7a yet')
        source = prebuilts.read_source()
        self.assertTrue(source is None or prebuilts._is_repo(source))

    def test_a_release_this_repository_lacks_comes_from_the_source(self):
        asked = self.source_setup()
        dest = os.path.join(self.tmp, 'prebuilt')
        self.quiet(prebuilts.fetch, ['linux-x86_64'], self.versions, dest)
        self.assertTrue(os.path.isfile(os.path.join(dest, 'lib', 'linux', 'x86_64', 'libcurl.a')))
        urls = [r.full_url for r in asked]
        self.assertEqual(urls[0], 'https://github.com/saracen36/XT7A/releases/download/'
                         'prebuilts-test/prebuilt-include.tar.xz')
        self.assertEqual(urls[1], 'https://github.com/other/Repo/releases/download/'
                         'prebuilts-test/prebuilt-include.tar.xz')

    def test_the_token_never_goes_to_the_source(self):
        asked = self.source_setup()
        os.environ['GH_TOKEN'] = 'secret'
        dest = os.path.join(self.tmp, 'prebuilt')
        self.quiet(prebuilts.fetch, ['linux-x86_64'], self.versions, dest)
        self.assertTrue(asked[0].full_url.startswith('https://api.github.com/repos/saracen36/XT7A/'))
        from_source = [r for r in asked if '/other/Repo/' in r.full_url]
        self.assertEqual(len(from_source), 2)
        for r in from_source:
            self.assertNotIn('Authorization', r.headers)
            self.assertNotIn('Authorization', r.unredirected_hdrs)

    def test_a_wrong_file_from_the_source_is_refused(self):
        self.source_setup()
        with open(os.path.join(self.assets, 'prebuilt-include.tar.xz'), 'ab') as f:
            f.write(b'x')
        dest = os.path.join(self.tmp, 'prebuilt')
        with self.assertRaises(SystemExit) as caught:
            self.quiet(prebuilts.fetch, ['linux-x86_64'], self.versions, dest)
        self.assertIn('SHA-256', str(caught.exception))
        self.assertFalse(os.path.exists(os.path.join(dest, 'include')))

    def test_without_a_source_a_missing_release_is_an_error(self):
        asked = self.source_setup(source_line='')
        with self.assertRaises(SystemExit) as caught:
            self.quiet(prebuilts.fetch, ['linux-x86_64'], self.versions,
                       os.path.join(self.tmp, 'prebuilt'))
        self.assertIn('not found', str(caught.exception))
        self.assertEqual(len(asked), 1)

    def test_an_error_other_than_not_found_is_not_hidden_by_the_source(self):
        self.source_setup()

        def urlopen(req):
            raise prebuilts.urllib.error.HTTPError(req.full_url, 500, 'Server Error', {}, None)
        prebuilts.urllib.request.urlopen = urlopen
        with self.assertRaises(prebuilts.urllib.error.HTTPError):
            self.quiet(prebuilts.fetch, ['linux-x86_64'], self.versions,
                       os.path.join(self.tmp, 'prebuilt'))

    def test_a_mirror_url_is_never_followed_by_the_source(self):
        asked = self.source_setup()
        os.environ['XT7A_PREBUILTS_URL'] = 'https://mirror.example/xt7a/'
        with self.assertRaises(SystemExit):
            self.quiet(prebuilts.fetch, ['linux-x86_64'], self.versions,
                       os.path.join(self.tmp, 'prebuilt'))
        self.assertEqual([r.full_url for r in asked],
                         ['https://mirror.example/xt7a/prebuilt-include.tar.xz'])

    def test_mirror_collects_every_asset_with_its_checksums(self):
        self.source_setup()
        out = os.path.join(self.tmp, 'mirror')
        tag = self.quiet(prebuilts.mirror, out, self.versions)
        self.assertEqual(tag, 'prebuilts-test')
        _, sums = prebuilts.read_versions(self.versions)
        self.assertEqual(sorted(os.listdir(out)), sorted(list(sums) + ['SHA256SUMS.txt']))
        for name, expected in sums.items():
            self.assertEqual(prebuilts.sha256(os.path.join(out, name)), expected)
        with open(os.path.join(out, 'SHA256SUMS.txt'), encoding='utf-8') as f:
            self.assertEqual(f.read(), ''.join('%s %s\n' % (h, n) for n, h in sorted(sums.items())))

    def test_the_token_comes_from_gh_token_or_github_token(self):
        saved = {k: os.environ.pop(k, None) for k in ('GH_TOKEN', 'GITHUB_TOKEN')}

        def restore():
            for k, v in saved.items():
                os.environ.pop(k, None)
                if v is not None:
                    os.environ[k] = v
        self.addCleanup(restore)
        self.assertIsNone(prebuilts.github_token())
        os.environ['GITHUB_TOKEN'] = 'b'
        self.assertEqual(prebuilts.github_token(), 'b')
        os.environ['GH_TOKEN'] = 'a'
        self.assertEqual(prebuilts.github_token(), 'a')

    def test_every_platform_has_a_versions_entry(self):
        if not os.path.exists(prebuilts.VERSIONS):
            self.skipTest('no prebuilt/versions/xt7a yet')
        _, sums = prebuilts.read_versions()
        for platform in prebuilts.PLATFORMS:
            self.assertIn(prebuilts.asset_name(platform), sums)
        self.assertIn('prebuilt-include.tar.xz', sums)


class CheckBuildOutputTest(unittest.TestCase):

    def setUp(self):
        sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)),
                                        '..', '..', 'tools', 'ci'))
        import check_build_output
        self.cbo = check_build_output
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)

    def test_platform_comes_from_the_folder_name(self):
        win = self.cbo.expected_files('win-x64-bin')
        linux = self.cbo.expected_files('/x/linux-arm64-bin/')
        self.assertIn('xt7a.exe', win)
        self.assertIn('revbrowser.dll', win)
        self.assertIn('server-community', linux)
        self.assertIn('revsecurity.so', linux)
        self.assertNotIn('revbrowser.so', linux)
        mac = self.cbo.expected_files('mac-bin')
        self.assertIn('xt7a.app', mac)
        self.assertIn('revsecurity.dylib', mac)
        self.assertIn('revxml.bundle', mac)
        self.assertNotIn('revsecurity.bundle', mac)
        with self.assertRaises(SystemExit):
            self.cbo.expected_files('haiku-bin')

    def test_a_missing_file_fails_the_check(self):
        folder = os.path.join(self._tmp.name, 'linux-x86_64-bin')
        os.makedirs(folder)
        files = self.cbo.expected_files(folder)
        for name in files:
            open(os.path.join(folder, name), 'w').close()
        with redirect_stdout(io.StringIO()):
            self.assertEqual(self.cbo.main(['check', folder]), 0)
            os.remove(os.path.join(folder, files[-1]))
            self.assertEqual(self.cbo.main(['check', folder]), 1)

    def test_mac_bundles_are_folders(self):
        folder = os.path.join(self._tmp.name, 'mac-bin')
        for name in self.cbo.expected_files(folder):
            path = os.path.join(folder, name)
            if name.endswith(('.app', '.bundle')):
                os.makedirs(os.path.join(path, 'Contents'))
            else:
                os.makedirs(folder, exist_ok=True)
                open(path, 'w').close()
        with redirect_stdout(io.StringIO()):
            self.assertEqual(self.cbo.main(['check', folder]), 0)
            os.rmdir(os.path.join(folder, 'revzip.bundle', 'Contents'))
            os.rmdir(os.path.join(folder, 'revzip.bundle'))
            self.assertEqual(self.cbo.main(['check', folder]), 1)


if __name__ == '__main__':
    unittest.main()
