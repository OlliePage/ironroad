import importlib.util
import plistlib
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import prepare_testflight as tf

SHA = 'a' * 40

class PreparationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.run = Path(self.temp.name)

    def package(self):
        app = self.run / 'Ironroad.app'
        for relative, identifier in tf.BUNDLES.items():
            bundle = app / relative
            bundle.mkdir(parents=True, exist_ok=True)
            info = dict(CFBundleIdentifier=identifier, CFBundleVersion='3000',
                        CFBundleShortVersionString='0.1.0')
            if relative in ('', 'Watch/Ironroad.app'):
                info.update(IronroadSourceRevision=SHA, IronroadAPSEnvironment='production', ITSAppUsesNonExemptEncryption=False)
            if relative == '':
                info.update(NSHealthShareUsageDescription='Read Health records for game progress.',
                            NSHealthUpdateUsageDescription='Ironroad does not write Health records.')
            if relative == 'Watch/Ironroad.app':
                info.update(WKCompanionAppBundleIdentifier=tf.MAIN_ID, WKApplication=True)
            (bundle / 'Info.plist').write_bytes(plistlib.dumps(info))
        return app

    def entitlements(self, bundle):
        identifier = plistlib.loads((bundle / 'Info.plist').read_bytes())['CFBundleIdentifier']
        ent = {'application-identifier': tf.TEAM + '.' + identifier,
               'com.apple.developer.team-identifier': tf.TEAM, 'get-task-allow': False}
        if identifier in (tf.MAIN_ID, tf.MAIN_ID + '.watch'):
            ent['aps-environment'] = 'production'
        if identifier == tf.MAIN_ID:
            ent.update({'com.apple.developer.healthkit': True,
                        'com.apple.developer.healthkit.background-delivery': True})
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

    def test_archive_uses_release_generic_destination_and_external_outputs(self):
        cmd = tf.archive_command(self.run, SHA, '3000')
        self.assertIn('archive', cmd)
        self.assertEqual(cmd[cmd.index('-configuration') + 1], 'Release')
        self.assertEqual(cmd[cmd.index('-destination') + 1], 'generic/platform=iOS')
        self.assertIn('CURRENT_PROJECT_VERSION=3000', cmd)
        self.assertIn('IRONROAD_SOURCE_REVISION=' + SHA, cmd)
        self.assertNotIn('-allowProvisioningDeviceRegistration', cmd)
        for option in ('-archivePath', '-derivedDataPath', '-clonedSourcePackagesDirPath'):
            self.assertTrue(Path(cmd[cmd.index(option)+1]).is_relative_to(self.run))

    def test_all_six_bundles_pass_distribution_audit(self):
        app = self.package()
        result = tf.audit(app, SHA, '3000', distribution=True, signed=self.entitlements)
        self.assertEqual(len(result['bundles']), 6)

    def test_missing_encryption_metadata_fails_archive_audit(self):
        app = self.package()
        for relative in ('', 'Watch/Ironroad.app'):
            path = app / relative / 'Info.plist'
            info = plistlib.loads(path.read_bytes()); info.pop('ITSAppUsesNonExemptEncryption')
            path.write_bytes(plistlib.dumps(info))
            with self.assertRaises(tf.UpdateError): tf.audit(app, SHA, '3000', signed=self.entitlements)
            info['ITSAppUsesNonExemptEncryption'] = False; path.write_bytes(plistlib.dumps(info))

    def test_failed_release_tests_prevent_archive(self):
        calls = []
        def execute(args, **kwargs):
            calls.append(list(map(str, args)))
            return SHA if 'rev-parse' in args else ''
        def failed_tests(source, revision):
            self.assertEqual(source, self.run / 'source')
            self.assertEqual(revision, SHA)
            raise tf.UpdateError('project test failed')
        with self.assertRaises(tf.UpdateError):
            tf.prepare(self.run, '3000', execute, before_archive=failed_tests)
        self.assertFalse(any('archive' in args for args in calls))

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
        app = self.package()
        path = app / 'Info.plist'
        original = plistlib.loads(path.read_bytes())
        for key in ('NSHealthShareUsageDescription', 'NSHealthUpdateUsageDescription'):
            for value in (None, '', '   '):
                info = dict(original)
                if value is None: info.pop(key)
                else: info[key] = value
                path.write_bytes(plistlib.dumps(info))
                with self.subTest(key=key, value=value), self.assertRaises(tf.UpdateError):
                    tf.audit(app, SHA, '3000', signed=self.entitlements)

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
                    'com.apple.developer.healthkit.background-delivery'):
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
            if 'status' in args: return ' M project.yml'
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

if __name__ == '__main__': unittest.main()
