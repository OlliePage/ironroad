import hashlib
import importlib.util
import json
import plistlib
import re
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import prepare_testflight as tf
import update_apps

SHA = 'a' * 40
check_source = tf.check_source

class PreparationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.run = Path(self.temp.name)
        self.cache = self.run / 'shared-package-cache'
        self.wardrobe_catalogues = {}
        pins = patch.object(tf, 'WARDROBE_CATALOGUES', self.wardrobe_catalogues)
        pins.start()
        self.addCleanup(pins.stop)
        # The checkout is made up too, so there is no project in it to read.
        for name, stand_in in (('PACKAGE_CACHE', self.cache), ('check_source', Mock()), ('release_number', Mock(return_value=60))):
            patcher = patch.object(tf, name, stand_in)
            patcher.start(); self.addCleanup(patcher.stop)

    def package(self, version='0.1.0'):
        app = self.run / 'Ironroad.app'
        for relative, identifier in tf.BUNDLES.items():
            bundle = app / relative
            bundle.mkdir(parents=True, exist_ok=True)
            info = dict(CFBundleIdentifier=identifier, CFBundleVersion='3000',
                        CFBundleShortVersionString=version)
            if relative in ('', 'Watch/Ironroad.app'):
                info.update(IronroadSourceRevision=SHA, IronroadAPSEnvironment='production', ITSAppUsesNonExemptEncryption=False)
            if not relative.startswith('Watch/'):
                info.update(UIDeviceFamily=[1, 2])
            if relative in ('', 'Watch/Ironroad.app'):
                info.update(NSHealthShareUsageDescription='Read Health records for game progress.',
                            NSHealthUpdateUsageDescription='Ironroad does not write Health records.')
            if relative == '':
                info.update(NSSupportsLiveActivities=True)
                info.update(NSLocationWhenInUseUsageDescription='Measures a run.', NSBluetoothAlwaysUsageDescription='Reaches your iPad.',
                            NSMotionUsageDescription='Counts your steps.',
                            UIBackgroundModes=['remote-notification', 'location', 'bluetooth-central', 'bluetooth-peripheral'])
            if relative == 'Watch/Ironroad.app':
                info.update(WKCompanionAppBundleIdentifier=tf.MAIN_ID, WKApplication=True, WKBackgroundModes=['workout-processing'],
                            NSLocationWhenInUseUsageDescription='Draws a route.', UIBackgroundModes=['remote-notification', 'location', 'audio'])
            (bundle / 'Info.plist').write_bytes(plistlib.dumps(info))
            if relative in ('', 'Watch/Ironroad.app'):
                self.package_wardrobe(bundle, relative)
        return app

    def package_wardrobe(self, bundle, relative):
        def digest(data):
            return hashlib.sha256(data).hexdigest()

        body = bundle / 'own-body'
        (body / 'Rest').mkdir(parents=True, exist_ok=True)
        book = json.dumps({'device': relative or 'phone'}).encode()
        layer = b'base artwork'
        (body / 'book.json').write_bytes(book)
        (body / 'Rest/base.png').write_bytes(layer)
        index = {'schema': 1, 'bookSHA256': digest(book), 'files': {
            'Rest/base.png': {'bytes': len(layer), 'sha256': digest(layer)},
            'Rest/vest.png': {'bytes': 4, 'sha256': digest(b'vest'), 'item': 'vest'},
        }}
        catalogue = json.dumps(index).encode()
        (bundle / 'wardrobe.json').write_bytes(catalogue)
        (bundle / 'wardrobe-origin.txt').write_bytes(tf.WARDROBE_ORIGIN)
        self.wardrobe_catalogues[relative] = digest(catalogue)

    def entitlements(self, bundle):
        identifier = plistlib.loads((bundle / 'Info.plist').read_bytes())['CFBundleIdentifier']
        ent = {'application-identifier': tf.TEAM + '.' + identifier,
               'com.apple.developer.team-identifier': tf.TEAM, 'get-task-allow': False}
        if identifier in (tf.MAIN_ID, tf.MAIN_ID + '.watch'):
            ent['aps-environment'] = 'production'
        if identifier in (tf.MAIN_ID, tf.MAIN_ID + '.watch'):
            ent.update({'com.apple.developer.healthkit': True, 'com.apple.developer.applesignin': ['Default']})
        if identifier == tf.MAIN_ID:
            ent['com.apple.developer.healthkit.background-delivery'] = True
        if identifier in (tf.MAIN_ID, tf.MAIN_ID + '.skillswidget'):
            ent['com.apple.security.application-groups'] = [tf.APP_GROUP]
        if identifier in (tf.MAIN_ID + '.watch', tf.MAIN_ID + '.watch.complications'):
            ent['keychain-access-groups'] = [tf.TEAM + '.' + tf.MAIN_ID + '.watch.complications']
        return ent

    def test_export_is_local_internal_only_and_does_not_renumber(self):
        options = tf.export_options()
        self.assertEqual(options['method'], 'app-store-connect')
        self.assertEqual(options['destination'], 'export')
        self.assertIs(options['testFlightInternalTestingOnly'], True)
        self.assertIs(options['manageAppVersionAndBuildNumber'], False)

    def test_only_a_build_for_friends_may_leave_the_team(self):
        ordinary, friends = tf.export_options(), tf.export_options(for_friends=True)
        self.assertIs(friends.pop('testFlightInternalTestingOnly'), False)
        self.assertIs(ordinary.pop('testFlightInternalTestingOnly'), True)
        self.assertEqual(friends, ordinary)

    def test_archive_uses_release_generic_destination_and_external_outputs(self):
        cmd = tf.archive_command(self.run, SHA, '3000', '60')
        self.assertIn('archive', cmd)
        self.assertEqual(cmd[cmd.index('-configuration') + 1], 'Release')
        self.assertEqual(cmd[cmd.index('-destination') + 1], 'generic/platform=iOS')
        self.assertIn('CURRENT_PROJECT_VERSION=3000', cmd)
        self.assertIn('MARKETING_VERSION=60', cmd)
        self.assertIn('IRONROAD_SOURCE_REVISION=' + SHA, cmd)
        self.assertNotIn('-allowProvisioningDeviceRegistration', cmd)
        for option in ('-archivePath', '-derivedDataPath', '-clonedSourcePackagesDirPath'):
            self.assertTrue(Path(cmd[cmd.index(option)+1]).is_relative_to(self.run))

    def test_all_six_bundles_pass_distribution_audit(self):
        app = self.package()
        result = tf.audit(app, SHA, '3000', distribution=True, signed=self.entitlements)
        self.assertEqual(len(result['bundles']), 6)

    def test_both_signed_wardrobes_must_match_the_verified_release(self):
        app = self.package()
        cases = (
            ('wardrobe-origin.txt', b'https://example.org/', 'origin differs'),
            ('wardrobe.json', b'{}', 'catalogue differs'),
            ('own-body/book.json', b'{}', 'book differs'),
            ('own-body/Rest/base.png', b'fake artwork', 'layer differs'),
            ('own-body/Rest/base.png', None, 'missing a local layer'),
            ('own-body/Rest/vest.png', b'vest', 'unexpected local layer'),
        )
        for relative, label in (('', 'iPhone and iPad'), ('Watch/Ironroad.app', 'Watch')):
            for path, contents, error in cases:
                with self.subTest(device=label, path=path, error=error):
                    file = app / relative / path
                    original = file.read_bytes() if file.exists() else None
                    if contents is None:
                        file.unlink()
                    else:
                        file.write_bytes(contents)
                    with self.assertRaisesRegex(tf.UpdateError, f'{label} wardrobe.*{error}'):
                        tf.audit(app, SHA, '3000', distribution=True, signed=self.entitlements)
                    if original is None:
                        file.unlink()
                    else:
                        file.write_bytes(original)

    def test_a_new_version_is_taken_in_all_six_bundles_and_refused_in_five(self):
        version = re.search(r'MARKETING_VERSION: (\S+)', (tf.ROOT / 'app/project.yml').read_text()).group(1)
        app = self.package(version)
        audit = lambda: tf.audit(app, SHA, '3000', distribution=True, signed=self.entitlements)
        self.assertEqual(audit()['version'], version)
        for relative in tf.BUNDLES:
            path = app / relative / 'Info.plist'
            original = path.read_bytes()
            path.write_bytes(plistlib.dumps(plistlib.loads(original) | {'CFBundleShortVersionString': '0.0.1'}))
            with self.subTest(bundle=relative), self.assertRaisesRegex(tf.UpdateError, 'Marketing versions differ'):
                audit()
            path.write_bytes(original)

    def test_an_app_that_says_another_version_than_its_release_is_refused(self):
        app = self.package('60')
        audit = lambda version: tf.audit(app, SHA, '3000', distribution=True, signed=self.entitlements, expected_version=version)
        self.assertEqual(audit('60')['version'], '60')
        with self.assertRaisesRegex(tf.UpdateError, 'says version 60, but this release is 60.1'):
            audit('60.1')

    def test_a_watch_app_too_big_for_apple_stops_the_audit(self):
        app = self.package()
        audit = lambda: tf.audit(app, SHA, '3000', signed=self.entitlements)
        picture = app / 'Watch/Ironroad.app/own-body.png'
        with patch.object(tf, 'WATCH_LIMIT', 20_000):
            audit()
            picture.write_bytes(b'a' * 20_001)
            with self.assertRaisesRegex(tf.UpdateError, 'Watch app is'): audit()

    def test_a_program_counts_once_for_the_watch_that_runs_it(self):
        header = b'\xca\xfe\xba\xbe' + (2).to_bytes(4, 'big')
        for size in (300, 500):
            header += b''.join(value.to_bytes(4, 'big') for value in (0, 0, 0, size, 0))
        program = self.run / 'Ironroad'
        program.write_bytes(header + b'a' * 800)
        self.assertEqual(tf.largest_slice(program), 500)

    def test_missing_encryption_metadata_fails_archive_audit(self):
        app = self.package()
        for relative in ('', 'Watch/Ironroad.app'):
            path = app / relative / 'Info.plist'
            info = plistlib.loads(path.read_bytes()); info.pop('ITSAppUsesNonExemptEncryption')
            path.write_bytes(plistlib.dumps(info))
            with self.assertRaises(tf.UpdateError): tf.audit(app, SHA, '3000', signed=self.entitlements)
            info['ITSAppUsesNonExemptEncryption'] = False; path.write_bytes(plistlib.dumps(info))

    def test_a_release_that_lost_the_ipad_is_refused(self):
        app = self.package()
        for relative in ('', 'PlugIns/IronroadNotificationContent.appex'):
            path = app / relative / 'Info.plist'
            original = path.read_bytes()
            path.write_bytes(plistlib.dumps(plistlib.loads(original) | {'UIDeviceFamily': [1]}))
            with self.assertRaisesRegex(tf.UpdateError, 'both iPhone and iPad'):
                tf.audit(app, SHA, '3000', signed=self.entitlements)
            path.write_bytes(original)

    def test_a_release_leaves_out_what_only_developer_builds_use(self):
        # They took up 42 of the released app's 207 MB.
        app = self.package()
        for folder in ('Bakes', 'DemoFixtures'):
            with self.subTest(folder=folder):
                (app / folder).mkdir()
                with self.assertRaisesRegex(tf.UpdateError, folder):
                    tf.audit(app, SHA, '3000', signed=self.entitlements)
                (app / folder).rmdir()
        # The Watch shipped the demo's week until 29 December 2026: it is a file of its own there.
        for name in ('Watch/Ironroad.app/forecast-2026-10-04T23:00:00Z.json', 'AvatarProofManifest.json'):
            with self.subTest(name=name):
                (app / name).write_text('{}')
                with self.assertRaisesRegex(tf.UpdateError, 'developer build'):
                    tf.audit(app, SHA, '3000', signed=self.entitlements)
                (app / name).unlink()
        tf.audit(app, SHA, '3000', signed=self.entitlements)

    def test_the_project_is_read_for_developers_files_before_the_archive(self):
        check_source(tf.ROOT)
        project = (tf.ROOT / 'app/Ironroad.xcodeproj/project.pbxproj').read_text()
        source = self.run / 'read'
        (source / 'app/Ironroad.xcodeproj').mkdir(parents=True)
        for setting, less, fault in (
                ('EXCLUDED_SOURCE_FILE_NAMES = "forecast-20*.json";', '', 'forecast-2026-10-04T23:00:00Z.json in IronroadWatch'),
                ('AvatarProof*.usdz ', '', 'AvatarProof.*usdz in Ironroad,'),
                (' DemoFixtures";', '";', 'DemoFixtures in Ironroad,')):
            with self.subTest(setting=setting):
                self.assertIn(setting, project)
                (source / 'app/Ironroad.xcodeproj/project.pbxproj').write_text(project.replace(setting, less))
                with self.assertRaisesRegex(tf.UpdateError, fault):
                    check_source(source)

    def test_friends_wait_for_the_privacy_policy_before_the_archive(self):
        source = self.run / 'read'
        (source / 'app/Ironroad.xcodeproj').mkdir(parents=True); (source / 'app/sources/iOS').mkdir(parents=True)
        (source / 'app/Ironroad.xcodeproj/project.pbxproj').write_bytes((tf.ROOT / 'app/Ironroad.xcodeproj/project.pbxproj').read_bytes())
        info = source / 'app/sources/iOS/Info.plist'
        info.write_bytes(plistlib.dumps(dict(IronroadPrivacyPolicy='')))
        check_source(source)
        with self.assertRaisesRegex(tf.UpdateError, 'privacy policy'):
            check_source(source, for_friends=True)
        info.write_bytes(plistlib.dumps(dict(IronroadPrivacyPolicy='https://example.org/privacy/')))
        check_source(source, for_friends=True)

    def test_a_project_that_is_refused_is_never_archived(self):
        calls = []
        def execute(args, **kwargs):
            calls.append(list(map(str, args)))
            return SHA if 'rev-parse' in args else ''
        tf.check_source.side_effect = tf.UpdateError('A release would carry it')
        with self.assertRaises(tf.UpdateError):
            tf.prepare(self.run, '3000', execute, for_friends=True)
        tf.check_source.assert_called_once_with(self.run / 'source', True)
        self.assertFalse(any('archive' in args for args in calls))

    def test_failed_release_tests_prevent_archive(self):
        calls = []
        def execute(args, **kwargs):
            calls.append(list(map(str, args)))
            return SHA if 'rev-parse' in args else ''
        def failed_tests(source, revision, cancel):
            self.assertEqual(source, self.run / 'source')
            self.assertEqual(revision, SHA)
            raise tf.UpdateError('project test failed')
        with self.assertRaises(tf.UpdateError):
            tf.prepare(self.run, '3000', execute, gate=failed_tests)
        self.assertFalse(any('-exportArchive' in args for args in calls))
        self.assertFalse((self.run / 'Ironroad.xcarchive').exists())

    def test_archive_shares_one_persistent_package_cache_but_keeps_its_own_clones(self):
        cmd = tf.archive_command(self.run, SHA, '3000', '60')
        self.assertEqual(Path(cmd[cmd.index('-packageCachePath') + 1]), self.cache)
        self.assertNotIn('-disablePackageRepositoryCache', cmd)
        # Concurrent builds sharing one clone directory deadlocked on 27 Sep 2026.
        self.assertTrue(Path(cmd[cmd.index('-clonedSourcePackagesDirPath') + 1]).is_relative_to(self.run))
        self.assertIn('-onlyUsePackageVersionsFromResolvedFile', cmd)

    def test_widget_identifier_has_one_component_below_phone(self):
        self.assertEqual(tf.BUNDLES['PlugIns/IronroadSkillsWidget.appex'],
                         tf.MAIN_ID + '.skillswidget')

    def test_old_widget_identity_is_rejected(self):
        app = self.package()
        path = app / 'PlugIns/IronroadSkillsWidget.appex/Info.plist'
        info = plistlib.loads(path.read_bytes())
        info['CFBundleIdentifier'] = tf.MAIN_ID + '.widgets.skills'
        path.write_bytes(plistlib.dumps(info))
        with self.assertRaises(tf.UpdateError):
            tf.audit(app, SHA, '3000', signed=self.entitlements)

    def test_health_usage_descriptions_are_required_before_export(self):
        # Apple refused build 3553 for want of one on the iPhone.
        app = self.package()
        for relative in ('', 'Watch/Ironroad.app'):
            path = app / relative / 'Info.plist'
            original = path.read_bytes()
            for key in ('NSHealthShareUsageDescription', 'NSHealthUpdateUsageDescription'):
                for value in (None, '', '   '):
                    info = plistlib.loads(original)
                    if value is None: info.pop(key)
                    else: info[key] = value
                    path.write_bytes(plistlib.dumps(info))
                    with self.subTest(app=relative, key=key, value=value), self.assertRaisesRegex(tf.UpdateError, key):
                        tf.audit(app, SHA, '3000', signed=self.entitlements)
            path.write_bytes(original)
        tf.audit(app, SHA, '3000', signed=self.entitlements)

    def test_a_release_without_the_lock_screen_panel_is_refused(self):
        # Without the key iOS refuses every panel, and nothing in the app says so.
        app = self.package()
        path = app / 'Info.plist'
        original = path.read_bytes()
        for value in (None, False, 'YES'):
            info = plistlib.loads(original)
            if value is None: info.pop('NSSupportsLiveActivities')
            else: info['NSSupportsLiveActivities'] = value
            path.write_bytes(plistlib.dumps(info))
            with self.subTest(value=value), self.assertRaisesRegex(tf.UpdateError, 'Lock Screen panel is not switched on in the app'):
                tf.audit(app, SHA, '3000', signed=self.entitlements)
        path.write_bytes(original)
        self.assertNotIn('NSSupportsLiveActivities', plistlib.loads((app / 'Watch/Ironroad.app/Info.plist').read_bytes()))
        tf.audit(app, SHA, '3000', signed=self.entitlements)

    def test_only_the_watch_keeps_a_workout_awake(self):
        app = self.package()
        for relative, modes, words in (('Watch/Ironroad.app', None, 'Watch workouts are not switched on in the app'),
                                       ('', ['workout-processing'], 'Only a Watch app')):
            path = app / relative / 'Info.plist'
            original = path.read_bytes()
            info = plistlib.loads(original)
            info.pop('WKBackgroundModes', None)
            if modes: info['UIBackgroundModes'] = modes
            path.write_bytes(plistlib.dumps(info))
            with self.subTest(app=relative), self.assertRaisesRegex(tf.UpdateError, words):
                tf.audit(app, SHA, '3000', signed=self.entitlements)
            path.write_bytes(original)
        tf.audit(app, SHA, '3000', signed=self.entitlements)

    def test_the_iphone_may_not_say_it_only_reads_health(self):
        app = self.package()
        path = app / 'Info.plist'
        original = path.read_bytes()
        for words in ('Ironroad only reads the Health data you choose to share.', 'It never changes your records.'):
            path.write_bytes(plistlib.dumps(plistlib.loads(original) | {'NSHealthUpdateUsageDescription': words}))
            with self.subTest(words=words), self.assertRaisesRegex(tf.UpdateError, 'saves lifts'):
                tf.audit(app, SHA, '3000', signed=self.entitlements)

    def test_a_run_needs_its_location_words_and_mode_on_the_iphone(self):
        app = self.package()
        path = app / 'Info.plist'
        original = path.read_bytes()
        for change, fault in [({'NSLocationWhenInUseUsageDescription': ' '}, 'NSLocationWhenInUse'),
                              ({'UIBackgroundModes': ['remote-notification']}, 'missing: location'),
                              ({'UIBackgroundModes': ['location', 'workout-processing']}, 'workout-processing')]:
            path.write_bytes(plistlib.dumps(plistlib.loads(original) | change))
            with self.subTest(change=change), self.assertRaisesRegex(tf.UpdateError, fault):
                tf.audit(app, SHA, '3000', signed=self.entitlements)

    def test_bluetooth_needs_its_words_and_both_modes_on_the_iphone(self):
        app = self.package()
        path = app / 'Info.plist'
        original = path.read_bytes()
        for change, fault in [({'NSBluetoothAlwaysUsageDescription': ' '}, 'NSBluetoothAlwaysUsageDescription'),
                              ({'NSMotionUsageDescription': ' '}, 'NSMotionUsageDescription'),
                              ({'UIBackgroundModes': ['remote-notification', 'location', 'bluetooth-peripheral']}, 'missing: bluetooth-central'),
                              ({'UIBackgroundModes': ['remote-notification', 'location', 'bluetooth-central']}, 'missing: bluetooth-peripheral')]:
            path.write_bytes(plistlib.dumps(plistlib.loads(original) | change))
            with self.subTest(change=change), self.assertRaisesRegex(tf.UpdateError, fault):
                tf.audit(app, SHA, '3000', signed=self.entitlements)

    def test_a_run_needs_its_location_words_and_mode_on_the_watch(self):
        app = self.package()
        path = app / 'Watch/Ironroad.app/Info.plist'
        original = path.read_bytes()
        for change in ({'NSLocationWhenInUseUsageDescription': ' '}, {'UIBackgroundModes': ['remote-notification']}):
            path.write_bytes(plistlib.dumps(plistlib.loads(original) | change))
            with self.subTest(change=change), self.assertRaisesRegex(tf.UpdateError, 'not switched on in the Watch app: location'):
                tf.audit(app, SHA, '3000', signed=self.entitlements)

    def test_the_watch_may_tap_the_wrist_during_a_workout(self):
        app = self.package()
        path = app / 'Watch/Ironroad.app/Info.plist'
        path.write_bytes(plistlib.dumps(plistlib.loads(path.read_bytes()) | {'UIBackgroundModes': ['remote-notification', 'location']}))
        with self.assertRaisesRegex(tf.UpdateError, 'not switched on in the Watch app: audio'):
            tf.audit(app, SHA, '3000', signed=self.entitlements)

    def test_the_iphone_and_the_watch_each_need_their_health_entitlement(self):
        app = self.package()
        for identifier in (tf.MAIN_ID, tf.MAIN_ID + '.watch'):
            def bad(bundle):
                ent = self.entitlements(bundle)
                if plistlib.loads((bundle / 'Info.plist').read_bytes())['CFBundleIdentifier'] == identifier:
                    del ent['com.apple.developer.healthkit']
                return ent
            with self.subTest(identifier=identifier), self.assertRaisesRegex(tf.UpdateError, 'HealthKit'):
                tf.audit(app, SHA, '3000', signed=bad)

    def test_missing_or_wrong_widget_version_fails(self):
        app = self.package()
        info = app / 'PlugIns/IronroadSkillsWidget.appex/Info.plist'
        data = plistlib.loads(info.read_bytes()); data['CFBundleVersion'] = '1'
        info.write_bytes(plistlib.dumps(data))
        with self.assertRaises(tf.UpdateError): tf.audit(app, SHA, '3000', signed=self.entitlements)
        info.unlink()
        with self.assertRaises(tf.UpdateError): tf.audit(app, SHA, '3000', signed=self.entitlements)

    def test_secrets_tests_and_unexpected_extensions_are_rejected(self):
        app = self.package()
        for name in ('BundledWorlds.json', '.env.local', 'AuthKey.p8', 'Hidden.xctest', 'PlugIns/Unexpected.appex'):
            with self.subTest(name=name):
                path = app / name; path.touch()
                with self.assertRaises(tf.UpdateError): tf.audit(app, SHA, '3000', signed=self.entitlements)
                path.unlink()

    def test_a_key_in_any_file_stops_the_release_and_is_never_printed(self):
        app = self.package()
        tail = 'A1b2C3d4' * 8
        keys = {'IRONROAD1.' + tail: 'setup code', 'irk1_' + tail: "player's own key", 'FlyV1 fm2_' + tail: 'Fly token',
                '-----BEGIN PRIVATE KEY-----\n' + tail: 'private key', '{"readKey": "' + tail + '"}': "server's keys"}
        for text, kind in keys.items():
            for place in ('worlds.bin', 'Watch/Ironroad.app/notes.txt'):
                with self.subTest(kind=kind, place=place):
                    path = app / place
                    path.write_bytes(b'\x00\xff' + text.encode() + b'\x00')
                    with self.assertRaisesRegex(tf.UpdateError, kind) as refused:
                        tf.audit(app, SHA, '3000', signed=self.entitlements)
                    self.assertIn(place, str(refused.exception))
                    self.assertNotIn(tail, str(refused.exception))
                    path.unlink()

    def test_words_about_keys_are_not_keys(self):
        app = self.package()
        (app / 'Ironroad').write_bytes(b'It starts with IRONROAD1.\x00irk1_\x00-----BEGIN PRIVATE KEY-----\x00"readKey"\x00')
        tf.audit(app, SHA, '3000', signed=self.entitlements)

    def test_friends_get_no_build_without_the_privacy_policy(self):
        app = self.package()
        self.assertIs(tf.audit(app, SHA, '3000', signed=self.entitlements)['forFriends'], False)
        path = app / 'Info.plist'
        info = plistlib.loads(path.read_bytes())
        for address in (None, '', ' ', 'http://example.org/privacy', 'https://', 'coming soon'):
            with self.subTest(address=address):
                path.write_bytes(plistlib.dumps(info if address is None else dict(info, IronroadPrivacyPolicy=address)))
                with self.assertRaisesRegex(tf.UpdateError, 'privacy policy'):
                    tf.audit(app, SHA, '3000', signed=self.entitlements, for_friends=True)
        path.write_bytes(plistlib.dumps(dict(info, IronroadPrivacyPolicy='https://example.org/privacy/')))
        self.assertIs(tf.audit(app, SHA, '3000', signed=self.entitlements, for_friends=True)['forFriends'], True)
        self.assertRegex((tf.ROOT / 'app/project.yml').read_text(), r'\n        IronroadPrivacyPolicy: "[^"]*"\n')

    def test_for_friends_belongs_to_a_build(self):
        for mode in ('trim', 'check-auth'):
            with self.subTest(mode=mode), patch('sys.stderr') as said:
                self.assertEqual(tf.main([mode, '--for-friends']), 1)
                self.assertIn('--for-friends', ''.join(str(call) for call in said.write.call_args_list))

    def test_distribution_rejects_development_push_and_debugger_entitlement(self):
        app = self.package()
        for key, value in [('aps-environment', 'development'), ('get-task-allow', True),
                           ('com.apple.developer.team-identifier', 'WRONG')]:
            def bad(bundle):
                ent = self.entitlements(bundle); ent[key] = value; return ent
            with self.subTest(key=key), self.assertRaises(tf.UpdateError):
                tf.audit(app, SHA, '3000', distribution=True, signed=bad)

    def test_distribution_requires_shared_capabilities(self):
        app = self.package()
        for key in ('com.apple.security.application-groups', 'keychain-access-groups',
                    'com.apple.developer.healthkit.background-delivery', 'com.apple.developer.applesignin'):
            def bad(bundle):
                ent = self.entitlements(bundle); ent.pop(key, None); return ent
            with self.subTest(key=key), self.assertRaises(tf.UpdateError):
                tf.audit(app, SHA, '3000', distribution=True, signed=bad)

    def test_pipeline_audits_before_and_after_export_and_never_uploads(self):
        calls = []
        def execute(arguments, **kwargs):
            words = list(map(str, arguments)); calls.append(words)
            if 'rev-parse' in words: return SHA
            if 'archive' in words: (self.run / 'Ironroad.xcarchive').mkdir()
            if '-exportArchive' in words:
                (self.run / 'export').mkdir()
                (self.run / 'export/Ironroad.ipa').touch()
            if words[0] == 'ditto':
                (self.run / 'export-audit/Payload/Ironroad.app').mkdir(parents=True)
            return ''
        def inspect(app, revision, number, **kwargs):
            calls.append(['audit', kwargs.get('distribution', False)])
            return {'bundles': list(tf.BUNDLES.values())}
        receipt = tf.prepare(self.run, '3000', execute, inspect)
        self.assertEqual(receipt['phase'], 'prepared')
        self.assertIs(receipt['uploadPerformed'], False)
        self.assertIn('externalFreeBytes', receipt['storageBefore'])
        self.assertIn('internalFreeBytes', receipt['storageAfter'])
        self.assertGreater(receipt['outputBytes'], 0)
        archive = next(i for i,c in enumerate(calls) if 'archive' in c)
        export = next(i for i,c in enumerate(calls) if '-exportArchive' in c)
        self.assertLess(archive, calls.index(['audit', False]))
        self.assertLess(calls.index(['audit', False]), export)
        self.assertGreater(calls.index(['audit', True]), export)
        self.assertFalse(any('upload' in str(c) or 'devicectl' in str(c) for c in calls))
        self.assertFalse(any('tmutil' in c[0] for c in calls if isinstance(c[0], str)))
        self.assertEqual(calls.count(['audit', False]), 1)
        self.assertEqual(calls.count(['audit', True]), 1)

    def test_a_build_for_friends_is_audited_as_one_and_exported_as_one(self):
        audits = []
        def execute(arguments, **kwargs):
            words = list(map(str, arguments))
            if 'rev-parse' in words: return SHA
            if 'archive' in words: (self.run / 'Ironroad.xcarchive').mkdir()
            if '-exportArchive' in words:
                (self.run / 'export').mkdir()
                (self.run / 'export/Ironroad.ipa').touch()
            if words[0] == 'ditto':
                (self.run / 'export-audit/Payload/Ironroad.app').mkdir(parents=True)
            return ''
        receipt = tf.prepare(self.run, '3000', execute, lambda *a, **kwargs: audits.append(kwargs) or {}, for_friends=True)
        self.assertEqual(audits, [{'for_friends': True, 'expected_version': '60'}, {'distribution': True, 'for_friends': True, 'expected_version': '60'}])
        self.assertIs(receipt['forFriends'], True)
        self.assertIs(receipt['uploadPerformed'], False)
        options = plistlib.loads((self.run / 'ExportOptions.plist').read_bytes())
        self.assertIs(options['testFlightInternalTestingOnly'], False)
        self.assertEqual(options['destination'], 'export')

    def test_archive_audit_failure_stops_export_and_records_failure(self):
        calls = []
        def execute(arguments, **kwargs):
            calls.append(list(map(str, arguments)))
            return SHA if 'rev-parse' in arguments else ''
        def reject(*args, **kwargs): raise tf.UpdateError('unsafe package')
        with self.assertRaises(tf.UpdateError): tf.prepare(self.run, '3000', execute, reject)
        self.assertFalse(any('-exportArchive' in c for c in calls))
        import json
        receipt = json.loads((self.run / 'receipt.json').read_text())
        self.assertEqual(receipt['phase'], 'failed')
        self.assertIs(receipt['uploadPerformed'], False)

    def export_retry_fixture(self):
        calls = []
        archive = self.run/'Ironroad.xcarchive'
        def execute(args, **kwargs):
            words = list(map(str, args)); calls.append(words)
            if 'rev-parse' in words: return SHA
            if 'archive' in words:
                archive.mkdir(exist_ok=True); (archive/'binary').write_bytes(b'verified')
            if '-exportArchive' in words:
                if sum('-exportArchive' in call for call in calls) == 1:
                    raise tf.UpdateError('distribution identity unavailable')
                (self.run/'export').mkdir(exist_ok=True)
                (self.run/'export/Ironroad.ipa').write_bytes(b'exported')
            if words[0] == 'ditto':
                (self.run/'export-audit/Payload/Ironroad.app').mkdir(parents=True,exist_ok=True)
            return ''
        def inspect(app, revision, number, **kwargs):
            calls.append(['audit', kwargs.get('distribution',False)])
            return dict(revision=revision,buildNumber=number,version='0.1.0')
        return calls,execute,inspect

    def test_failed_export_resumes_verified_archive_without_rebuild(self):
        import json
        calls,execute,inspect = self.export_retry_fixture()
        with self.assertRaises(tf.UpdateError): tf.prepare(self.run,'3000',execute,inspect)
        failed=json.loads((self.run/'receipt.json').read_text())
        self.assertIn('archiveSHA256',failed)
        self.assertEqual(failed['failedPhase'],'exporting')
        receipt=tf.prepare(self.run,'3000',execute,inspect,resume=True)
        self.assertEqual(receipt['phase'],'prepared')
        self.assertEqual(sum('archive' in call for call in calls),1)
        self.assertEqual(sum('-exportArchive' in call for call in calls),2)
        self.assertEqual(calls.count(['audit',False]),2)
        self.assertEqual(receipt['archiveSHA256'],failed['archiveSHA256'])

    def test_interrupted_resume_keeps_archive_checkpoint_for_next_retry(self):
        import json
        calls,execute,inspect = self.export_retry_fixture()
        with self.assertRaises(tf.UpdateError): tf.prepare(self.run,'3000',execute,inspect)
        checkpoint=json.loads((self.run/'receipt.json').read_text())['archiveSHA256']
        def interrupted(args, **kwargs):
            if '--check' in args: raise tf.UpdateError('interrupted before export retry')
            return execute(args, **kwargs)
        with self.assertRaises(tf.UpdateError):
            tf.prepare(self.run,'3000',interrupted,inspect,resume=True)
        self.assertEqual(json.loads((self.run/'receipt.json').read_text())['archiveSHA256'],checkpoint)
        receipt=tf.prepare(self.run,'3000',execute,inspect,resume=True)
        self.assertEqual(receipt['phase'],'prepared')
        self.assertEqual(sum('archive' in call for call in calls),1)

    def test_rejected_resume_keeps_original_identity_for_recovery(self):
        import json
        calls,execute,inspect = self.export_retry_fixture()
        with self.assertRaises(tf.UpdateError): tf.prepare(self.run,'3000',execute,inspect)
        def dirty(args, **kwargs):
            if 'status' in args: return ' M app/project.yml'
            return execute(args, **kwargs)
        with self.assertRaises(tf.UpdateError):
            tf.prepare(self.run,'3000',dirty,inspect,resume=True)
        with self.assertRaises(tf.UpdateError):
            tf.prepare(self.run,'3001',execute,inspect,resume=True)
        preserved=json.loads((self.run/'receipt.json').read_text())
        self.assertEqual(preserved['revision'],SHA)
        self.assertEqual(preserved['buildNumber'],'3000')
        receipt=tf.prepare(self.run,'3000',execute,inspect,resume=True)
        self.assertEqual(receipt['phase'],'prepared')
        self.assertEqual(sum('archive' in call for call in calls),1)

    def test_failed_export_resume_rejects_changed_archive(self):
        calls,execute,inspect = self.export_retry_fixture()
        with self.assertRaises(tf.UpdateError): tf.prepare(self.run,'3000',execute,inspect)
        (self.run/'Ironroad.xcarchive/binary').write_bytes(b'changed')
        for _ in range(2):
            with self.assertRaisesRegex(tf.UpdateError,'archive'):
                tf.prepare(self.run,'3000',execute,inspect,resume=True)
        self.assertEqual(sum('archive' in call for call in calls),1)
        self.assertEqual(sum('-exportArchive' in call for call in calls),1)

    def test_build_numbers_are_explicit_positive_integers(self):
        for value in ('', '0', '01', '1.1', '-1', '1;upload', '12345678901234567890'):
            with self.subTest(value=value), self.assertRaises(tf.UpdateError): tf.build_number(value)
        self.assertEqual(tf.build_number('3000'), '3000')

    def test_storage_rejects_wrong_volume_and_low_space_without_mkdir(self):
        info = {'VolumeUUID': tf.VOLUME_UUID, 'MountPoint': str(tf.VOLUME), 'Writable': True}
        for change, free in [({'VolumeUUID': 'wrong'}, 100 * 1024**3), ({}, 1)]:
            with self.subTest(change=change), patch.object(tf, 'volume_info', return_value=info | change), \
                 patch.object(tf.shutil, 'disk_usage', return_value=type('Space', (), {'free': free})()), \
                 patch.object(Path, 'is_mount', return_value=True), \
                 self.assertRaises(tf.UpdateError): tf.check_storage()

class ConcurrentReleaseGateTests(unittest.TestCase):
    """The release tests run beside the archive; nothing is exported unless they pass."""
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.run = Path(self.temp.name)
        self.archive = self.run / 'Ironroad.xcarchive'
        self.calls = []
        self.cache = self.run / 'shared-package-cache'
        # The checkout is made up too, so there is no project in it to read.
        for name, stand_in in (('PACKAGE_CACHE', self.cache), ('check_source', Mock()), ('release_number', Mock(return_value=60))):
            patcher = patch.object(tf, name, stand_in)
            patcher.start(); self.addCleanup(patcher.stop)

    def inspect(self, app, revision, number, **kwargs):
        self.calls.append(['audit', kwargs.get('distribution', False)])
        return dict(revision=revision, buildNumber=number, version='0.1.0')

    def executor(self, archive=None):
        def execute(args, **kwargs):
            words = list(map(str, args)); self.calls.append(words)
            if 'rev-parse' in words: return SHA
            if 'archive' in words:
                if archive is not None: archive(kwargs)
                self.archive.mkdir(exist_ok=True); (self.archive / 'binary').write_bytes(b'built')
            if '-exportArchive' in words:
                (self.run / 'export').mkdir(exist_ok=True); (self.run / 'export/Ironroad.ipa').write_bytes(b'ipa')
            if words[0] == 'ditto':
                (self.run / 'export-audit/Payload/Ironroad.app').mkdir(parents=True, exist_ok=True)
            return ''
        return execute

    def test_tests_and_archive_overlap_after_one_shared_package_fetch(self):
        import threading
        barrier = threading.Barrier(2, timeout=5)
        def gate(source, revision, cancel):
            self.calls.append(['tests'])
            barrier.wait()
        execute = self.executor(archive=lambda kwargs: barrier.wait())
        receipt = tf.prepare(self.run, '3000', execute, self.inspect, gate=gate)
        self.assertEqual(receipt['phase'], 'prepared')
        resolve = next(i for i, c in enumerate(self.calls) if c[:2] == ['swift', 'package'] and 'resolve' in c)
        archive = next(i for i, c in enumerate(self.calls) if 'archive' in c)
        tests = self.calls.index(['tests'])
        self.assertLess(resolve, min(archive, tests))
        words = self.calls[resolve]
        self.assertEqual(Path(words[words.index('--cache-path') + 1]), self.cache)
        self.assertIn('--force-resolved-versions', words)

    def test_tests_that_fail_after_the_archive_finished_discard_it(self):
        import threading
        built = threading.Event()
        def gate(source, revision, cancel):
            built.wait(5)
            raise tf.UpdateError('project test failed')
        execute = self.executor(archive=lambda kwargs: None)
        original = execute
        def signalling(args, **kwargs):
            result = original(args, **kwargs)
            if 'archive' in list(map(str, args)): built.set()
            return result
        with self.assertRaisesRegex(tf.UpdateError, 'project test failed'):
            tf.prepare(self.run, '3000', signalling, self.inspect, gate=gate)
        self.assertFalse(self.archive.exists())
        self.assertNotIn(['audit', False], self.calls)
        self.assertFalse(any('-exportArchive' in c for c in self.calls))

    def test_failing_tests_stop_an_archive_still_building(self):
        import threading
        seen = []
        def building(kwargs):
            seen.append(kwargs['cancel'].wait(5))
            raise update_apps.Cancelled('archive stopped')
        def gate(source, revision, cancel):
            raise tf.UpdateError('project test failed')
        with self.assertRaisesRegex(tf.UpdateError, 'project test failed'):
            tf.prepare(self.run, '3000', self.executor(archive=building), self.inspect, gate=gate)
        self.assertEqual(seen, [True])
        self.assertFalse(self.archive.exists())

    def test_a_failed_archive_stops_the_tests(self):
        seen = []
        def building(kwargs):
            raise tf.UpdateError('archive failed')
        def gate(source, revision, cancel):
            seen.append(cancel.wait(5))
            raise update_apps.Cancelled('tests stopped')
        with self.assertRaisesRegex(tf.UpdateError, 'archive failed'):
            tf.prepare(self.run, '3000', self.executor(archive=building), self.inspect, gate=gate)
        self.assertEqual(seen, [True])
        self.assertFalse(any('-exportArchive' in c for c in self.calls))


class TimeMachineTests(unittest.TestCase):
    def test_no_build_test_release_or_install_script_calls_time_machine(self):
        # Owner rule, 12 Oct 2026: builds never touch Time Machine; the external SSD is not backed up.
        root = Path(tf.__file__).resolve().parents[2]
        offenders = [str(path.relative_to(root)) for folder in ('tools',)
                     for path in (root / folder).rglob('*')
                     if path.is_file() and path.suffix in {'.py', '.sh'} and 'tests' not in path.parts
                     and 'tmutil' in path.read_text(errors='replace')]
        self.assertEqual(offenders, [])


if __name__ == '__main__': unittest.main()
