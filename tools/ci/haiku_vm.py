#!/usr/bin/env python3
"""Run the Haiku build's tests on Haiku itself, in a QEMU virtual machine.

    python3 tools/ci/haiku_vm.py XT7-A-haiku-x86_64 haiku-x86_64-bin

On a Linux x86_64 host with qemu-system-x86_64 and Haiku's host tools
(tools/haiku_sysroot.py puts them in $HAIKU_CROSS_DIR/hosttools; this
uses bfs_shell, which reads and writes Haiku's file system). KVM makes it
quick; without it QEMU emulates, slowly. It:

  1. downloads Haiku R1/beta6's official image (anyboot), checked against
     the SHA-256 the release publishes, into a cache folder
     ($XT7A_VM_CACHE, by default ~/.cache/xt7a-vm);
  2. copies it and puts a boot script into the copy, and makes a second
     disk with the package, the build folder and the tests on it;
  3. starts Haiku with both. The boot script installs what a Haiku desktop
     needs for the engine from HaikuPorts (Xlibe, Pango, Cairo, GLib,
     Python), runs tools/ci/check_build_output.py --server-test (every
     engine and external is there; the server engine runs tests/smoke) and
     tools/ci/ide_smoke.py (the IDE starts on Haiku's own screen, loads its
     externals, shows its toolbar and draws text whole), writes what they
     said onto the second disk and shuts Haiku down;
  4. reads the results back and removes the copies.

It passes when both tests pass in the machine.
"""

import hashlib
import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

RELEASE = 'r1beta6'
IMAGE_BASE = 'https://mirrors.rit.edu/haiku/%s/' % RELEASE
IMAGE = 'haiku-%s-x86_64-anyboot.iso' % RELEASE

# The disk the tests go on, as Haiku names it
VOLUME = 'xt7atest'

# HaikuPorts packages the engine loads, and Python for the tests
PACKAGES = ['xlibe', 'pango', 'cairo', 'glib2', 'gdk_pixbuf', 'fontconfig', 'harfbuzz',
            'libiconv', 'python3.10']

REPO_FILES = ['tools/ci/check_build_output.py', 'tools/ci/ide_smoke.py', 'tests/smoke',
              # IDE stacks tests/smoke/damaged-stacks.lc opens
              'ide/Tools/Toolset/palettes/revprinterchooser.rev',
              'ide/Tools/Toolset/palettes/revrestore.livecode']

BOOT_SCRIPT = r'''#!/bin/sh
# was OXTB7, now XT7-A's test run (tools/ci/haiku_vm.py): runs once, then shuts Haiku down
D=/%(volume)s
[ -d $D ] || mountvolume %(volume)s
exec > $D/run.log 2>&1
echo "Haiku $(uname -v)"
# the network first: DHCP takes a moment (QEMU's network passes no ping)
for i in $(seq 30); do pkgman refresh && break; sleep 5; done
# a download can still fail ("Server not found" took 7.4.3's tag build):
# try again, from a fresh list of the repositories, before giving up
OK=1
for i in $(seq 5); do
  pkgman install -y %(packages)s && { OK=0; break; }
  echo "pkgman install failed (try $i), trying again"
  sleep 15
  pkgman refresh
done
echo "pkgman: $OK"
cd $D
PY=$(ls /bin/python3* /boot/system/bin/python3* 2>/dev/null | head -1)
$PY tools/ci/check_build_output.py %(bin)s --server-test > $D/server.log 2>&1
echo $? > $D/server.rc
$PY tools/ci/ide_smoke.py %(package)s %(bin)s > $D/ide.log 2>&1
echo $? > $D/ide.rc
# the IDE's pictures of text, for a person to look at
mkdir -p $D/pictures && cp /tmp/xt7a-ide-smoke-*/text-* $D/pictures/ 2>/dev/null
sync
shutdown -q
'''


def log(msg):
    print('haiku_vm: ' + msg, flush=True)


def sha256(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for block in iter(lambda: f.read(1 << 20), b''):
            h.update(block)
    return h.hexdigest()


def checksum_of(text, name):
    """The SHA-256 in a Haiku .sha256 file: 'SHA256 (name) = hash' or
    'hash  name'."""
    for line in text.splitlines():
        line = line.strip()
        m = re.match(r'SHA256 \((.+)\) = ([0-9a-f]{64})$', line)
        if m and m.group(1) == name:
            return m.group(2)
        m = re.match(r'([0-9a-f]{64})\s+\*?(\S+)$', line)
        if m and m.group(2) == name:
            return m.group(1)
    raise SystemExit('the checksum file does not list %s' % name)


def bfs_partition(image):
    """Where the anyboot image's Haiku partition (MBR type 0xeb) starts
    and ends, in bytes."""
    with open(image, 'rb') as f:
        mbr = f.read(512)
    if mbr[510:512] != b'\x55\xaa':
        raise SystemExit('%s has no partition table' % image)
    for i in range(4):
        entry = mbr[446 + 16 * i: 446 + 16 * (i + 1)]
        if entry[4] == 0xeb:
            start = int.from_bytes(entry[8:12], 'little')
            count = int.from_bytes(entry[12:16], 'little')
            return start * 512, (start + count) * 512
    raise SystemExit('%s has no Haiku partition' % image)


def boot_script(package, bin_folder):
    return BOOT_SCRIPT % {'volume': VOLUME, 'packages': ' '.join(PACKAGES),
                          'package': package, 'bin': bin_folder}


def cached_image(cache):
    os.makedirs(cache, exist_ok=True)
    iso = os.path.join(cache, IMAGE)
    if os.path.isfile(iso):
        return iso
    with urllib.request.urlopen(IMAGE_BASE + IMAGE + '.sha256', timeout=60) as r:
        want = checksum_of(r.read().decode('utf-8', 'replace'), IMAGE)
    log('downloading ' + IMAGE_BASE + IMAGE)
    with urllib.request.urlopen(IMAGE_BASE + IMAGE, timeout=300) as r, open(iso + '.part', 'wb') as f:
        shutil.copyfileobj(r, f, 1 << 20)
    got = sha256(iso + '.part')
    if got != want:
        os.remove(iso + '.part')
        raise SystemExit('%s: SHA-256 %s, Haiku says %s' % (IMAGE, got, want))
    os.replace(iso + '.part', iso)
    return iso


class Bfs:
    """Haiku's bfs_shell, on a disk image or a partition of one."""

    def __init__(self, hosttools, image, start=None, end=None):
        self.tool = os.path.join(hosttools, 'bfs_shell')
        self.env = dict(os.environ, LD_LIBRARY_PATH=hosttools)
        self.args = [image]
        if start is not None:
            self.args = ['--start-offset', str(start), '--end-offset', str(end), image]

    def initialize(self, name):
        subprocess.run([self.tool, '--initialize'] + self.args + [name], env=self.env,
                       check=True, capture_output=True)

    def commands(self, lines):
        r = subprocess.run([self.tool] + self.args, input=('\n'.join(lines + ['quit']) + '\n').encode(),
                           env=self.env, capture_output=True)
        out = r.stdout.decode('utf-8', 'replace')
        if r.returncode != 0 or 'Error' in out:
            raise SystemExit('bfs_shell failed:\n' + out + r.stderr.decode('utf-8', 'replace'))
        return out


def main(argv):
    if len(argv) != 3:
        print(__doc__)
        return 2
    package, bin_folder = (os.path.abspath(a) for a in argv[1:])
    cross = os.environ.get('HAIKU_CROSS_DIR') or os.path.join(
        ROOT, 'prebuilt', 'haiku-additional-support', 'haiku-cross')
    hosttools = os.path.join(cross, 'hosttools')
    if not os.path.isfile(os.path.join(hosttools, 'bfs_shell')):
        raise SystemExit('no bfs_shell in %s: run tools/haiku_sysroot.py first' % hosttools)
    cache = os.environ.get('XT7A_VM_CACHE') or os.path.expanduser('~/.cache/xt7a-vm')
    iso = cached_image(cache)
    work = tempfile.mkdtemp(prefix='xt7a-haiku-vm-')
    try:
        # The test files, without the build's debug symbols
        stage = os.path.join(work, 'stage')
        pkg, binf = os.path.basename(package), os.path.basename(bin_folder)
        shutil.copytree(package, os.path.join(stage, pkg), symlinks=True)
        shutil.copytree(bin_folder, os.path.join(stage, binf), symlinks=True,
                        ignore=lambda d, names: [n for n in names if n.endswith('.dbg')])
        for rel in REPO_FILES:
            src, dest = os.path.join(ROOT, rel), os.path.join(stage, rel)
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            (shutil.copytree if os.path.isdir(src) else shutil.copy2)(src, dest)

        data = os.path.join(work, 'data.img')
        with open(data, 'wb') as f:
            f.truncate(2 << 30)
        disk = Bfs(hosttools, data)
        disk.initialize(VOLUME)
        disk.commands(['cp -r :%s/%s /myfs/' % (stage, name) for name in os.listdir(stage)])

        boot = os.path.join(work, 'boot.img')
        shutil.copyfile(iso, boot)
        start, end = bfs_partition(boot)
        script = os.path.join(work, 'UserBootscript')
        with open(script, 'w', newline='\n') as f:
            f.write(boot_script(pkg, binf))
        os.chmod(script, 0o755)
        Bfs(hosttools, boot, start, end).commands(
            # (bfs_shell cannot copy over a file that is there)
            ['rm /myfs/home/config/settings/boot/UserBootscript',
             'cp :%s /myfs/home/config/settings/boot/UserBootscript' % script,
             'chmod 755 /myfs/home/config/settings/boot/UserBootscript',
             # With Locale settings there, Haiku goes straight to the desktop
             # instead of asking whether to install it or try it
             'touch "/myfs/home/config/settings/Locale settings"'])

        console = os.path.join(work, 'console.log')
        kvm = os.access('/dev/kvm', os.R_OK | os.W_OK)
        cmd = ['qemu-system-x86_64', '-m', '4096', '-smp', '2', '-display', 'none', '-vga', 'std',
               '-serial', 'file:' + console, '-monitor', 'none', '-no-reboot',
               '-drive', 'file=%s,format=raw,if=ide,index=0' % boot,
               '-drive', 'file=%s,format=raw,if=ide,index=1' % data,
               '-netdev', 'user,id=n0', '-device', 'e1000,netdev=n0']
        cmd += ['-enable-kvm', '-cpu', 'host'] if kvm else ['-cpu', 'max']
        log('starting Haiku %s (%s)' % (RELEASE, 'KVM' if kvm else 'emulated'))
        qemu = subprocess.Popen(cmd, stdin=subprocess.DEVNULL)
        limit = int(os.environ.get('XT7A_VM_MINUTES', '40')) * 60
        try:
            qemu.wait(limit)
        except subprocess.TimeoutExpired:
            qemu.kill()
            qemu.wait()
            log('Haiku did not shut down within %d minutes' % (limit // 60))

        results = os.path.join(work, 'results')
        os.makedirs(results)
        for name in ('run.log', 'server.log', 'server.rc', 'ide.log', 'ide.rc'):
            try:
                disk.commands(['cp /myfs/%s :%s/%s' % (name, results, name)])
            except SystemExit:
                pass
        keep = os.environ.get('XT7A_VM_RESULTS')
        if keep:
            os.makedirs(keep, exist_ok=True)
            try:
                disk.commands(['cp -r /myfs/pictures :%s' % keep])
            except SystemExit:
                pass

        def read(name):
            try:
                with open(os.path.join(results, name), errors='replace') as f:
                    return f.read()
            except OSError:
                return ''
        for name in ('run.log', 'server.log', 'ide.log'):
            print('--- %s\n%s' % (name, read(name)))
        if not read('run.log'):
            with open(console, errors='replace') as f:
                print('--- the end of the console\n' + f.read()[-4000:])
        server, ide = read('server.rc').strip(), read('ide.rc').strip()
        log('server test: %s, IDE test: %s' % ('passed' if server == '0' else 'FAILED (%s)' % (server or 'no result'),
                                                'passed' if ide == '0' else 'FAILED (%s)' % (ide or 'no result')))
        return 0 if server == '0' and ide == '0' else 1
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == '__main__':
    sys.exit(main(sys.argv))
