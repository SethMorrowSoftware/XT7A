#!/usr/bin/env python3
"""Run the FreeBSD build's tests on FreeBSD itself, in a QEMU virtual machine.

    python3 tools/ci/freebsd_vm.py XT7-A-freebsd-x86_64 freebsd-x86_64-bin

On a Linux x86_64 host with qemu-system-x86_64, qemu-img, ssh and
xorriso (KVM makes it quick; without it QEMU emulates, slowly). It:

  1. downloads FreeBSD's official cloud image (BASIC-CLOUDINIT), checked
     against the SHA-256 the release publishes, into a cache folder
     ($XT7A_VM_CACHE, by default ~/.cache/xt7a-vm), and starts it with a
     throwaway disk on top and a cloud-init seed that lets this script in
     by ssh with a key made for the run;
  2. installs the packages a FreeBSD desktop has (pkg: python3, Xvfb, GTK 2,
     fonts);
  3. copies in the package and the build folder, and runs there
     tools/ci/check_build_output.py --server-test (every engine and external
     is there; the server engine runs tests/smoke) and, under Xvfb,
     tools/ci/ide_smoke.py (the IDE starts, loads its externals, shows its
     toolbar and draws text whole);
  4. shuts the machine down and removes the throwaway disk.

It passes when both tests pass in the machine.
"""

import hashlib
import os
import re
import shutil
import socket
import subprocess
import sys
import tarfile
import tempfile
import time
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

RELEASE = '14.4-RELEASE'
IMAGE_PATH = 'releases/VM-IMAGES/%s/amd64/Latest/' % RELEASE
# The checksums come from FreeBSD's own server; the image from the first
# mirror that answers (FreeBSD's own can be slow), checked against them
OFFICIAL = 'https://download.freebsd.org/'
MIRRORS = ['https://mirror.math.princeton.edu/pub/FreeBSD/',
           'https://ftp.halifax.rwth-aachen.de/freebsd/',
           OFFICIAL]
IMAGE = 'FreeBSD-%s-amd64-BASIC-CLOUDINIT-ufs.qcow2.xz' % RELEASE
CHECKSUMS = 'CHECKSUM.SHA256'

# What the tests need in the machine. gtk2 brings Pango, Cairo, GLib and
# the X11 libraries the engine loads; the DejaVu fonts give Xvfb some text.
PACKAGES = ['python3', 'xorg-vfbserver', 'gtk2', 'dejavu', 'xauth']

# What goes into the machine, besides the package and the build folder
REPO_FILES = ['tools/ci/check_build_output.py', 'tools/ci/ide_smoke.py', 'tests/smoke',
              # IDE stacks tests/smoke/damaged-stacks.lc opens
              'ide/Tools/Toolset/palettes/revprinterchooser.rev',
              'ide/Tools/Toolset/palettes/revrestore.livecode']


def log(msg):
    print('freebsd_vm: ' + msg, flush=True)


def sha256(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for block in iter(lambda: f.read(1 << 20), b''):
            h.update(block)
    return h.hexdigest()


def checksum_for(text, name):
    """The SHA-256 a FreeBSD CHECKSUM.SHA256 file gives a file:
    'SHA256 (name) = hash'."""
    for line in text.splitlines():
        m = re.match(r'SHA256 \((.+)\) = ([0-9a-f]{64})$', line.strip())
        if m and m.group(1) == name:
            return m.group(2)
    raise SystemExit('%s does not list %s' % (CHECKSUMS, name))


def user_data(public_key):
    """The cloud-init seed (FreeBSD's nuageinit): root may log in by ssh with
    the run's key only."""
    key = public_key.strip()
    return ('#cloud-config\n'
            'ssh_authorized_keys:\n'
            '  - %s\n'
            'runcmd:\n'
            '  - mkdir -p /root/.ssh\n'
            '  - chmod 700 /root/.ssh\n'
            '  - echo "%s" > /root/.ssh/authorized_keys\n'
            '  - chmod 600 /root/.ssh/authorized_keys\n'
            '  - echo "PermitRootLogin prohibit-password" >> /etc/ssh/sshd_config\n'
            '  - echo "PasswordAuthentication no" >> /etc/ssh/sshd_config\n'
            '  - service sshd restart\n') % (key, key)


def cached_image(cache):
    os.makedirs(cache, exist_ok=True)
    qcow = os.path.join(cache, IMAGE[:-len('.xz')])
    if os.path.isfile(qcow):
        return qcow
    with urllib.request.urlopen(OFFICIAL + IMAGE_PATH + CHECKSUMS, timeout=60) as r:
        want = checksum_for(r.read().decode('utf-8', 'replace'), IMAGE)
    xz = os.path.join(cache, IMAGE)
    for mirror in MIRRORS:
        log('downloading ' + mirror + IMAGE_PATH + IMAGE)
        try:
            with urllib.request.urlopen(mirror + IMAGE_PATH + IMAGE, timeout=120) as r, \
                    open(xz + '.part', 'wb') as f:
                shutil.copyfileobj(r, f, 1 << 20)
        except OSError as e:
            log('%s: %s' % (mirror, e))
            continue
        got = sha256(xz + '.part')
        if got == want:
            break
        log('%s: SHA-256 %s, FreeBSD says %s' % (mirror, got, want))
    else:
        if os.path.exists(xz + '.part'):
            os.remove(xz + '.part')
        raise SystemExit('could not download a good %s from any mirror' % IMAGE)
    os.replace(xz + '.part', xz)
    subprocess.run(['xz', '-d', '-k', '-T0', xz], check=True)
    os.remove(xz)
    return qcow


def free_port():
    with socket.socket() as s:
        s.bind(('127.0.0.1', 0))
        return s.getsockname()[1]


class Machine:
    def __init__(self, work, image):
        self.work = work
        self.key = os.path.join(work, 'key')
        subprocess.run(['ssh-keygen', '-q', '-t', 'ed25519', '-N', '', '-f', self.key], check=True)
        with open(self.key + '.pub') as f:
            public = f.read()
        seed = os.path.join(work, 'seed')
        os.makedirs(seed)
        with open(os.path.join(seed, 'user-data'), 'w') as f:
            f.write(user_data(public))
        with open(os.path.join(seed, 'meta-data'), 'w') as f:
            f.write('instance-id: xt7a-test\nlocal-hostname: xt7a-test\n')
        self.seed_iso = os.path.join(work, 'seed.iso')
        subprocess.run(['xorriso', '-as', 'mkisofs', '-quiet', '-o', self.seed_iso, '-V', 'cidata',
                        '-J', '-r', seed], check=True)
        self.disk = os.path.join(work, 'disk.qcow2')
        subprocess.run(['qemu-img', 'create', '-q', '-f', 'qcow2', '-b', image, '-F', 'qcow2',
                        self.disk, '20G'], check=True)
        self.port = free_port()
        self.console = os.path.join(work, 'console.log')
        kvm = os.access('/dev/kvm', os.R_OK | os.W_OK)
        cmd = ['qemu-system-x86_64', '-m', '4096', '-smp', '4', '-display', 'none',
               '-serial', 'file:' + self.console, '-monitor', 'none',
               '-drive', 'file=%s,if=virtio' % self.disk,
               '-drive', 'file=%s,media=cdrom' % self.seed_iso,
               '-netdev', 'user,id=n0,hostfwd=tcp:127.0.0.1:%d-:22' % self.port,
               '-device', 'virtio-net-pci,netdev=n0']
        cmd += ['-enable-kvm', '-cpu', 'host'] if kvm else ['-cpu', 'max']
        log('starting FreeBSD %s (%s)' % (RELEASE, 'KVM' if kvm else 'emulated'))
        self.qemu = subprocess.Popen(cmd, stdin=subprocess.DEVNULL)

    def ssh_args(self):
        return ['-i', self.key, '-o', 'StrictHostKeyChecking=no', '-o', 'UserKnownHostsFile=/dev/null',
                '-o', 'LogLevel=ERROR', '-o', 'ConnectTimeout=10']

    def run(self, command, check=True, timeout=1800):
        log('$ ' + command)
        r = subprocess.run(['ssh', '-n'] + self.ssh_args() + ['-p', str(self.port), 'root@127.0.0.1', command],
                           stdin=subprocess.DEVNULL, timeout=timeout)
        if check and r.returncode != 0:
            raise SystemExit('the command failed in the machine (exit %d)' % r.returncode)
        return r.returncode

    def wait(self, limit=900):
        end = time.time() + limit
        while time.time() < end:
            if self.qemu.poll() is not None:
                raise SystemExit('QEMU stopped (exit %d)' % self.qemu.returncode)
            r = subprocess.run(['ssh'] + self.ssh_args() + ['-p', str(self.port), 'root@127.0.0.1', 'true'],
                               capture_output=True)
            if r.returncode == 0:
                return
            time.sleep(5)
        raise SystemExit('the machine did not let ssh in within %d s; console:\n%s'
                         % (limit, self.tail()))

    def put(self, local, remote):
        subprocess.run(['scp', '-q'] + self.ssh_args() + ['-P', str(self.port), local,
                        'root@127.0.0.1:' + remote], check=True)

    def tail(self):
        try:
            with open(self.console, errors='replace') as f:
                return f.read()[-3000:]
        except OSError:
            return ''

    def stop(self):
        if self.qemu.poll() is None:
            subprocess.run(['ssh'] + self.ssh_args() + ['-p', str(self.port), 'root@127.0.0.1',
                            'shutdown -p now'], capture_output=True)
            try:
                self.qemu.wait(60)
            except subprocess.TimeoutExpired:
                self.qemu.kill()


def bundle(path, package, bin_folder):
    with tarfile.open(path, 'w:gz') as t:
        t.add(package, arcname=os.path.basename(os.path.normpath(package)))
        t.add(bin_folder, arcname=os.path.basename(os.path.normpath(bin_folder)))
        for rel in REPO_FILES:
            t.add(os.path.join(ROOT, rel), arcname=rel)


def install_command():
    """The packages the tests need, from FreeBSD's repositories. A download
    can fail for a moment (Haiku's did in 7.4.3's tag build), so each step
    is tried again, up to five times, before the run gives up."""
    env = 'env ASSUME_ALWAYS_YES=yes IGNORE_OSVERSION=yes '
    steps = [env + 'pkg bootstrap -f', env + 'pkg update -f', env + 'pkg install -y ' + ' '.join(PACKAGES)]
    return ' && '.join('(for i in 1 2 3 4 5; do %s && exit 0; sleep 15; done; exit 1)' % step for step in steps)


def main(argv):
    if len(argv) != 3:
        print(__doc__)
        return 2
    package, bin_folder = (os.path.abspath(a) for a in argv[1:])
    cache = os.environ.get('XT7A_VM_CACHE') or os.path.expanduser('~/.cache/xt7a-vm')
    image = cached_image(cache)
    work = tempfile.mkdtemp(prefix='xt7a-freebsd-vm-')
    machine = None
    try:
        tgz = os.path.join(work, 'test.tgz')
        bundle(tgz, package, bin_folder)
        machine = Machine(work, image)
        machine.wait()
        log('the machine is up')
        # (nothing may wait for an answer: ssh -n, and pkg's own yes)
        machine.run(install_command(), timeout=5400)
        machine.put(tgz, '/root/test.tgz')
        pkg, binf = os.path.basename(package), os.path.basename(bin_folder)
        machine.run('mkdir -p /root/t && tar -xzf /root/test.tgz -C /root/t')
        server = machine.run('cd /root/t && python3 tools/ci/check_build_output.py %s --server-test' % binf,
                             check=False)
        # (Xvfb's first start builds its font cache: wait for its socket)
        ide = machine.run('cd /root/t && (Xvfb :7 -screen 0 1280x800x24 >/tmp/xvfb.log 2>&1 &) && '
                          'for i in $(seq 120); do [ -S /tmp/.X11-unix/X7 ] && break; sleep 1; done && '
                          'ls -l /tmp/.X11-unix/X7 && '
                          'env DISPLAY=:7 python3 tools/ci/ide_smoke.py %s %s' % (pkg, binf),
                          check=False)
        if ide != 0:
            # where it went wrong: the IDE once more, under gdb
            machine.run('env ASSUME_ALWAYS_YES=yes pkg install -y gdb >/dev/null && cd /root/t/%s && '
                        'env DISPLAY=:7 timeout 120 gdb -batch -ex run -ex bt -ex "x/3i \\$pc" '
                        './xt7a 2>&1 | grep -v "^\\[New \\|^\\[Thread" | tail -60; '
                        'grep -m3 -E "^(model name|flags)|AVX" /var/run/dmesg.boot' % pkg, check=False, timeout=1800)
        log('server test: %s, IDE test: %s' % ('passed' if server == 0 else 'FAILED',
                                                'passed' if ide == 0 else 'FAILED'))
        return 0 if server == 0 and ide == 0 else 1
    finally:
        if machine:
            machine.stop()
        shutil.rmtree(work, ignore_errors=True)


if __name__ == '__main__':
    sys.exit(main(sys.argv))
