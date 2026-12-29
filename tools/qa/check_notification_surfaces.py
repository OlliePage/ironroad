#!/usr/bin/env python3
"""Exercise native iPhone notification UI on a disposable QA Simulator.

Build for testing with embedded notification extensions and no bundled world
credentials first. Trust the supplied localhost certificate on the chosen device.
The runner creates a fresh Simulator with the reference device's model/runtime,
grants notification permission through normal Settings UI, injects two checked-in
per-skill APNs fixtures locally, and proves their separate SpringBoard banners,
expanded content extension and native actions. No Hevy, Fly,
APNs connection, real device token or credential is used. This is local UI proof.
"""
import argparse
import hashlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import ssl
import subprocess
import threading
import uuid

CASE = 'IronroadUITests/IronroadNotificationSurfaceAcceptanceTests/testSeparateSkillBannersExpandParchmentAndOpenApp'


def require(condition, message):
    if not condition:
        raise SystemExit('Notification acceptance refused: ' + message)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for option in ('certificate', 'key', 'derived-data', 'output-prefix'):
        parser.add_argument('--' + option, required=True, type=Path)
    parser.add_argument('--template-simulator', required=True,
        help='QA Simulator UUID whose model/runtime supplies a fresh temporary device; its data is untouched.')
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[2]
    derived = args.derived_data.resolve(strict=True)
    output = args.output_prefix.resolve()
    output.parent.mkdir(parents=True, exist_ok=True)
    log = output.with_suffix('.log')
    bundle = output.with_suffix('.xcresult')
    receipt = output.with_suffix('.json')
    require(not any(path.exists() or path.is_symlink() for path in (log, bundle, receipt)),
            'Use a fresh output prefix.')
    require(not (root / 'Secrets/worlds.json').exists()
        and not (derived / 'Build/Products/Debug-iphonesimulator/Ironroad.app/BundledWorlds.json').exists(),
        'Build without bundled world credentials.')
    devices = json.loads(subprocess.check_output(['xcrun', 'simctl', 'list', 'devices', '--json']))
    entry = next(((runtime, device) for runtime, group in devices['devices'].items() for device in group
                  if device['udid'] == args.template_simulator), None)
    require(entry is not None and 'qa' in entry[1]['name'].lower(), 'Select a QA Simulator as the model/runtime reference.')
    runtime, reference = entry
    require(reference.get('isAvailable') is True and 'iPhone' in reference['deviceTypeIdentifier'],
            'The reference must be an available iPhone Simulator.')
    # App uninstall preserves Keychain. Creating a new device guarantees this
    # test's unconfigured profile without clearing any existing device's data.
    simulator = subprocess.check_output(['xcrun', 'simctl', 'create',
        'Ironroad notification QA ' + uuid.uuid4().hex[:8], reference['deviceTypeIdentifier'], runtime],
        text=True, timeout=30).strip()
    require(str(uuid.UUID(simulator)).lower() == simulator.lower(), 'Simulator creation returned no valid UUID.')
    try:
        subprocess.run(['xcrun', 'simctl', 'boot', simulator], check=True, timeout=30)
        subprocess.run(['xcrun', 'simctl', 'bootstatus', simulator, '-b'],
                       check=True, timeout=60, stdout=subprocess.DEVNULL)
        subprocess.run(['xcrun', 'simctl', 'keychain', simulator, 'add-root-cert',
                        str(args.certificate.resolve(strict=True))], check=True, timeout=30)
        exercise(args, root, derived, log, bundle, receipt, simulator)
    finally:
        try:
            subprocess.run(['xcrun', 'simctl', 'shutdown', simulator], timeout=30,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        finally:
            subprocess.run(['xcrun', 'simctl', 'delete', simulator], check=True, timeout=30,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def exercise(args, root, derived, log, bundle, receipt, simulator):
    fixtures = [root / 'app/sources/Fixtures/Notifications' / name for name in
                ('chest-level-30.apns', 'triceps-level-2.apns')]
    fixture_bytes = [fixture.read_bytes() for fixture in fixtures]
    payloads = [json.loads(data) for data in fixture_bytes]
    require(payloads[0]['event_id'] == payloads[1]['event_id']
            and payloads[0]['notification_id'] != payloads[1]['notification_id'],
            'Exercise distinct skill notifications for one canonical workout.')
    title = payloads[0]['aps']['alert']['title']
    require(title == payloads[1]['aps']['alert']['title'] == 'Congratulations!'
            and [payload['aps']['alert']['body'] for payload in payloads]
                == ['Your Chest level is now 30.', 'Your Triceps level is now 2.'],
            'The large jump and second skill must each carry only their final-level congratulations.')
    token = 'qa-notification-' + uuid.uuid4().hex
    delivered = []

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *_):
            pass

        def do_POST(self):
            paths = ['/deliver/0', '/deliver/1']
            if self.path not in paths or self.headers.get('Authorization') != token:
                self.send_error(404)
                return
            index = paths.index(self.path)
            try:
                subprocess.run(['xcrun', 'simctl', 'push', simulator, 'uk.co.ollie.ironroad', '-'],
                               input=fixture_bytes[index], check=True, timeout=60,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            except (OSError, subprocess.SubprocessError):
                self.send_error(503)
                return
            delivered.append(payloads[index]['notification_id'])
            self.send_response(200)
            self.send_header('Content-Length', '0')
            self.end_headers()

    server = ThreadingHTTPServer(('127.0.0.1', 0), Handler)
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(args.certificate.resolve(strict=True), args.key.resolve(strict=True))
    server.socket = context.wrap_socket(server.socket, server_side=True)
    worker = threading.Thread(target=server.serve_forever, daemon=True)
    worker.start()
    try:
        environment = os.environ.copy()
        values = dict(URL=f'https://localhost:{server.server_port}', TITLE=title, TOKEN=token)
        values.update({'BODY_' + str(index): payload['aps']['alert']['body']
                       for index, payload in enumerate(payloads)})
        environment.update({'TEST_RUNNER_IRONROAD_NOTIFICATION_ACCEPTANCE_' + key: value
                            for key, value in values.items()})
        command = ['xcodebuild', '-project', 'app/Ironroad.xcodeproj', '-scheme', 'Ironroad',
            '-configuration', 'Debug', '-destination', 'id=' + simulator,
            '-derivedDataPath', str(derived), '-parallel-testing-enabled', 'NO', '-jobs', '2',
            '-resultBundlePath', str(bundle), '-only-testing:' + CASE, 'test-without-building']
        with os.fdopen(os.open(log, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), 'w') as stream:
            result = subprocess.run(command, cwd=root, env=environment, stdout=stream,
                                    stderr=subprocess.STDOUT, timeout=1800)
        require(result.returncode == 0, 'The actual UI case failed; inspect the private result bundle.')
        require(bundle.is_dir(), 'Xcode did not write a result bundle.')
        summary = json.loads(subprocess.check_output(['xcrun', 'xcresulttool', 'get', 'test-results',
                            'summary', '--path', str(bundle)], timeout=30))
        counts = dict(totalTestCount=1, passedTests=1, failedTests=0, skippedTests=0, expectedFailures=0)
        require(summary.get('result') == 'Passed' and all(type(summary.get(key)) is int
                    and summary[key] == value for key, value in counts.items()),
                'Exactly one passing case and zero skipped/failed cases are required.')
        tree = json.loads(subprocess.check_output(['xcrun', 'xcresulttool', 'get', 'test-results',
                            'tests', '--path', str(bundle)], timeout=30))

        def cases(nodes):
            require(isinstance(nodes, list), 'Missing test hierarchy.')
            result = []
            for node in nodes:
                require(isinstance(node, dict), 'Malformed test hierarchy.')
                if node.get('nodeType') == 'Test Case':
                    result.append(node)
                result.extend(cases(node.get('children', [])))
            return result

        executed = cases(tree.get('testNodes'))
        require(len(executed) == 1 and executed[0].get('result') == 'Passed'
                and executed[0].get('nodeIdentifierURL') == 'test://com.apple.xcode/Ironroad/' + CASE,
                'The intended native notification case must actually pass.')
        require(delivered == [payload['notification_id'] for payload in payloads],
                'Exactly one local injection per distinct skill must be observed, in order.')
        evidence = dict(simulatedPush=True, provesAPNsTransport=False, nativeContentExtension=True,
            artworkRequiresScreenshotInspection=True, disposableSimulator=simulator,
            fixtures=[dict(path=str(fixture.relative_to(root)), sha256=hashlib.sha256(data).hexdigest())
                      for fixture, data in zip(fixtures, fixture_bytes)],
            notificationIDs=delivered, canonicalEventID=payloads[0]['event_id'],
            resultBundle=str(bundle), privateLog=str(log), verifiedTestIdentifier=CASE,
            passedTests=1, skippedTests=0, failedTests=0)
        receipt.write_text(json.dumps(evidence, indent=2, sort_keys=True) + '\n')
        print(json.dumps(evidence, sort_keys=True))
    finally:
        server.shutdown()
        server.server_close()
        worker.join(timeout=5)


if __name__ == '__main__':
    main()
