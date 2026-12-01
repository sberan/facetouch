#!/usr/bin/env python3
"""Exercise Sparkle using disposable apps, a temporary key, and a loopback feed."""
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import os
import plistlib
import subprocess
import tempfile
import threading
import time
import uuid

ROOT = Path(__file__).resolve().parent.parent
os.chdir(ROOT)
subprocess.run(['bash', 'scripts/fetch-sparkle-tools.sh'], check=True)
work = Path(tempfile.mkdtemp(prefix='updater-test-', dir=ROOT / '.build'))
framework = ROOT / 'FaceTouch.app/Contents/Frameworks/Sparkle.framework'
assert framework.exists(), 'Run bash build.sh first'
entitlements = work / 'test.entitlements'
entitlements.write_bytes(plistlib.dumps({'com.apple.security.cs.disable-library-validation': True}))


def run(*args, **kwargs):
    result = subprocess.run([str(a) for a in args], capture_output=True, text=True, **kwargs)
    if result.returncode != 0:
        raise RuntimeError(f'{args[0]} exited {result.returncode}:\n{result.stdout}\n{result.stderr}')
    return result.stdout.strip()


def sign(app):
    run('codesign', '--force', '--sign', '-', '--options', 'runtime', '--entitlements', entitlements, app)
    run('codesign', '--verify', '--deep', '--strict', app)


template = work / 'template/Updater Test.app'
(template / 'Contents/MacOS').mkdir(parents=True)
(template / 'Contents/Frameworks').mkdir()
run('ditto', framework, template / 'Contents/Frameworks/Sparkle.framework')
run('swiftc', 'Tests/UpdaterHarness/main.swift', '-F', framework.parent, '-framework', 'Sparkle',
    '-Xlinker', '-rpath', '-Xlinker', '@executable_path/../Frameworks',
    '-o', template / 'Contents/MacOS/UpdaterTest')
base = {
    'CFBundleIdentifier': 'com.facetouch.updater-test-' + uuid.uuid4().hex,
    'CFBundleName': 'Updater Test', 'CFBundleExecutable': 'UpdaterTest',
    'CFBundlePackageType': 'APPL', 'CFBundleVersion': '1',
    'CFBundleShortVersionString': '1.0', 'LSMinimumSystemVersion': '14.0', 'LSUIElement': True,
    'SUEnableAutomaticChecks': True, 'SUAutomaticallyUpdate': True,
    'SUVerifyUpdateBeforeExtraction': True, 'SURequireSignedFeed': True,
    'SUSignedFeedFailureExpirationInterval': 0,
    'NSAppTransportSecurity': {'NSAllowsArbitraryLoads': True},  # Loopback-only test fixture.
}
(template / 'Contents/Info.plist').write_bytes(plistlib.dumps(base))
sign(template)
key = work / 'test-signing-key'
public_key = run(template / 'Contents/MacOS/UpdaterTest', '--generate-key', key)
base['SUPublicEDKey'] = public_key
server_root = work / 'server'
server_root.mkdir()


class QuietHandler(SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass


server = ThreadingHTTPServer(('127.0.0.1', 0), partial(QuietHandler, directory=str(server_root)))
threading.Thread(target=server.serve_forever, daemon=True).start()
try:
    for scenario in ['valid', 'tampered-feed', 'tampered-archive']:
        hosted = server_root / scenario
        hosted.mkdir()
        info = dict(base, CFBundleIdentifier=base['CFBundleIdentifier'] + '-' + scenario,
                    SUFeedURL=f'http://127.0.0.1:{server.server_port}/{scenario}/appcast.xml')
        installed = work / 'installed' / scenario / 'Updater Test.app'
        update = work / 'updates' / scenario / 'Updater Test.app'
        for app, version in [(installed, '1'), (update, '2')]:
            app.parent.mkdir(parents=True)
            run('ditto', template, app)
            (app / 'Contents/Info.plist').write_bytes(plistlib.dumps(dict(info, CFBundleVersion=version)))
            sign(app)
        archive = hosted / 'Update.zip'
        run('ditto', '-c', '-k', '--keepParent', update, archive)
        run('.build/sparkle-2.10.1/bin/generate_appcast', '--ed-key-file', key,
            '--maximum-deltas', '0', '--download-url-prefix',
            f'http://127.0.0.1:{server.server_port}/{scenario}/', hosted)
        if scenario == 'tampered-feed':
            feed = hosted / 'appcast.xml'
            data = feed.read_bytes()
            assert b'<title>' in data
            feed.write_bytes(data.replace(b'<title>', b'<title>ALTERED ', 1))
        elif scenario == 'tampered-archive':
            data = bytearray(archive.read_bytes())
            data[-1] ^= 1
            archive.write_bytes(data)
        result = subprocess.run([str(installed / 'Contents/MacOS/UpdaterTest')], capture_output=True, text=True, timeout=55)
        (work / f'{scenario}.log').write_text(result.stdout + '\n' + result.stderr)
        if scenario == 'valid':
            assert result.returncode == 0 and 'READY_TO_INSTALL' in result.stdout, result.stdout + result.stderr
            deadline = time.monotonic() + 15
            while time.monotonic() < deadline:
                if plistlib.loads((installed / 'Contents/Info.plist').read_bytes())['CFBundleVersion'] == '2':
                    break
                time.sleep(0.2)
            assert plistlib.loads((installed / 'Contents/Info.plist').read_bytes())['CFBundleVersion'] == '2', 'Update was not installed'
            run('codesign', '--verify', '--deep', '--strict', installed)
            print('PASS: signed update downloaded and installed on quit', flush=True)
        else:
            expected_error = '1000' if scenario == 'tampered-feed' else '4005'
            assert result.returncode == 2 and f'UPDATE_ERROR SUSparkleErrorDomain {expected_error}:' in result.stdout, result.stdout + result.stderr
            assert 'READY_TO_INSTALL' not in result.stdout
            assert plistlib.loads((installed / 'Contents/Info.plist').read_bytes())['CFBundleVersion'] == '1'
            print(f'PASS: {scenario} rejected; installed app preserved\n{result.stdout.strip()}', flush=True)
finally:
    server.shutdown()
    server.server_close()
    key.unlink(missing_ok=True)
print(f'Updater integration checks passed. Logs: {work}')
