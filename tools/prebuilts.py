#!/usr/bin/env python3
"""Fetch the prebuilt third-party libraries the XT7-A build links against.

LiveCode's own download server no longer serves the prebuilt OpenSSL, Curl
and ICU libraries that LiveCode 7 expects in prebuilt/. XT7-A publishes them
as assets of a GitHub release of this repository; prebuilt/versions/xt7a
names that release and the SHA-256 of every asset, and this script
downloads, checks and unpacks the ones a platform needs:

    python3 tools/prebuilts.py fetch win32-x64
    python3 tools/prebuilts.py fetch linux-x86_64
    python3 tools/prebuilts.py list

Each asset is a .tar.xz holding lib/<platform>/<arch>/ (and the shared
include/ in prebuilt-include.tar.xz), unpacked over prebuilt/. An asset
already unpacked at the same checksum is not fetched again.

    python3 tools/prebuilts.py pack <prebuilt-folder> <out-folder>

makes the assets from a prebuilt/ folder that holds them, and prints the
lines for prebuilt/versions/xt7a.

XT7A_PREBUILTS_URL, when set, is a folder URL to download the assets from
instead of the GitHub release (a mirror, or file:///path for an offline
build); the checksums are checked all the same.

GH_TOKEN or GITHUB_TOKEN, when set (and XT7A_PREBUILTS_URL is not), is
used to download through the GitHub API, which is the only way to reach the
release while the repository is private; CI passes the workflow's own token.
The token goes to api.github.com only, never to the address GitHub
redirects the download to.

A "source" line in prebuilt/versions/xt7a names another public repository
whose release of the same name holds the same assets. When this repository
has no such release, or its release lacks an asset, the asset is downloaded
from there instead, without the token; the checksums are checked all the
same, so a different file is refused. The "mirror" command copies the whole
set from there for this repository's own release:

    python3 tools/prebuilts.py mirror <out-folder>
"""

import hashlib
import json
import os
import sys
import tarfile
import urllib.error
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PREBUILT = os.path.join(ROOT, 'prebuilt')
VERSIONS = os.path.join(PREBUILT, 'versions', 'xt7a')
REPO = 'saracen36/XT7A'

# platform name -> folder under prebuilt/lib
PLATFORMS = {
    'win32-x64': 'win32/x64',
    'win32-x86': 'win32/x86',
    'linux-x86_64': 'linux/x86_64',
    'linux-x86': 'linux/x86',
    'linux-arm64': 'linux/arm64',
    'linux-arm': 'linux/arm',
    'linux-riscv64': 'linux/riscv64',
    'mac': 'mac',
    'haiku-x86_64': 'haiku/x86_64',
    'freebsd-x86_64': 'freebsd/x86_64',
}


def asset_name(platform):
    return 'prebuilt-%s.tar.xz' % platform


def _read(path):
    """Return (release tag, {asset name: sha256}, source repository or None)."""
    tag = None
    source = None
    sums = {}
    with open(path, encoding='utf-8') as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith('#'):
                continue
            key, _, value = line.partition(' ')
            value = value.strip()
            if key == 'release':
                tag = value
            elif key == 'source' and _is_repo(value):
                source = value
            elif len(key) == 64 and all(c in '0123456789abcdef' for c in key) and value:
                sums[value] = key
            else:
                raise SystemExit('%s: cannot read the line %r' % (path, line))
    if tag is None:
        raise SystemExit('%s names no release' % path)
    return tag, sums, source


def _is_repo(value):
    """True for owner/name made of the characters GitHub allows in both."""
    owner, slash, name = value.partition('/')
    allowed = set('abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.')
    return bool(slash and owner and name and set(owner + name) <= allowed
                and name not in ('.', '..'))


def read_versions(path=VERSIONS):
    """Return (release tag, {asset name: sha256})."""
    return _read(path)[:2]


def read_source(path=VERSIONS):
    """The repository of the "source" line (owner/name), or None."""
    return _read(path)[2]


def sha256(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for block in iter(lambda: f.read(1 << 20), b''):
            h.update(block)
    return h.hexdigest()


def safe_extract(archive, dest):
    """Unpack archive into dest, refusing links and paths that leave dest.

    Returns the names of the files unpacked, '/'-separated."""
    with tarfile.open(archive, 'r:xz') as tar:
        base = os.path.realpath(dest)
        for member in tar.getmembers():
            target = os.path.realpath(os.path.join(dest, member.name))
            if not (target == base or target.startswith(base + os.sep)):
                raise SystemExit('%s: unsafe path %s' % (archive, member.name))
            if not (member.isfile() or member.isdir()):
                raise SystemExit('%s: only files and folders are allowed (%s)' % (archive, member.name))
        files = [m.name for m in tar.getmembers() if m.isfile()]
        if hasattr(tarfile, 'data_filter'):
            tar.extractall(dest, filter='data')
        else:
            tar.extractall(dest)
    return files


def asset_url(tag, name):
    base = os.environ.get('XT7A_PREBUILTS_URL')
    if base:
        return base.rstrip('/') + '/' + name
    return release_url(REPO, tag, name)


def release_url(repo, tag, name):
    return 'https://github.com/%s/releases/download/%s/%s' % (repo, tag, name)


API = 'https://api.github.com'


class MissingAsset(SystemExit):
    """The release is there and does not hold the asset."""


def github_token():
    return os.environ.get('GH_TOKEN') or os.environ.get('GITHUB_TOKEN') or None


def _api_request(url, token, accept):
    req = urllib.request.Request(url)
    req.add_header('Accept', accept)
    req.add_header('X-GitHub-Api-Version', '2022-11-28')
    # Unredirected: urllib does not carry it to the storage host GitHub
    # redirects an asset download to.
    req.add_unredirected_header('Authorization', 'Bearer ' + token)
    return req


def asset_request(tag, name, token=None, urlopen=None):
    """The request that downloads asset name of release tag.

    With a token and no XT7A_PREBUILTS_URL, the asset is looked up through
    the GitHub API; otherwise asset_url() is used as it is.
    """
    if token is None or os.environ.get('XT7A_PREBUILTS_URL'):
        return urllib.request.Request(asset_url(tag, name))
    urlopen = urlopen or urllib.request.urlopen
    url = '%s/repos/%s/releases/tags/%s' % (API, REPO, tag)
    with urlopen(_api_request(url, token, 'application/vnd.github+json')) as response:
        release = json.load(response)
    for asset in release.get('assets', []):
        if asset.get('name') == name:
            return _api_request(asset['url'], token, 'application/octet-stream')
    raise MissingAsset('release %s has no asset %s' % (tag, name))


def stamp_holds(stamp, expected, prebuilt):
    """True when stamp says the asset with checksum expected was unpacked
    and every file it unpacked is still there.

    The stamp lives in prebuilt/downloads, which CI caches without the
    unpacked files, so the checksum alone does not prove anything is there.
    """
    if not os.path.exists(stamp):
        return False
    with open(stamp, encoding='utf-8') as f:
        lines = [l.rstrip('\n') for l in f]
    if not lines or lines[0].strip() != expected or len(lines) < 2:
        return False
    return all(os.path.isfile(os.path.join(prebuilt, *n.split('/'))) for n in lines[1:] if n)


def _save(req, path):
    tmp = path + '.part'
    with urllib.request.urlopen(req) as response, open(tmp, 'wb') as out:
        while True:
            block = response.read(1 << 20)
            if not block:
                break
            out.write(block)
    os.replace(tmp, path)


def download(tag, name, path, source=None):
    """Download asset name of release tag to path.

    From this repository's release (or XT7A_PREBUILTS_URL). When the release
    or the asset is not there and source names another repository, from that
    repository's release of the same name, without the token.
    """
    try:
        req = asset_request(tag, name, github_token())
        print('%s: downloading %s' % (name, req.full_url))
        _save(req, path)
        return
    except urllib.error.HTTPError as e:
        if e.code != 404:
            raise
        missing = 'HTTP 404'
    except MissingAsset as e:
        missing = str(e)
    if not source or os.environ.get('XT7A_PREBUILTS_URL') or source.lower() == REPO.lower():
        raise SystemExit('%s: not found (%s)' % (name, missing))
    url = release_url(source, tag, name)
    print('%s: not in %s (%s); downloading %s' % (name, REPO, missing, url))
    _save(urllib.request.Request(url), path)


def fetch_asset(tag, name, expected, prebuilt=PREBUILT, source=None):
    cache = os.path.join(prebuilt, 'downloads')
    os.makedirs(cache, exist_ok=True)
    stamp = os.path.join(cache, name + '.unpacked')
    if stamp_holds(stamp, expected, prebuilt):
        print('%s: already unpacked' % name)
        return
    path = os.path.join(cache, name)
    if not (os.path.exists(path) and sha256(path) == expected):
        download(tag, name, path, source)
    actual = sha256(path)
    if actual != expected:
        os.remove(path)
        raise SystemExit('%s: SHA-256 is %s, expected %s' % (name, actual, expected))
    files = safe_extract(path, prebuilt)
    with open(stamp, 'w', encoding='utf-8', newline='\n') as f:
        f.write(expected + '\n' + ''.join(n + '\n' for n in files))
    print('%s: unpacked into prebuilt/' % name)


def fetch(platforms, versions=VERSIONS, prebuilt=PREBUILT):
    tag, sums, source = _read(versions)
    for name in ['prebuilt-include.tar.xz'] + [asset_name(p) for p in platforms]:
        if name not in sums:
            raise SystemExit('%s is not in %s' % (name, versions))
        fetch_asset(tag, name, sums[name], prebuilt, source)


def mirror(out, versions=VERSIONS):
    """Download every asset the versions file names into out, checked, and
    write SHA256SUMS.txt beside them: the files of this repository's own
    release of that name. Returns the release tag."""
    tag, sums, source = _read(versions)
    os.makedirs(out, exist_ok=True)
    for name, expected in sorted(sums.items()):
        path = os.path.join(out, name)
        if not (os.path.exists(path) and sha256(path) == expected):
            download(tag, name, path, source)
        actual = sha256(path)
        if actual != expected:
            os.remove(path)
            raise SystemExit('%s: SHA-256 is %s, expected %s' % (name, actual, expected))
    with open(os.path.join(out, 'SHA256SUMS.txt'), 'w', encoding='utf-8', newline='\n') as f:
        f.write(''.join('%s %s\n' % (h, n) for n, h in sorted(sums.items())))
    print('%s: %d assets in %s' % (tag, len(sums), out))
    return tag


def _pack_filter(info):
    """Leave out backups and Finder files; store no owner or timestamp."""
    leaf = info.name.rsplit('/', 1)[-1]
    if leaf == '.DS_Store' or leaf.endswith('.bak') or '.bak-' in leaf:
        return None
    if not (info.isfile() or info.isdir()):
        return None
    info.uid = info.gid = 0
    info.uname = info.gname = ''
    info.mtime = 0
    info.mode = 0o755 if info.isdir() else 0o644
    return info


def pack(src, out):
    """Make the assets from src (a prebuilt/ folder); return {name: sha256}."""
    os.makedirs(out, exist_ok=True)
    jobs = [('prebuilt-include.tar.xz', ['include'])]
    for platform, folder in sorted(PLATFORMS.items()):
        if os.path.isdir(os.path.join(src, 'lib', folder)):
            jobs.append((asset_name(platform), ['lib/' + folder]))
    sums = {}
    for name, members in jobs:
        path = os.path.join(out, name)
        with tarfile.open(path, 'w:xz', format=tarfile.PAX_FORMAT) as tar:
            for member in members:
                tar.add(os.path.join(src, member), arcname=member, filter=_pack_filter)
        sums[name] = sha256(path)
        print('%s %s' % (sums[name], name))
    return sums


def main(argv):
    if len(argv) >= 2 and argv[1] == 'list':
        for platform in sorted(PLATFORMS):
            print(platform)
        return
    if len(argv) >= 3 and argv[1] == 'fetch':
        unknown = [p for p in argv[2:] if p not in PLATFORMS]
        if unknown:
            raise SystemExit('unknown platform: %s (see "list")' % ', '.join(unknown))
        fetch(argv[2:])
        return
    if len(argv) == 4 and argv[1] == 'pack':
        pack(argv[2], argv[3])
        return
    if len(argv) == 3 and argv[1] == 'mirror':
        mirror(argv[2])
        return
    if len(argv) == 2 and argv[1] == 'release':
        print(read_versions()[0])
        return
    print(__doc__)
    raise SystemExit(2)


if __name__ == '__main__':
    main(sys.argv)
