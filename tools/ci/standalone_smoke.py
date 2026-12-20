#!/usr/bin/env python3
"""Build a standalone with the packaged IDE's Save as Standalone, for one target.

    python3 tools/ci/standalone_smoke.py build XT7-A-linux-x86_64 linux-x86_64-bin "SteamOS x64" out
    python3 tools/ci/standalone_smoke.py build XT7-A-linux-x86_64 linux-x86_64-bin "SteamOS x64" out user
    python3 tools/ci/standalone_smoke.py check out report.txt

With "user" the engine is taken from the user's Runtime folder instead of
the IDE's, as when the other platforms' engines come from XT7-A-runtimes.

"build" makes a small stack with the server engine, with its Standalone
Settings asking for the one target, and a second stack that the packaged IDE
opens (under a display: CI runs it under xvfb-run). Once the IDE has
started, that stack opens the first and asks revSaveAsStandalone, the code behind File > Save as Standalone
Application, to build it into <out>; the IDE then quits. It fails when no
standalone came out.

The standalone's own script, when it runs as a standalone, writes to the
file named by $XT7A_APP_REPORT the version, the platform, and the GTK and
GDK libraries the process has loaded (from /proc/self/maps), then quits.

"check" reads such a report and fails unless the engine ran and, for a
SteamOS standalone, GTK 2 and GDK 2 came from the app's own lib/ folder:
the host is meant to have no GTK 2 (CI runs it in an Arch Linux container,
SteamOS's base, with GTK 3 and no GTK 2).
"""

import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from ide_smoke import engine_name, ide_paths  # noqa: E402

APP_NAME = 'XT7-ASmoke'

APP_SCRIPT = '''
on openStack
  if the environment is "standalone application" then
    send "appReport" to me in 1 second
  end if
end openStack

on appReport
  local tOut, tMaps
  put the version & cr & the platform & cr into tOut
  -- (the engine reads /proc files as empty: they have no size)
  put shell("cat /proc/" & the processID & "/maps") into tMaps
  repeat for each line tLine in tMaps
    if tLine contains "libgtk-x11-2.0" or tLine contains "libgdk-x11-2.0" then
      put "lib" & tab & word -1 of tLine & cr after tOut
    end if
  end repeat
  put tOut into URL ("binfile:" & $XT7A_APP_REPORT)
  quit 0
end appReport
'''

# The stack the IDE opens: it asks for the build of the app stack. The
# builder closes and deletes the stack it builds, so the handler that asks
# cannot be in that stack.
DRIVER_SCRIPT = '''
on openStack
  send "appBuild" to me in 3 seconds
end openStack

on appBuild
  local tResult, tMain, tUser, tFolder
  put $XT7A_APP_USER_RUNTIME into tFolder
  if tFolder is not empty then
    -- the engine from the user's Runtime folder, not the IDE's
    put revEnvironmentRuntimePath() & "/" & tFolder into tMain
    put revEnvironmentUserRuntimePath() & "/" & tFolder into tUser
    get shell("mkdir -p '" & tUser & "' && rmdir '" & tUser & "' && mv '" & tMain & "' '" & tUser & "'")
  end if
  try
    go invisible stack $XT7A_APP_STACK
    -- no "saved successfully" dialog to wait on
    revSetTestEnvironment true
    dispatch "revSaveAsStandalone" to stack "revSaveAsStandalone" with "%(name)s", $XT7A_APP_OUT
    put the result into tResult
  catch tError
    put "error" && tError into tResult
  end try
  if tFolder is not empty then
    get shell("mv '" & tUser & "' '" & tMain & "'")
    put "user runtime" && tUser & cr before tResult
  end if
  put "built" & tab & tResult into URL ("binfile:" & $XT7A_APP_BUILT)
  quit 0
end appBuild
''' % {'name': APP_NAME}

MAKE_STACK = '''<?lc
create stack "%(name)s"
set the script of stack "%(name)s" to URL ("file:" & $XT7A_APP_SCRIPT)
set the cRevStandaloneSettings["name"] of stack "%(name)s" to "%(name)s"
set the cRevStandaloneSettings[$XT7A_APP_TARGET] of stack "%(name)s" to true
set the cRevStandaloneSettings["inclusions"] of stack "%(name)s" to "search"
save stack "%(name)s" as $XT7A_APP_STACK
create stack "%(name)sDriver"
set the script of stack "%(name)sDriver" to URL ("file:" & $XT7A_APP_DRIVER_SCRIPT)
save stack "%(name)sDriver" as $XT7A_APP_DRIVER
if there is a file $XT7A_APP_STACK and there is a file $XT7A_APP_DRIVER then
  put "made"
else
  put "not made: " & the result
end if
?>
''' % {'name': APP_NAME}


def find_standalone(out):
    """The standalone's launcher path under out, or None."""
    for folder, _, names in os.walk(out):
        if APP_NAME in names:
            return os.path.join(folder, APP_NAME)
    return None


# Save as Standalone's target -> its folder under Runtime
TARGET_FOLDERS = {
    'Linux x64': 'Linux/x86-64', 'Linux arm64': 'Linux/arm64',
    'SteamOS x64': 'SteamOS/x86-64', 'SteamOS arm64': 'SteamOS/arm64',
    'FreeBSD x64': 'FreeBSD/x86-64', 'Haiku x86_64': 'Haiku/x86_64',
}


def build(package, bin_folder, target, out, where='ide'):
    """where "user": the IDE moves the target's engine from its own Runtime
    folder to the user's (revEnvironmentUserRuntimePath, My XT7A/Runtime)
    for the build, as when it comes from XT7-A-runtimes.zip, and back after."""
    package, bin_folder, out = (os.path.abspath(a) for a in (package, bin_folder, out))
    os.makedirs(out, exist_ok=True)
    work = tempfile.mkdtemp(prefix='xt7a-standalone-')
    extra = {}
    if where == 'user':
        extra['XT7A_APP_USER_RUNTIME'] = TARGET_FOLDERS[target]
    return _build(package, bin_folder, target, out, work, extra)


def _build(package, bin_folder, target, out, work, extra_env):
    env = dict(os.environ,
               XT7A_APP_STACK=os.path.join(work, APP_NAME + '.livecode'),
               XT7A_APP_SCRIPT=os.path.join(work, 'script.txt'),
               XT7A_APP_DRIVER=os.path.join(work, APP_NAME + 'Driver.livecode'),
               XT7A_APP_DRIVER_SCRIPT=os.path.join(work, 'driver.txt'),
               XT7A_APP_TARGET=target,
               XT7A_APP_OUT=out,
               XT7A_APP_BUILT=os.path.join(work, 'built.txt'), **extra_env)
    with open(env['XT7A_APP_SCRIPT'], 'w', encoding='utf-8', newline='\n') as f:
        f.write(APP_SCRIPT)
    with open(env['XT7A_APP_DRIVER_SCRIPT'], 'w', encoding='utf-8', newline='\n') as f:
        f.write(DRIVER_SCRIPT)
    maker = os.path.join(work, 'make-stack.lc')
    with open(maker, 'w', encoding='utf-8', newline='\n') as f:
        f.write(MAKE_STACK)
    made = subprocess.run([engine_name(bin_folder, 'server-community'), maker],
                          capture_output=True, timeout=120, env=env)
    if b'made' not in made.stdout:
        print('the server engine could not make the stack:')
        print(made.stdout.decode('utf-8', 'replace'), made.stderr.decode('utf-8', 'replace'))
        return 1
    try:
        run = subprocess.run([ide_paths(package)[0], env['XT7A_APP_DRIVER']], cwd=package,
                             env=env, capture_output=True, timeout=300)
        log = (run.stdout + run.stderr).decode('utf-8', 'replace')
    except subprocess.TimeoutExpired as e:
        log = ((e.stdout or b'') + (e.stderr or b'')).decode('utf-8', 'replace') + '\n(timed out)'
    log = '\n'.join(l for l in log.splitlines() if not l.startswith('[stub]'))
    built = ''
    if os.path.isfile(env['XT7A_APP_BUILT']):
        with open(env['XT7A_APP_BUILT'], encoding='utf-8', errors='replace') as f:
            built = f.read().strip()
    app = find_standalone(out)
    if app is None:
        print('Save as Standalone made no %s for %s (%s)' % (APP_NAME, target, built or 'never ran'))
        print('--- log\n' + log)
        return 1
    print('Save as Standalone built %s for %s' % (os.path.relpath(app, out), target))
    return 0


def check_report(report, steamos):
    """The problems with what a standalone wrote."""
    lines = [l for l in report.replace('\r', '\n').split('\n') if l.strip()]
    if len(lines) < 2:
        return ['the standalone wrote no version and platform']
    problems = []
    if lines[1].strip() != 'Linux':
        problems.append('the standalone says its platform is %r, not Linux' % lines[1].strip())
    libs = [l.split('\t', 1)[1] for l in lines[2:] if l.startswith('lib\t')]
    if steamos:
        for stem in ('libgtk-x11-2.0', 'libgdk-x11-2.0'):
            paths = sorted({p for p in libs if stem in p})
            if not paths:
                problems.append('the standalone did not load %s' % stem)
            for p in paths:
                if '/lib/%s' % stem not in p or p.startswith('/usr/'):
                    problems.append('%s came from %s, not the app\'s lib/' % (stem, p))
    return problems


def check(out, report_path, steamos=True):
    if not os.path.isfile(report_path):
        print('the standalone never wrote its report')
        return 1
    with open(report_path, encoding='utf-8', errors='replace') as f:
        report = f.read()
    problems = check_report(report, steamos)
    if problems:
        print('standalone check failed:\n  ' + '\n  '.join(problems) + '\n--- report\n' + report)
        return 1
    print('standalone ran: ' + ', '.join(report.split()[:2]))
    return 0


def main(argv):
    if len(argv) in (6, 7) and argv[1] == 'build':
        return build(*argv[2:])
    if len(argv) == 4 and argv[1] == 'check':
        return check(argv[2], argv[3])
    print(__doc__)
    return 2


if __name__ == '__main__':
    sys.exit(main(sys.argv))
