"""Upload safety contracts: no Apple calls, credentials or native builds."""
import base64
import contextlib
from datetime import date
import io
import json
import re
import shutil
import subprocess
import sys
import tempfile
import types
import unittest
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0, str(Path(__file__).parents[1]))
import app_check
import testflight_upload as up
import update_apps


def build(number='3555', state='VALID', version='0.1.0', app='42'):
    return {'id': 'b1', 'type': 'builds', '_internalBuildState': 'IN_BETA_TESTING', 'attributes': {'version': number,
            'processingState': state, 'buildAudienceType': 'INTERNAL_ONLY',
            'usesNonExemptEncryption': False}, 'relationships': {
            'app': {'data': {'id': app}}, 'preReleaseVersion': {'data': {'id': 'v1'}}}}, [
            {'id': 'v1', 'type': 'preReleaseVersions', 'attributes': {'version': version, 'platform': 'IOS'}}]


class APITests(unittest.TestCase):
    def test_jwt_uses_es256_raw_signature_and_short_lifetime(self):
        der = b'\x30\x44\x02\x20' + b'a' * 32 + b'\x02\x20' + b'b' * 32
        token = up.jwt('KEY1234567', 'issuer', Path('/outside/key.p8'), now=100,
                       sign=lambda data, path: der)
        head, body, sig = token.split('.')
        decode = lambda value: json.loads(base64.urlsafe_b64decode(value + '=' * (-len(value) % 4)))
        self.assertEqual(decode(head)['alg'], 'ES256')
        self.assertEqual(decode(body)['exp'], 700)
        self.assertEqual(decode(body)['aud'], 'appstoreconnect-v1')
        self.assertEqual(base64.urlsafe_b64decode(sig + '=='), b'a' * 32 + b'b' * 32)

    def test_real_openssl_es256_jwt_signature_verifies(self):
        import subprocess
        with tempfile.TemporaryDirectory() as temporary:
            root=Path(temporary); key=root/'test.p8'; public=root/'test.pub'
            generated=subprocess.run(['/usr/bin/openssl','genpkey','-algorithm','EC','-pkeyopt','ec_paramgen_curve:P-256'],capture_output=True,check=True)
            key.write_bytes(generated.stdout); key.chmod(0o600)
            public.write_bytes(subprocess.check_output(['/usr/bin/openssl','pkey','-in',str(key),'-pubout']))
            token=up.jwt('KEY1234567','issuer',key,now=100)
            head,body,encoded=token.split('.')
            raw=base64.urlsafe_b64decode(encoded+'==')
            integers=[]
            for number in (raw[:32],raw[32:]):
                number=number.lstrip(b'\x00') or b'\x00'
                if number[0]&0x80: number=b'\x00'+number
                integers.append(b'\x02'+bytes([len(number)])+number)
            content=b''.join(integers); signature=root/'signature.der'
            signature.write_bytes(b'\x30'+bytes([len(content)])+content)
            verified=subprocess.run(['/usr/bin/openssl','dgst','-sha256','-verify',str(public),'-signature',str(signature)],input=(head+'.'+body).encode(),capture_output=True)
            self.assertEqual(verified.returncode,0)

    def test_bad_or_oversized_signature_is_rejected(self):
        for raw in (b'', b'RSA signature', b'\x30\x44\x02\x20' + b'a' * 65):
            with self.subTest(raw=raw), self.assertRaises(up.UploadError): up.raw_signature(raw)

    def test_pagination_follows_all_pages_but_never_external_host(self):
        api = up.Connect(lambda: 'secret')
        with patch.object(api, 'request', side_effect=[{'data': [{'id': '1'}], 'links': {'next': up.API + '/builds?cursor=2'}}, {'data': [{'id': '2'}]}]):
            self.assertEqual([r['id'] for r in api.rows('/builds')], ['1', '2'])
        with self.assertRaises(up.UploadError): api.url('https://other.example/v1/builds')
        with self.assertRaises(up.UploadError): api.url('http://api.appstoreconnect.apple.com/v1/builds')

    def test_snapshot_reads_group_builds_through_supported_paginated_route(self):
        api=up.Connect(lambda:'secret'); row,included=build()
        calls=[]
        def request(path):
            calls.append(path)
            if '/betaGroups/g1/builds?' in path:
                return {'data':[{'id':'other'}],'links':{'next':up.API+'/betaGroups/g1/builds?cursor=2'}} if 'cursor=2' not in path else {'data':[{'id':'b1'}]}
            if path.endswith('/builds/b1/buildBetaDetail'):
                return {'data':{'attributes':{'internalBuildState':'IN_BETA_TESTING'}}}
            raise up.UploadError('Unsupported GET_RELATED betaGroups endpoint')
        with patch.object(api,'builds',return_value=([row],included)), patch.object(api,'request',side_effect=request):
            found,groups=api.snapshot({'appID':'42','version':'0.1.0','buildNumber':'3555','groupIDs':['g1']})
        self.assertEqual(groups,['g1'])
        self.assertEqual(found['_internalBuildState'],'IN_BETA_TESTING')
        self.assertFalse(any('/builds/b1/betaGroups' in path for path in calls))

    def test_next_build_is_numeric_not_lexicographic_and_counts_local_attempts(self):
        rows = [{'attributes': {'version': n}} for n in ('9', '100', '99')]
        self.assertEqual(up.next_number(rows, ['105']), '106')
        with self.assertRaises(up.UploadError): up.next_number([{'attributes': {'version': '1.2'}}], [])
        with self.assertRaises(up.UploadError): up.next_number([], ['9999'])

    def test_exact_build_rejects_other_app_version_and_audience(self):
        row, included = build()
        self.assertEqual(up.exact_build([row], included, '42', '0.1.0', '3555')['id'], 'b1')
        for field, value in [('app', '99'), ('version', '9.9')]:
            row, included = build(**{field: value})
            with self.subTest(field=field), self.assertRaises(up.UploadError):
                up.exact_build([row], included, '42', '0.1.0', '3555')
        row, included = build(); row['attributes']['buildAudienceType'] = 'APP_STORE_ELIGIBLE'
        with self.assertRaises(up.UploadError): up.exact_build([row], included, '42', '0.1.0', '3555')
        self.assertEqual(up.exact_build([row], included, '42', '0.1.0', '3555', for_friends=True)['id'], 'b1')
        row, included = build()
        with self.assertRaisesRegex(up.UploadError, 'friends'):
            up.exact_build([row], included, '42', '0.1.0', '3555', for_friends=True)

    def test_a_public_link_stops_a_build_for_friends(self):
        friends = {'id': 'g2', 'attributes': {'name': 'Friends', 'isInternalGroup': False, 'publicLinkEnabled': False}}
        up.refuse_public_links([friends])
        friends['attributes']['publicLinkEnabled'] = True
        with self.assertRaisesRegex(up.UploadError, 'public link'): up.refuse_public_links([friends])

    def test_it_says_what_friends_have_to_play_on_and_until_when(self):
        def one(number, audience=up.FOR_FRIENDS, expired=False):
            return {'attributes': {'version': number, 'buildAudienceType': audience, 'expired': expired,
                                   'expirationDate': '2027-03-29T09:00:00-07:00'}}
        today = date(2026, 12, 29)
        for rows in ([], [one('3650', 'INTERNAL_ONLY')], [one('3640', expired=True)]):
            self.assertIn('no build can be given', up.friends_build(rows, today))
        rows = [one('999'), one('3650'), one('3651', 'INTERNAL_ONLY')]
        self.assertEqual(up.friends_build(rows, today), 'Friends: build 3650 is the newest they can have. It stops on 29 March 2027.')
        self.assertIn('in 21 days: make them a new one.', up.friends_build(rows, date(2027, 3, 8)))

    def test_only_existing_internal_automatic_private_groups_allowed(self):
        group = {'id': 'g1', 'attributes': {'name': 'Internal Testing', 'isInternalGroup': True, 'hasAccessToAllBuilds': True, 'publicLinkEnabled': False}}
        self.assertEqual(up.automatic_groups([group]), ['g1'])
        for field, value in [('isInternalGroup', False), ('hasAccessToAllBuilds', False), ('publicLinkEnabled', True)]:
            wrong = dict(group, attributes=dict(group['attributes'], **{field: value}))
            with self.subTest(field=field), self.assertRaises(up.UploadError): up.automatic_groups([wrong])


class UploadTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(); self.addCleanup(self.temp.cleanup)
        self.run = Path(self.temp.name)
        self.state = {'schema': 1, 'appID': '42', 'bundleID': 'uk.co.ollie.ironroad',
                      'version': '0.1.0', 'buildNumber': '3555', 'revision': 'a'*40,
                      'groupIDs': ['g1'], 'uploadAttempted': False}

    def test_upload_attempt_is_persisted_before_network_command(self):
        def send():
            saved = json.loads((self.run/'upload-state.json').read_text())
            self.assertTrue(saved['uploadAttempted'])
            raise up.UploadError('network uncertain')
        with self.assertRaises(up.UploadError):
            up.submit_once(self.run, self.state, send)
        self.assertTrue(json.loads((self.run/'upload-state.json').read_text())['uploadAttempted'])

    def test_resume_after_uncertain_upload_never_sends_again(self):
        self.state['uploadAttempted'] = True
        calls = []
        up.submit_once(self.run, self.state, lambda: calls.append('upload'))
        self.assertEqual(calls, [])

    def test_poll_waits_for_exact_build_and_group_membership(self):
        row, included = build(); snapshots = iter([(None, []), (row, []), (row, ['g1'])])
        times = iter(range(20))
        result = up.poll(self.state, lambda: next(snapshots), timeout=10,
                         clock=lambda: next(times), sleep=lambda seconds: None)
        self.assertEqual(result['id'], 'b1')

    def test_failed_processing_and_timeout_are_not_success(self):
        row, _ = build(state='INVALID')
        with self.assertRaisesRegex(up.UploadError, 'INVALID'):
            up.poll(self.state, lambda: (row, []), timeout=5, sleep=lambda seconds: None)
        times = iter([0, 1, 6])
        with self.assertRaisesRegex(up.UploadError, 'timed out'):
            up.poll(self.state, lambda: (None, []), timeout=5, clock=lambda: next(times), sleep=lambda seconds: None)

    def test_apple_server_errors_are_temporary_but_refusals_are_not(self):
        api = up.Connect(lambda: 'token')
        for code, temporary in ((500, True), (503, True), (429, True), (401, False), (403, False), (404, False)):
            error = up.urllib.error.HTTPError('https://api.appstoreconnect.apple.com/v1/builds', code, 'x', {}, None)
            with self.subTest(code=code), patch.object(api.opener, 'open', side_effect=error), \
                    self.assertRaises(up.UploadError) as raised:
                api.request('/builds')
            self.assertEqual(isinstance(raised.exception, up.TemporaryConnectError), temporary)
        with patch.object(api.opener, 'open', side_effect=up.urllib.error.URLError('reset')), \
                self.assertRaises(up.TemporaryConnectError):
            api.request('/builds')

    def test_poll_keeps_checking_through_a_temporary_apple_error(self):
        # 16 Oct 2026: one HTTP 500 while Apple processed build 3605 failed a release whose upload had succeeded.
        row, _ = build(); replies = iter([None, (row, ['g1'])])
        def snapshot():
            reply = next(replies)
            if reply is None: raise up.TemporaryConnectError('App Store Connect API returned HTTP 500')
            return reply
        times = iter(range(20))
        result = up.poll(self.state, snapshot, timeout=10, clock=lambda: next(times), sleep=lambda seconds: None)
        self.assertEqual(result['id'], 'b1')

    def test_poll_stops_on_a_refusal_and_times_out_on_endless_server_errors(self):
        def refused(): raise up.UploadError('App Store Connect API returned HTTP 401')
        with self.assertRaisesRegex(up.UploadError, '401'):
            up.poll(self.state, refused, timeout=5, sleep=lambda seconds: None)
        def failing(): raise up.TemporaryConnectError('App Store Connect API returned HTTP 500')
        times = iter([0, 1, 6])
        with self.assertRaisesRegex(up.UploadError, 'timed out'):
            up.poll(self.state, failing, timeout=5, clock=lambda: next(times), sleep=lambda seconds: None)

    def test_valid_but_missing_encryption_answer_is_not_ready(self):
        row, _ = build(); row['attributes']['usesNonExemptEncryption'] = None
        with self.assertRaisesRegex(up.UploadError, 'encryption'):
            up.poll(self.state, lambda: (row, ['g1']), timeout=5, sleep=lambda seconds: None)

    def test_archive_digest_detects_mutation_and_external_links(self):
        archive = self.run/'app.xcarchive'; archive.mkdir()
        binary = archive/'binary'; binary.write_bytes(b'tested')
        original = up.tree_digest(archive)
        binary.write_bytes(b'different')
        self.assertNotEqual(up.tree_digest(archive), original)
        (archive/'outside').symlink_to(self.run/'other')
        with self.assertRaises(up.UploadError): up.tree_digest(archive)

    def test_valid_without_internal_availability_times_out(self):
        row, _ = build(); row['_internalBuildState'] = 'READY_FOR_BETA_TESTING'
        times = iter([0, 1, 6])
        with self.assertRaisesRegex(up.UploadError, 'timed out'):
            up.poll(self.state, lambda: (row, ['g1']), timeout=5, clock=lambda: next(times), sleep=lambda seconds: None)

    def gate(self, execute, **kwargs):
        cache = self.run/'shared-cache'
        up.release_tests(self.run/'source', self.run, execute, package_cache=cache, **kwargs)
        return cache

    def test_release_gate_runs_project_swift_tests_with_external_paths(self):
        calls = []
        cache = self.gate(lambda args, **kwargs: calls.append(args))
        swift = next(args for args in calls if str(args[0]).endswith('tools/scripts/test.sh'))
        self.assertIn('--scratch-path', swift)
        self.assertIn('--config-path', swift)
        self.assertIn('--security-path', swift)
        self.assertTrue(any('unittest' in args for args in calls))
        self.assertEqual(swift[swift.index('--cache-path') + 1], cache)

    def test_release_gate_leaves_out_the_scans_for_looks_and_never_starts_xctest(self):
        calls = []
        self.gate(lambda args, **kwargs: calls.append(args))
        swift = next(args for args in calls if str(args[0]).endswith('tools/scripts/test.sh'))
        self.assertEqual(swift[1], '--release')
        self.assertIn('--disable-xctest', swift)

    def test_no_package_test_uses_xctest(self):
        # A release would never run it, and nothing would say so. Write it with Swift Testing.
        uses = re.compile(r'(?m)^\s*(?:@\w+(?:\([^)]*\))?\s+)*(?:\w+\s+)?import\s+(?:\w+\s+)?XCTest\b')
        for line in ('import XCTest', '@preconcurrency import XCTest', '  import class XCTest.XCTestCase', '@_spi(A) public import XCTest'):
            self.assertRegex(line, uses)
        self.assertNotRegex('// import XCTest\nimport XCTestDynamicOverlay', uses)
        tests = app_check.ROOT / 'game/tests'
        found = [path.relative_to(tests) for path in sorted(tests.rglob('*.swift')) if uses.search(path.read_text())]
        self.assertEqual([str(path) for path in found if path.parts[0] not in ('iOSUITests', 'watchOSUITests')], [])

    def test_release_gate_uses_the_shared_download_cache_and_pinned_versions(self):
        # A private empty cache per run made SwiftPM clone every package from GitHub again.
        calls = []
        self.gate(lambda args, **kwargs: calls.append(args))
        swift = next(args for args in calls if str(args[0]).endswith('tools/scripts/test.sh'))
        self.assertNotIn('--disable-dependency-cache', swift)
        self.assertIn('--force-resolved-versions', swift)

    def test_release_gate_never_touches_time_machine(self):
        # Owner rule, 12 Oct 2026: builds never call tmutil; the SSD is not backed up.
        calls = []
        self.gate(lambda args, **kwargs: calls.append(args))
        self.assertFalse(any('tmutil' in str(args[0]) for args in calls))

    def test_release_gate_tests_never_read_the_operators_terminal(self):
        # On 2 October 2026 a Terminal tab's open input hung the rehearsal tests.
        calls = []
        self.gate(lambda args, **kwargs: calls.append((args, kwargs)))
        tests = [kwargs for args, kwargs in calls if 'unittest' in args or str(args[0]).endswith('tools/scripts/test.sh')]
        self.assertEqual(len(tests), 2)
        for kwargs in tests:
            self.assertIs(kwargs.get('stdin'), subprocess.DEVNULL)

    def is_app_check(self, args):
        return any(str(part).endswith('tools/scripts/app_check.py') for part in args)

    def test_the_app_is_tested_from_the_release_source_in_the_run_folder(self):
        calls = []
        cache = self.gate(lambda args, **kwargs: calls.append((args, kwargs)))
        args, kwargs = next(call for call in calls if self.is_app_check(call[0]))
        self.assertIn(self.run/'source/tools/scripts/app_check.py', args)
        self.assertEqual(args[args.index('--output') + 1], self.run/'app-check')
        self.assertEqual(args[args.index('--package-cache') + 1], cache)
        self.assertNotIn('--full', args)
        self.assertIs(kwargs.get('stdin'), subprocess.DEVNULL)
        self.assertIn('app-check', up.REBUILDABLE)

    def test_only_the_app_check_is_told_its_settings_and_it_has_an_hour(self):
        # Its iPhone tests alone took 35 minutes on a hot Mac, and the old limit was 30.
        calls = []
        self.gate(lambda args, **kwargs: calls.append((args, kwargs)))
        for args, kwargs in calls:
            expected = app_check.SETTINGS if self.is_app_check(args) else ()
            self.assertEqual(kwargs.get('keep', ()), expected, args[0])
        self.assertEqual([kwargs['timeout'] for args, kwargs in calls if self.is_app_check(args)], [3600])

    def test_the_app_check_can_be_left_out(self):
        calls = []
        self.gate(lambda args, **kwargs: calls.append(args), app_check=False)
        self.assertFalse(any(map(self.is_app_check, calls)))

    def test_the_three_test_lanes_run_at_the_same_time(self):
        import threading
        barrier = threading.Barrier(3, timeout=5)
        def execute(args, **kwargs):
            if 'unittest' in args or str(args[0]).endswith('tools/scripts/test.sh') or self.is_app_check(args):
                barrier.wait()
        self.gate(execute, cancel=threading.Event())

    def test_one_try_names_the_faults_of_every_kind_of_test(self):
        # On 29 December 2026 a fault in the package tests stopped the app's, and the next try found theirs.
        import threading
        cancel = threading.Event(); failed = threading.Event(); after = []
        def execute(args, **kwargs):
            if 'unittest' in args:
                failed.set()
                raise up.UploadError('tooling test failed')
            failed.wait(5)
            after.append(cancel.is_set())
            if self.is_app_check(args):
                raise up.UploadError('the Watch failed')
        with contextlib.redirect_stdout(io.StringIO()) as said, \
                self.assertRaisesRegex(up.UploadError, 'script tests failed: tooling test failed.*app check failed: the Watch failed|'
                                                       'app check failed: the Watch failed.*script tests failed: tooling test failed'):
            self.gate(execute, cancel=cancel)
        self.assertEqual(after, [False, False])
        self.assertIn('The others run on to their end', said.getvalue())

    def test_a_failed_archive_still_stops_the_tests_and_is_the_fault_that_is_named(self):
        import threading
        def execute(args, **kwargs):
            raise update_apps.Cancelled('stopped')
        with self.assertRaises(update_apps.Cancelled):
            self.gate(execute, cancel=threading.Event())

    def test_auth_credentials_reject_key_inside_repo_and_permissive_mode(self):
        path=self.run/'AuthKey.p8'; path.write_text('not a real key'); path.chmod(0o644)
        env={'ASC_KEY_ID':'KEY1234567','ASC_ISSUER_ID':'12345678-1234-1234-1234-123456789012','ASC_KEY_PATH':str(path)}
        with self.assertRaises(up.UploadError): up.credentials(env, repo=self.run/'source')
        path.chmod(0o600)
        with self.assertRaises(up.UploadError): up.credentials(env, repo=self.run)


ORIGINAL_DIGEST = up.tree_digest


class PipelineTests(unittest.TestCase):
    def setUp(self):
        from types import SimpleNamespace
        self.temp = tempfile.TemporaryDirectory(); self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name); self.run = self.root/'run'; self.run.mkdir()
        self.calls = []
        self.group = {'id':'g1','attributes':{'name':'Internal Testing','isInternalGroup':True,'hasAccessToAllBuilds':True,'publicLinkEnabled':False}}
        self.api = SimpleNamespace(app=lambda *a:'42', rows=lambda path:[self.group], builds=lambda *a:([], []), snapshot=lambda state:(build(number=state['buildNumber'])[0], ['g1']))
        self.auth = up.Auth('KEY1234567','issuer',self.root/'key.p8')
        self.tf = SimpleNamespace(MAIN_ID='uk.co.ollie.ironroad', RUNS=self.root, PACKAGE_CACHE=self.root/'cache',
                                  prepare=self.prepare, audit=self.audit,
                                  export_options=lambda for_friends=False:{'destination':'export','testFlightInternalTestingOnly':not for_friends,'manageAppVersionAndBuildNumber':False})
        self.addCleanup(patch.stopall)
        patch.object(up, 'clean_source').start()
        patch.object(up, 'release_tests', side_effect=lambda *args, **kwargs:self.calls.append('tests')).start()
        self.digests = []
        patch.object(up, 'tree_digest', side_effect=lambda *args, **kwargs: self.digests.append(args) or ORIGINAL_DIGEST(*args, **kwargs)).start()

    def prepare(self, run, number, *, execute, gate, resume, choose_version, for_friends=False):
        import threading
        self.prepared_for_friends, self.choose_version = for_friends, choose_version
        (run/'source').mkdir(exist_ok=True)
        gate(run/'source', 'a'*40, threading.Event())
        self.calls.append('archive')
        archive = run/'Ironroad.xcarchive/Products/Applications/Ironroad.app'; archive.mkdir(parents=True,exist_ok=True)
        (archive/'binary').write_bytes(b'archived')
        self.audit(archive, 'a'*40, number)
        checkpoint = ORIGINAL_DIGEST(run/'Ironroad.xcarchive')
        (run/'export').mkdir(exist_ok=True); (run/'export/app.ipa').write_bytes(b'signed-ipa')
        self.audit(run/'export-audit', 'a'*40, number, distribution=True)
        result={'phase':'prepared','revision':'a'*40,'audit':{'version':'0.1.0'},'archiveSHA256':checkpoint}
        (run/'receipt.json').write_text(json.dumps(result))
        return result

    def audit(self, *args, **kwargs):
        self.calls.append('audit')
        return {'version':'0.1.0'}

    def execute(self, args, **kwargs):
        if args[0] == 'git':
            self.calls.append('release-log')
            return ''
        self.calls.append('upload')
        self.assertIn('-authenticationKeyPath', args)
        self.assertIn('-allowProvisioningUpdates', args)
        import plistlib
        options=plistlib.loads((self.run/'UploadOptions.plist').read_bytes())
        self.assertEqual(options['destination'],'upload')
        self.assertIs(options['testFlightInternalTestingOnly'],True)
        self.assertIs(options['manageAppVersionAndBuildNumber'],False)

    def test_tests_archive_audit_upload_and_exact_availability_order(self):
        result = up.upload_run(self.run,self.tf,self.api,self.auth,execute=self.execute)
        self.assertEqual(result['phase'],'available')
        self.assertLess(self.calls.index('release-log'),self.calls.index('tests'))
        self.assertLess(self.calls.index('tests'),self.calls.index('archive'))
        self.assertLess(self.calls.index('audit'),self.calls.index('upload'))
        self.assertEqual(result['buildNumber'],'1')
        self.calls.clear()
        up.upload_run(self.run,self.tf,self.api,self.auth,resume=True,execute=self.execute)
        self.assertEqual(self.calls,[])

    def test_the_version_follows_whats_new_and_what_apple_already_has(self):
        up.upload_run(self.run,self.tf,self.api,self.auth,execute=self.execute)
        with patch.object(up, 'release_number', return_value=60):
            self.assertEqual(self.choose_version(self.run/'source'), '60')
            self.api.builds = lambda *a: ([], build(version='60')[1])
            self.assertEqual(self.choose_version(self.run/'source'), '60.1')
            # Sent from here a moment ago, and not in Apple's list yet.
            (self.root/'other').mkdir()
            (self.root/'other/upload-state.json').write_text(json.dumps({'uploadAttempted': True, 'version': '60.1'}))
            self.assertEqual(self.choose_version(self.run/'source'), '60.2')

    def test_a_build_for_friends_stays_one_and_is_given_to_nobody(self):
        audiences = []
        def execute(args, **kwargs):
            if args[0] == 'xcodebuild':
                import plistlib
                audiences.append(plistlib.loads((self.run/'UploadOptions.plist').read_bytes())['testFlightInternalTestingOnly'])
            return ''
        asked = []
        self.api.rows = lambda path: asked.append(path) or [self.group]
        result = up.upload_run(self.run,self.tf,self.api,self.auth,execute=execute,for_friends=True)
        self.assertEqual((result['phase'], result['forFriends'], self.prepared_for_friends, audiences), ('available', True, True, [False]))
        # It only reads Apple's list of testing groups, and sends the build once.
        self.assertEqual(asked, ['/apps/42/betaGroups?limit=200'])
        # Resumed without the word, it is still a build for friends.
        self.group['attributes']['publicLinkEnabled'] = False
        self.assertIs(up.upload_run(self.run,self.tf,self.api,self.auth,resume=True,execute=execute)['forFriends'], True)
        self.assertEqual(len(audiences), 1)

    def test_an_ordinary_run_never_turns_into_one_for_friends(self):
        up.upload_run(self.run,self.tf,self.api,self.auth,execute=self.execute)
        self.assertNotIn('forFriends', json.loads((self.run/'upload-state.json').read_text()))
        with self.assertRaisesRegex(up.UploadError, 'not for friends'):
            up.upload_run(self.run,self.tf,self.api,self.auth,resume=True,execute=self.execute,for_friends=True)

    def test_a_public_link_stops_it_before_anything_is_built(self):
        link = {'id': 'g2', 'attributes': {'name': 'Friends', 'isInternalGroup': False, 'publicLinkEnabled': True}}
        self.api.rows = lambda path: [self.group, link]
        with self.assertRaisesRegex(up.UploadError, 'public link'):
            up.upload_run(self.run,self.tf,self.api,self.auth,execute=self.execute,for_friends=True)
        self.assertEqual(self.calls, [])

    def test_a_fresh_release_verifies_the_archive_once(self):
        # Prepare audits the archive and the exported app once each and hashes the archive once;
        # the upload step trusts that record instead of repeating codesign and SHA-256 passes.
        up.upload_run(self.run,self.tf,self.api,self.auth,execute=self.execute)
        self.assertEqual(self.calls.count('audit'), 2)
        self.assertEqual(self.digests, [])

    def test_a_prepared_run_picked_up_later_rechecks_its_archive(self):
        with patch.object(up, 'submit_once', side_effect=KeyboardInterrupt):
            with self.assertRaises(KeyboardInterrupt):
                up.upload_run(self.run,self.tf,self.api,self.auth,execute=self.execute)
        (self.run/'Ironroad.xcarchive/Products/Applications/Ironroad.app/binary').write_bytes(b'changed while waiting')
        with self.assertRaisesRegex(up.UploadError,'changed'):
            up.upload_run(self.run,self.tf,self.api,self.auth,resume=True,execute=self.execute)
        self.assertNotIn('upload', self.calls)

    def test_failed_project_test_prevents_archive_and_upload(self):
        with patch.object(up,'release_tests',side_effect=up.UploadError('test failed')):
            with self.assertRaisesRegex(up.UploadError,'test failed'):
                up.upload_run(self.run,self.tf,self.api,self.auth,execute=self.execute)
        self.assertNotIn('archive',self.calls)
        self.assertNotIn('upload',self.calls)

    def test_uncertain_upload_resume_polls_without_native_commands(self):
        def uncertain(*args,**kwargs): raise up.UploadError('connection lost')
        first = up.upload_run(self.run,self.tf,self.api,self.auth,execute=uncertain)
        self.assertEqual(first['phase'], 'available')
        self.assertEqual(first['uploadCommandError'], 'UploadError')
        self.calls.clear()
        result=up.upload_run(self.run,self.tf,self.api,self.auth,resume=True,execute=self.execute)
        self.assertEqual(result['phase'],'available'); self.assertEqual(self.calls,[])

    def test_archive_mutation_on_resume_blocks_success(self):
        up.upload_run(self.run,self.tf,self.api,self.auth,execute=self.execute)
        (self.run/'Ironroad.xcarchive/Products/Applications/Ironroad.app/binary').write_bytes(b'changed')
        with self.assertRaisesRegex(up.UploadError,'archive digest'):
            up.upload_run(self.run,self.tf,self.api,self.auth,resume=True,execute=self.execute)

    def test_a_shipped_run_can_be_resumed_after_its_source_was_tidied_away(self):
        # A resume is how a failed "ready" notice is sent again, and the tidy-up has run by then.
        up.upload_run(self.run,self.tf,self.api,self.auth,execute=self.execute)
        shutil.rmtree(self.run/'source'); shutil.rmtree(self.run/'export')
        self.calls.clear()
        result = up.upload_run(self.run,self.tf,self.api,self.auth,resume=True,execute=self.execute)
        self.assertEqual((result['phase'], self.calls), ('available', []))
        self.assertEqual(json.loads((self.run/'upload-state.json').read_text())['phase'], 'available')

    def test_a_check_that_fails_on_resume_never_marks_a_shipped_build_unshipped(self):
        # The next release would then delete its archive, and with it the symbols for crash reports.
        up.upload_run(self.run,self.tf,self.api,self.auth,execute=self.execute)
        (self.run/'Ironroad.xcarchive/Products/Applications/Ironroad.app/binary').write_bytes(b'changed')
        with self.assertRaisesRegex(up.UploadError,'archive digest'):
            up.upload_run(self.run,self.tf,self.api,self.auth,resume=True,execute=self.execute)
        state = json.loads((self.run/'upload-state.json').read_text())
        self.assertEqual(state['phase'], 'available')
        self.assertIn('archive digest', state['error'])

    def test_distribution_history_after_upload_preserves_proof_without_resubmit(self):
        import plistlib
        original_prepare = self.tf.prepare
        def prepare(*args, **kwargs):
            result = original_prepare(*args, **kwargs)
            (self.run/'Ironroad.xcarchive/Info.plist').write_bytes(plistlib.dumps({'Name':'Ironroad'}))
            result['archiveSHA256'] = ORIGINAL_DIGEST(self.run/'Ironroad.xcarchive')
            (self.run/'receipt.json').write_text(json.dumps(result))
            return result
        self.tf.prepare = prepare
        def upload(*args, **kwargs):
            if args[0][0] == 'git':
                return self.execute(*args, **kwargs)
            self.execute(*args, **kwargs)
            info = self.run/'Ironroad.xcarchive/Info.plist'
            info.write_bytes(plistlib.dumps({'Name':'Ironroad','Distributions':[{'upload':'completed'}]}))
        result = up.upload_run(self.run,self.tf,self.api,self.auth,execute=upload)
        self.assertEqual(result['phase'],'available')
        self.assertNotEqual(up.tree_digest(self.run/'Ironroad.xcarchive'),result['archiveSHA256'])
        self.calls.clear()
        up.upload_run(self.run,self.tf,self.api,self.auth,resume=True,execute=upload)
        self.assertEqual(self.calls,[])
        archive = self.run/'Ironroad.xcarchive'
        with self.assertRaisesRegex(up.UploadError,'archive digest'):
            up.verify_uploaded_archive(archive,dict(result,uploadAttempted=False))
        info = archive/'Info.plist'
        info.write_bytes(plistlib.dumps({'Name':'Changed','Distributions':[]}))
        with self.assertRaisesRegex(up.UploadError,'archive digest'):
            up.verify_uploaded_archive(archive,result)
        info.write_bytes(plistlib.dumps({'Name':'Ironroad','Distributions':[]}))
        (archive/'Products/Applications/Ironroad.app/binary').write_bytes(b'changed')
        with self.assertRaisesRegex(up.UploadError,'archive digest'):
            up.verify_uploaded_archive(archive,result)

    def test_build_number_race_prevents_upload(self):
        self.api.builds=lambda app,*number: ([build(number='1')[0]],[]) if number else ([],[])
        with self.assertRaisesRegex(up.UploadError,'duplicate'):
            up.upload_run(self.run,self.tf,self.api,self.auth,execute=self.execute)
        self.assertNotIn('upload',self.calls)


    def test_nothing_reaches_apple_before_the_server_is_live(self):
        self.tf.ROOT = self.root
        with patch.object(up, 'wait_for_server', side_effect=up.UploadError('not live')) as wait:
            with self.assertRaisesRegex(up.UploadError, 'not live'):
                up.upload_run(self.run,self.tf,self.api,self.auth,execute=self.execute,after_server=True)
        wait.assert_called_once_with(self.root, 'a'*40)
        self.assertNotIn('upload', self.calls)
        # What was built and tested is kept: the resumed run only checks it again, then uploads.
        self.calls.clear()
        with patch.object(up, 'wait_for_server', return_value='b'*40):
            result = up.upload_run(self.run,self.tf,self.api,self.auth,execute=self.execute,resume=True,after_server=True)
        self.assertNotIn('tests', self.calls); self.assertNotIn('archive', self.calls)
        self.assertEqual((result['phase'], result['serverSource']), ('available', 'b'*40))

    def test_a_resumed_release_still_waits_for_its_server(self):
        # The message says "resume this run", and whoever does may leave the option out.
        self.tf.ROOT = self.root
        with patch.object(up, 'wait_for_server', side_effect=up.UploadError('not live')) as wait:
            for resume in (dict(after_server=True), dict(resume=True), dict(resume=True)):
                with self.assertRaisesRegex(up.UploadError, 'not live'):
                    up.upload_run(self.run,self.tf,self.api,self.auth,execute=self.execute,**resume)
        self.assertEqual(wait.call_count, 3)
        self.assertNotIn('upload', self.calls)

    def test_a_release_of_the_apps_alone_does_not_wait(self):
        with patch.object(up, 'wait_for_server') as wait:
            up.upload_run(self.run,self.tf,self.api,self.auth,execute=self.execute)
        wait.assert_not_called()

    def test_leaving_the_app_check_out_is_written_down(self):
        result = up.upload_run(self.run,self.tf,self.api,self.auth,execute=self.execute,skip_app_check='simulators broken')
        self.assertEqual(result['appCheckSkipped'], 'simulators broken')

    def test_a_follow_up_is_on_the_receipt_whether_it_passed_or_not(self):
        record = {'run': '/runs/one', 'commit': 'b'*40, 'inARow': 1, 'leftOut': {'Watch': ['IronroadWatchTests/One']}}
        (self.run/'app-check').mkdir()
        up.app_check_follows.keep_record(self.run/'app-check', record)
        with patch.object(up, 'release_tests', side_effect=RuntimeError('a test failed')), self.assertRaises(RuntimeError):
            up.upload_run(self.run,self.tf,self.api,self.auth,execute=self.execute)
        self.assertEqual(json.loads((self.run/'upload-state.json').read_text())['appCheckFollows'], record)
        result = up.upload_run(self.run,self.tf,self.api,self.auth,execute=self.execute,resume=True)
        self.assertEqual(result['appCheckFollows'], record)

    def test_a_whole_check_says_nothing_of_following(self):
        self.assertNotIn('appCheckFollows', up.upload_run(self.run,self.tf,self.api,self.auth,execute=self.execute))

    def test_an_app_check_that_did_run_after_all_is_not_called_skipped(self):
        # A resume runs it unless it is told again to leave it out.
        with patch.object(up, 'release_tests', side_effect=[RuntimeError('another lane failed'), None]):
            with self.assertRaisesRegex(RuntimeError, 'another lane'):
                up.upload_run(self.run,self.tf,self.api,self.auth,execute=self.execute,skip_app_check='simulators broken')
            result = up.upload_run(self.run,self.tf,self.api,self.auth,execute=self.execute,resume=True)
        self.assertNotIn('appCheckSkipped', result)


class LiveServerTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(); self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.git('init', '-q')
        self.server = self.commit('game/sources/server.swift', 'one')
        self.app = self.commit('app/sources/iOS/screen.swift', 'an app change')

    def git(self, *args):
        return subprocess.run(['git', '-c', 'user.name=t', '-c', 'user.email=t@example.com', '-c', 'commit.gpgsign=false', *args],
                              cwd=self.root, check=True, capture_output=True, text=True).stdout.strip()

    def commit(self, name, text):
        path = self.root/name; path.parent.mkdir(parents=True, exist_ok=True); path.write_text(text)
        self.git('add', '-A'); self.git('commit', '-qm', name)
        return self.git('rev-parse', 'HEAD')

    def receipt(self, label, source, verified, checks=([],)):
        folder = self.root/'.git/ironroad-rehearsals'/label; folder.mkdir(parents=True, exist_ok=True)
        (folder/'state.json').write_text(json.dumps({
            'release_image_source': source, 'post_deploy_verified_at': verified,
            'predeploy_checks': [{'problems': problems} for problems in checks]}))

    def test_an_app_or_roadmap_commit_on_top_of_the_live_server_is_fine(self):
        self.receipt('one', self.server, '2026-12-23T10:00:00+00:00')
        self.assertEqual(up.live_server(self.root, self.app), self.server)

    def test_a_server_change_that_is_not_live_is_not_fine(self):
        self.receipt('one', self.server, '2026-12-23T10:00:00+00:00')
        newer = self.commit('game/sources/server.swift', 'two')
        self.assertIsNone(up.live_server(self.root, newer))
        self.receipt('two', newer, None)
        self.assertIsNone(up.live_server(self.root, newer))
        self.receipt('two', newer, '2026-12-23T11:00:00+00:00')
        self.assertEqual(up.live_server(self.root, newer), newer)

    def test_a_matching_server_that_has_since_been_replaced_does_not_count(self):
        newer = self.commit('game/content/items.txt', 'new')
        self.receipt('one', self.server, '2026-12-23T10:00:00+00:00')
        self.receipt('two', newer, '2026-12-23T11:00:00+00:00')
        self.assertIsNone(up.live_server(self.root, self.app))

    def test_a_server_whose_latest_check_failed_does_not_count(self):
        # Someone went back to the server before it while the app was still building.
        self.receipt('zero', self.server, '2026-12-22T10:00:00+00:00')
        self.receipt('one', self.server, '2026-12-23T10:00:00+00:00', [[], ['the serving Machine runs another image']])
        self.assertIsNone(up.live_server(self.root, self.app))
        self.receipt('one', self.server, '2026-12-23T10:20:00+00:00', [['another image'], []])
        self.assertEqual(up.live_server(self.root, self.app), self.server)

    def test_it_waits_for_the_check_after_the_deploy_and_gives_up_in_the_end(self):
        def go_live(seconds):
            self.receipt('one', self.server, '2026-12-23T10:00:00+00:00')
        self.assertEqual(up.wait_for_server(self.root, self.app, clock=lambda: 0, sleep=go_live), self.server)
        times = iter([0, 5, 11])
        newer = self.commit('game/deploy/Dockerfile', 'FROM x')
        with self.assertRaisesRegex(up.UploadError, 'resume this run'):
            up.wait_for_server(self.root, newer, timeout=10, clock=lambda: next(times), sleep=lambda seconds: None)

    def test_an_app_from_before_the_live_server_is_told_to_start_again(self):
        # The rehearsal found a fault, and the server went live from the commit that mended it.
        mended = self.commit('game/sources/server.swift', 'two')
        self.receipt('one', mended, '2026-12-23T10:00:00+00:00')
        with self.assertRaisesRegex(up.UploadError, 'make -C tools update-after-server'):
            up.wait_for_server(self.root, self.app, clock=lambda: 0, sleep=lambda seconds: self.fail('it waited'))

    def test_everything_the_image_is_built_from_counts_as_the_server(self):
        docker = (Path(__file__).parents[3]/'game/deploy/Dockerfile').read_text()
        copied = [name for line in docker.splitlines() if line.startswith('COPY ') and '--from' not in line
                  for name in line.split()[1:-1]]
        tests_only = {'game/tests', 'tools/qa/calibration', 'tools/qa/fixtures', 'tools/qa/practice', 'tools/qa/push'}
        self.assertEqual(set(copied) - tests_only - set(up.SERVER_INPUTS), set())


class ReleaseLockTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(); self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)

    def test_another_release_is_refused_while_one_is_running(self):
        with up.release_lock(self.root):
            with self.assertRaisesRegex(up.UploadError, 'Another Ironroad TestFlight release'):
                with up.release_lock(self.root):
                    self.fail('a second release must not start')
        with up.release_lock(self.root):
            pass

    def test_sibling_builds_and_tests_do_not_stop_a_release(self):
        # Owner standard, 12 Oct 2026: other sessions' Ironroad builds and tests run alongside a
        # release. The earlier process-scan guard aborted 37 release starts in one day.
        from types import SimpleNamespace
        import contextlib, io, os
        listing = '\n'.join([
            '201 /Applications/Xcode.app/Contents/Developer/usr/bin/xcodebuild test -project app/Ironroad.xcodeproj -scheme Ironroad',
            '202 /usr/bin/swift-build --scratch-path /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/other-node/.build',
            '203 /usr/bin/swift-test --package-path /Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/other-node'])
        scans = []
        real_run = subprocess.run
        def run(args, *a, **kw):
            if args[0] == 'ps':
                scans.append(args)
                return SimpleNamespace(stdout=listing, returncode=0)
            return real_run(args, *a, **kw)
        fake = SimpleNamespace(ROOT=self.root, RUNS=self.root/'runs', VOLUME=self.root, MINIMUM_FREE=1,
                               RunOutput=update_apps.RunOutput, check_storage=lambda **kw: None,
                               shutil=shutil)
        state = dict(version='0.1.0', buildNumber='1', appleBuildID='a1', phase='available')
        report = {}
        previous_umask = os.umask(0o077); os.umask(previous_umask)
        try:
            with patch.object(up, 'credentials', return_value=SimpleNamespace(token=lambda: 'unused')), \
                 patch.object(up, 'upload_run', return_value=state), \
                 patch.object(up, 'state_directory', return_value=self.root), \
                 patch.object(up, 'announce_available', return_value=[]), \
                 patch.object(up.subprocess, 'run', side_effect=run), \
                 patch.dict(os.environ), contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
                self.assertEqual(up._main(fake, report=report), 0)
                said = (report['run'] / 'upload.log').read_text()
        finally:
            os.umask(previous_umask)
        self.assertEqual(scans, [])
        self.assertIn('WARNING: nobody can tell when the last full run', said.splitlines()[0])
        self.assertIn('did not wait for', said.splitlines()[-1])


class FullRunWordsTests(unittest.TestCase):
    """What a release says of the tests that it does not wait for. It stops for none of it."""

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(); self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.git('init', '-q')
        self.commits = [self.commit(name) for name in 'abc']

    def git(self, *arguments):
        return subprocess.run(['git', '-C', str(self.root), '-c', 'user.name=T', '-c', 'user.email=t@example.invalid', *arguments],
                              check=True, capture_output=True, text=True).stdout.strip()

    def commit(self, name):
        (self.root / name).write_text(name)
        self.git('add', name); self.git('commit', '-q', '-m', name)
        return self.git('rev-parse', 'HEAD')

    def leave_word(self, commit, failed=(), changed=False):
        up.full_check.remember(self.root, dict(commit=commit, changed=changed), list(failed))

    def test_a_mac_without_a_full_run_is_told_so(self):
        said = up.full_check.reminder(self.root, self.commits)
        self.assertIn('WARNING: no full run', said)
        self.assertIn('make -C tools app-check-full', said)

    def test_the_releases_that_the_last_full_run_did_not_have_are_counted(self):
        for commit, since in zip(self.commits, (2, 1, 0)):
            self.leave_word(commit)
            said = up.full_check.reminder(self.root, self.commits)
            self.assertIn(f'on commit {commit[:9]}, and passed. Releases since then: {since}.', said)
            self.assertEqual(said.startswith('WARNING'), since > 0)

    def test_an_older_release_from_a_lost_branch_is_not_counted_again(self):
        self.leave_word(self.commits[2])
        self.assertIn('since then: 0.', up.full_check.reminder(self.root, ['f' * 40, self.commits[1], self.commits[2]]))

    def test_what_failed_and_what_was_not_committed_is_said(self):
        self.leave_word(self.commits[2], failed=['iPad', 'scans of the code'], changed=True)
        said = up.full_check.reminder(self.root, self.commits)
        self.assertIn('and changes that were not committed, and FAILED: iPad, scans of the code.', said)
        self.assertTrue(said.startswith('WARNING'))

    def test_word_that_cannot_be_read_stops_nothing(self):
        (up.state_directory(self.root) / up.full_check.RECORD).write_text('not json')
        self.assertIn('WARNING: nobody can tell', up.full_check.reminder(self.root, self.commits))
        self.leave_word('e' * 40)
        self.assertIn('WARNING: nobody can tell', up.full_check.reminder(self.root, self.commits))
        self.assertIn('WARNING: nobody can tell', up.full_check.reminder(self.root / 'nowhere', self.commits))

    def test_the_end_of_a_release_counts_what_it_left_out(self):
        (self.root / 'app/tests').mkdir(parents=True); (self.root / 'game/tests').mkdir(parents=True)
        (self.root / 'app/tests/A.swift').write_text('try ReleaseCheck.leavesOut("a")\n@Test("t", .notBeforeARelease("b"))\n'
                                                     'static func leavesOut(_ why: String)\n')
        (self.root / 'game/tests/B.swift').write_text('       .notBeforeARelease("c"))\n')
        self.git('add', '-A'); self.git('commit', '-q', '-m', 'tests')
        said = up.full_check.left_out(self.root, self.git('rev-parse', 'HEAD'))
        self.assertIn('2 tests of the apps, 1 scans of the code', said)
        self.assertTrue(said.endswith('make -C tools app-check-full'))
        for revision in (None, 'e' * 40):
            self.assertIn('the tests that only the full run has', up.full_check.left_out(self.root, revision))

    def test_the_tests_of_this_app_are_found_by_that_count(self):
        words = re.compile(up.full_check.REASONED)
        for folder in ('app/tests', 'game/tests'):
            self.assertTrue(any(words.search(path.read_text()) for path in (app_check.ROOT / folder).rglob('*.swift')))

    def test_only_releases_that_reached_testflight_count(self):
        from types import SimpleNamespace
        runs = self.root / 'runs'
        for name, text in (('1', '{"phase": "available", "revision": "one"}'), ('2', '{"phase": "needs-attention", "revision": "two"}'),
                           ('3', 'half'), ('4', '{"phase": "available", "revision": "four"}')):
            (runs / name).mkdir(parents=True)
            (runs / name / 'upload-state.json').write_text(text)
        self.assertEqual(up.shipped_commits(SimpleNamespace(RUNS=runs)), ['one', 'four'])


class ReadyNoticeTests(unittest.TestCase):
    STATE = {'version': '0.1.0', 'buildNumber': '3558', 'revision': 'a' * 40}
    CONFIG = {'devices': {'phone-udid': {'platform': 'iOS', 'installationID': 'p'},
                          'watch-udid': {'platform': 'watchOS', 'installationID': 'w'}}}

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(); self.addCleanup(self.temp.cleanup)
        self.directory = Path(self.temp.name)
        self.sent = []
        patcher = patch.object(up.update_push, 'configuration', return_value=self.CONFIG)
        patcher.start(); self.addCleanup(patcher.stop)

    def send(self, *args, **kwargs):
        self.sent.append((args, kwargs))

    def test_iphone_alone_is_told_the_build_is_ready(self):
        # The Watch mirrors the phone's alert, so a second push would only buzz twice.
        messages = up.announce_available(self.STATE, self.directory, send=self.send)
        self.assertEqual(len(self.sent), 1)
        (directory, platform, device, version, build_number, revision, _), options = self.sent[0]
        self.assertEqual((platform, device, version, build_number, revision),
                         ('iOS', 'phone-udid', '0.1.0', '3558', 'a' * 40))
        self.assertEqual(options, {'kind': 'available'})
        self.assertEqual(messages, ['iPhone told that build 3558 is ready (accepted by Apple)'])

    def test_resumed_release_does_not_announce_the_same_build_twice(self):
        up.announce_available(self.STATE, self.directory, send=self.send)
        messages = up.announce_available(self.STATE, self.directory, send=self.send)
        self.assertEqual(len(self.sent), 1)
        self.assertEqual(messages, ['iPhone already told that build 3558 is ready'])

    def test_failed_send_is_retried_with_the_same_apns_identity(self):
        def failing(*args, **kwargs):
            self.sent.append((args, kwargs)); raise up.update_push.PushError('APNs down')
        with self.assertRaisesRegex(up.update_push.PushError, 'APNs down'):
            up.announce_available(self.STATE, self.directory, send=failing)
        up.announce_available(self.STATE, self.directory, send=self.send)
        self.assertEqual(len(self.sent), 2)
        self.assertEqual(self.sent[0][0][6], self.sent[1][0][6])

    def test_next_build_is_announced(self):
        up.announce_available(self.STATE, self.directory, send=self.send)
        up.announce_available(dict(self.STATE, buildNumber='3559', revision='b' * 40), self.directory, send=self.send)
        self.assertEqual([call[0][4] for call in self.sent], ['3558', '3559'])

    def test_no_mapped_iphone_is_reported_not_skipped_silently(self):
        with patch.object(up.update_push, 'configuration', return_value={'devices': {}}):
            with self.assertRaisesRegex(up.update_push.PushError, 'iPhone'):
                up.announce_available(self.STATE, self.directory, send=self.send)
        self.assertEqual(self.sent, [])


class TrimTests(unittest.TestCase):
    """Real git in a temporary repository: the worktree checks are what keep unpushed work safe."""
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(); self.addCleanup(self.temp.cleanup)
        base = Path(self.temp.name)
        self.repo, remote = base / 'repo', base / 'remote.git'
        def git(*args, cwd=self.repo):
            return subprocess.run(['git', *map(str, args)], cwd=cwd, check=True, capture_output=True, text=True).stdout.strip()
        self.git = git
        git('init', '-q', '--bare', remote, cwd=base)
        git('init', '-q', '-b', 'master', self.repo, cwd=base)
        git('-c', 'user.name=t', '-c', 'user.email=t@t', 'commit', '-q', '--allow-empty', '-m', 'pushed')
        git('remote', 'add', 'origin', remote)
        git('push', '-q', 'origin', 'master')
        git('fetch', '-q', 'origin')
        self.pushed = git('rev-parse', 'HEAD')
        git('-c', 'user.name=t', '-c', 'user.email=t@t', 'commit', '-q', '--allow-empty', '-m', 'local only')
        self.local = git('rev-parse', 'HEAD')
        self.runs = base / 'runs'; self.runs.mkdir()
        (self.runs / '.upload.lock').touch()
        self.tf = types.SimpleNamespace(ROOT=self.repo, RUNS=self.runs)

    def release(self, name, phase, revision=None):
        folder = self.runs / name
        for part in up.REBUILDABLE + ('Ironroad.xcarchive',):
            (folder / part).mkdir(parents=True)
            (folder / part / 'file').write_bytes(b'x' * 100)
        for log in ('upload.log', 'ExportOptions.plist'):
            (folder / log).write_text('kept')
        revision = revision or self.pushed
        self.git('worktree', 'add', '-q', '--detach', folder / 'source', revision)
        (folder / 'upload-state.json').write_text(json.dumps(dict(phase=phase, buildNumber=name[-2:], revision=revision)))
        (folder / 'receipt.json').write_text(json.dumps(dict(phase='prepared', revision=revision)))
        return folder

    def kept(self, folder):
        return sorted(p.name for p in folder.iterdir())

    def test_shipped_releases_keep_their_records_and_the_newest_three_keep_their_archive(self):
        for day in range(1, 6):
            self.release(f'2026102{day}T000000Z-0{day}', 'available')
        up.trim_releases(self.tf, apply=True)
        records = ['ExportOptions.plist', 'receipt.json', 'trim.json', 'upload-state.json', 'upload.log']
        for day in range(1, 6):
            folder = self.runs / f'2026102{day}T000000Z-0{day}'
            self.assertEqual(self.kept(folder), sorted(records + (['Ironroad.xcarchive'] if day >= 3 else [])))
            self.assertGreater(json.loads((folder / 'trim.json').read_text())['freedBytes'], 0)
        self.assertNotIn('source', self.git('worktree', 'list'))

    def test_an_unshipped_run_that_could_still_resume_is_left_whole(self):
        self.release('20261020T000000Z-01', 'available')
        waiting = self.release('20261021T000000Z-02', 'needs-attention')
        up.trim_releases(self.tf, apply=True)
        self.assertIn('DerivedData', self.kept(waiting))
        self.assertTrue((waiting / 'source').exists())

    def test_a_failed_run_followed_by_a_shipped_one_loses_its_archive_and_source(self):
        failed = self.release('20261020T000000Z-01', 'needs-attention')
        self.release('20261021T000000Z-02', 'available')
        up.trim_releases(self.tf, apply=True)
        self.assertNotIn('Ironroad.xcarchive', self.kept(failed))
        self.assertFalse((failed / 'source').exists())

    def test_source_whose_commit_is_on_no_remote_is_kept(self):
        folder = self.release('20261020T000000Z-01', 'available', revision=self.local)
        plans = up.trim_releases(self.tf, apply=True)
        self.assertTrue((folder / 'source').exists())
        self.assertFalse((folder / 'DerivedData').exists())
        self.assertIn('no remote', plans[0]['held'])

    def test_source_with_uncommitted_changes_is_kept(self):
        folder = self.release('20261020T000000Z-01', 'available')
        (folder / 'source' / 'notes.txt').write_text('unsaved work')
        plans = up.trim_releases(self.tf, apply=True)
        self.assertTrue((folder / 'source' / 'notes.txt').exists())
        self.assertIn('uncommitted', plans[0]['held'])

    def test_a_commit_git_cannot_find_keeps_its_source(self):
        folder = self.release('20261020T000000Z-01', 'available')
        state = json.loads((folder / 'upload-state.json').read_text())
        (folder / 'upload-state.json').write_text(json.dumps(dict(state, revision='f' * 40)))
        up.trim_releases(self.tf, apply=True)
        self.assertTrue((folder / 'source').exists())

    def test_preview_deletes_nothing_and_trimming_twice_frees_nothing_more(self):
        folder = self.release('20261020T000000Z-01', 'available')
        before = self.kept(folder)
        plans = up.trim_releases(self.tf, apply=False)
        self.assertGreater(plans[0]['bytes'], 0)
        self.assertEqual(self.kept(folder), before)
        up.trim_releases(self.tf, apply=True)
        self.assertEqual(up.trim_releases(self.tf, apply=False), [])

    def test_trim_waits_for_a_running_release(self):
        folder = self.release('20261020T000000Z-01', 'available')
        with up.release_lock(self.runs), self.assertRaisesRegex(up.UploadError, 'Another'):
            up.trim(self.tf, apply=True)
        self.assertTrue((folder / 'DerivedData').exists())
        with contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertEqual(up.trim(self.tf, apply=True), 0)
        self.assertIn('Freed', out.getvalue())
        self.assertFalse((folder / 'DerivedData').exists())

    def test_a_tidy_up_problem_never_fails_a_release_that_has_shipped(self):
        self.release('20261020T000000Z-01', 'available')
        with patch.object(up.shutil, 'rmtree', side_effect=PermissionError('locked')), \
             contextlib.redirect_stderr(io.StringIO()) as err:
            up.after_release(self.tf)
        self.assertIn('were not tidied', err.getvalue())
