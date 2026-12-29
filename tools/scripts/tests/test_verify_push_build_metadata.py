"""The gate `make -C tools update` runs on each signed app before it installs it."""
import importlib.util
import plistlib
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

SCRIPT = Path(__file__).resolve().parents[1] / 'verify-push-build-metadata.py'
spec = importlib.util.spec_from_file_location('verify_push_build_metadata', SCRIPT)
verify = importlib.util.module_from_spec(spec)
spec.loader.exec_module(verify)

PHONE = 'uk.co.ollie.ironroad'
WATCH = PHONE + '.watch'


class HealthChecks(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.bundle = Path(temporary.name)

    def check(self, identifier, *, without=None, **changed):
        info = dict(verify.declared_info(identifier), CFBundleIdentifier=identifier, CFBundleVersion='3000', CFBundleShortVersionString='0.1.0',
                    IronroadAPSEnvironment='development', NSHealthShareUsageDescription='Reads outings.',
                    NSHealthUpdateUsageDescription='Changes nothing.')
        if identifier == WATCH:
            info.update(WKRunsIndependentlyOfCompanionApp=True, WKApplication=True,
                        WKCompanionAppBundleIdentifier=PHONE, UIDeviceFamily=[4])
        else:
            portrait, sides = 'UIInterfaceOrientationPortrait', ('UpsideDown', 'LandscapeLeft', 'LandscapeRight')
            info.update({'UIDeviceFamily': [1, 2],
                         'UISupportedInterfaceOrientations~iphone': [portrait],
                         'UISupportedInterfaceOrientations~ipad': [portrait, portrait + sides[0]]
                             + ['UIInterfaceOrientation' + side for side in sides[1:]]})
        entitlements = {'aps-environment': 'development', 'com.apple.developer.healthkit': True}
        info.update(changed)
        info.pop(without, None)
        entitlements.pop(without, None)
        (self.bundle / 'Info.plist').write_bytes(plistlib.dumps(info))
        with patch.object(verify, 'read_entitlements', return_value=entitlements):
            return verify.check_bundle(self.bundle, identifier, 'development')[1]

    def test_each_app_passes_with_health_and_fails_without_any_part_of_it(self):
        for identifier in (PHONE, WATCH):
            self.assertTrue(self.check(identifier)['passed'], identifier)
            for part in ('com.apple.developer.healthkit', 'NSHealthShareUsageDescription', 'NSHealthUpdateUsageDescription'):
                with self.subTest(identifier=identifier, part=part):
                    self.assertFalse(self.check(identifier, without=part)['passed'])

    def test_an_app_without_something_its_source_declares_is_refused_by_name(self):
        """On 29 December 2026 the iPhone gained two Bluetooth modes, and nobody had a baseline that knew them."""
        self.assertLessEqual({'bluetooth-central', 'bluetooth-peripheral'}, set(verify.declared_info(PHONE)['UIBackgroundModes']))
        for identifier, key, value in ((PHONE, 'UIBackgroundModes', ['remote-notification', 'location']),
                                       (PHONE, 'NSBluetoothAlwaysUsageDescription', 'Older words.'),
                                       (WATCH, 'WKBackgroundModes', [])):
            with self.subTest(identifier=identifier, key=key):
                result = self.check(identifier, **{key: value})
                self.assertEqual((result['passed'], result['notAsDeclared']), (False, [key]))


if __name__ == '__main__':
    unittest.main()
