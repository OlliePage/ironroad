"""Updater boundaries: real Git isolation, product identity and partial installs."""

from argparse import Namespace
from contextlib import redirect_stdout
from datetime import datetime, timedelta
import importlib.util
import io
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch
import uuid


sys.path.insert(0, str(Path(__file__).parents[1]))
SPEC = importlib.util.spec_from_file_location("update_apps", Path(__file__).parents[1] / "update_apps.py")
up = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(up)
REVISION = "a" * 40


def device(platform, identifier):
    return {"identifier": identifier,
            "hardwareProperties": {"platform": platform, "reality": "physical", "udid": identifier + "-udid"},
            "connectionProperties": {"pairingState": "paired", "tunnelState": "disconnected"},
            "deviceProperties": {"developerModeStatus": "enabled", "name": identifier + " name"}}


class UpdateTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.directory = self.root / "state"
        self.run_directory = self.directory / "runs" / "test"
        self.run_directory.mkdir(parents=True)
        log = self.root / "app/sources/Shared/releases.json"
        log.parent.mkdir(parents=True)
        log.write_text('{"releases": [{"date": "2026-12-29", "label": "Version 60", "notes": ["x"]}]}')
        self.output = io.StringIO()
        self.capture = redirect_stdout(self.output)
        self.capture.__enter__()
        self.addCleanup(self.capture.__exit__, None, None, None)

    def updater(self, real_notices=False, real_locks=False, **kwargs):
        status = {"phase": "starting", "revision": REVISION, "log": str(self.run_directory / "update.log"), "devices": {
            platform: {"state": "pending"} for platform in up.BUNDLES}}
        updater = up.Updater(self.directory, self.run_directory, status, root=self.root, **kwargs)
        if not real_notices:
            updater.send_notice = Mock(return_value="update notice accepted by Apple")
        if not real_locks:
            # Lock state unknown: no unlock wait, no extra device queries.
            updater.locked = Mock(return_value=None)
        return updater

    def test_status_finds_relocated_run_without_changing_historical_bytes(self):
        original = self.root / "original checkout" / self.directory.name
        run = original / "runs" / "retained-run"
        run.mkdir(parents=True)
        recorded = run / "update.log"
        recorded.write_text("retained log\n")
        status = {"phase": "complete", "log": str(recorded), "devices": {}}
        up.atomic_json(original / "status.json", status)
        up.atomic_json(run / "receipt.json", status)
        preserved = {str(path.relative_to(original)): path.read_bytes()
                     for path in [original / "status.json", run / "receipt.json", recorded]}
        relocated = self.root / "relocated checkout" / self.directory.name
        relocated.parent.mkdir()
        shutil.move(original, relocated)
        up.show_status(relocated)
        self.assertIn(f"Log: {relocated / 'runs/retained-run/update.log'}\n", self.output.getvalue())
        self.assertNotIn(str(recorded), self.output.getvalue())
        self.assertEqual(up.read_status(relocated), status)
        self.assertEqual({name: (relocated / name).read_bytes() for name in preserved}, preserved)

    def test_status_does_not_substitute_unrelated_or_missing_run_logs(self):
        candidate = self.run_directory / "update.log"
        recorded = self.root / "unavailable checkout" / self.directory.name / "runs/test/update.log"
        status = {"phase": "complete", "log": str(recorded)}
        candidate.write_text("a different run\n")
        receipt = self.run_directory / "receipt.json"
        for name, content in [("unrelated", json.dumps({"log": str(candidate)})),
                              ("corrupt", "not JSON"), ("wrong shape", "[]")]:
            with self.subTest(name=name):
                receipt.write_text(content)
                self.assertEqual(up.status_log_path(self.directory, status), recorded)
        receipt.unlink()
        self.assertEqual(up.status_log_path(self.directory, status), recorded)
        up.atomic_json(receipt, status)
        candidate.unlink()
        self.assertEqual(up.status_log_path(self.directory, status), recorded)
        up.atomic_json(self.directory / "status.json", status)
        up.show_status(self.directory)
        self.assertIn(f"Log: {recorded} (not found)", self.output.getvalue())

    def test_status_keeps_an_existing_recorded_log_or_nonstandard_path(self):
        existing = self.root / "custom.log"
        existing.write_text("existing log\n")
        self.assertEqual(up.status_log_path(self.directory, {"log": str(existing)}), existing)
        unrelated = self.root / "unavailable" / "test" / "update.log"
        self.assertEqual(up.status_log_path(self.directory, {"log": str(unrelated)}), unrelated)

    def products(self):
        phone = self.root / "Ironroad.app"
        bundles = {
            phone: up.BUNDLES["iOS"], phone / "Watch/Ironroad.app": up.BUNDLES["watchOS"],
            phone / "PlugIns/IronroadSkillsWidget.appex": "uk.co.ollie.ironroad.skillswidget",
            phone / "PlugIns/IronroadNotificationService.appex": "uk.co.ollie.ironroad.notification-service",
            phone / "PlugIns/IronroadNotificationContent.appex": "uk.co.ollie.ironroad.notification-content",
            phone / "Watch/Ironroad.app/PlugIns/IronroadComplications.appex": "uk.co.ollie.ironroad.watch.complications"}
        for path, identifier in bundles.items():
            path.mkdir(parents=True)
            (path / "Info.plist").write_bytes(plistlib.dumps({"CFBundleIdentifier": identifier,
                "CFBundleShortVersionString": "0.1.0", "CFBundleVersion": "100",
                "IronroadSourceRevision": REVISION}))
        return phone

    def test_selects_physical_paired_device_even_before_tunnel_opens(self):
        phone = device("iOS", "phone")
        simulator = device("iOS", "sim")
        simulator["hardwareProperties"]["reality"] = "simulated"
        self.assertEqual(up.select_device([simulator, phone, device("watchOS", "watch")], "iOS"), "phone")

    def test_a_paired_ipad_is_updated_only_when_it_is_named(self):
        phone, pad = device("iOS", "phone"), device("iOS", "pad")
        phone["hardwareProperties"]["deviceType"] = "iPhone"
        pad["hardwareProperties"]["deviceType"] = "iPad"
        self.assertEqual(up.select_device([pad, phone], "iOS"), "phone")
        self.assertEqual(up.select_device([pad, phone], "iOS", "pad name"), "pad")

    def test_ambiguous_devices_require_selection_and_developer_mode(self):
        phones = [device("iOS", "one"), device("iOS", "two")]
        with self.assertRaisesRegex(up.UpdateError, "found 2"):
            up.select_device(phones, "iOS")
        self.assertEqual(up.select_device(phones, "iOS", "two name"), "two")
        phones[1]["deviceProperties"]["developerModeStatus"] = "disabled"
        with self.assertRaisesRegex(up.UpdateError, "Developer Mode"):
            up.select_device(phones, "iOS", "two-udid")

    def test_installed_version_does_not_accept_another_app(self):
        self.assertIsNone(up.installed_version({"apps": [{"bundleIdentifier": "other", "bundleVersion": "100"}]},
                                              up.BUNDLES["iOS"]))
        with self.assertRaises(up.UpdateError):
            up.installed_version({"apps": [{"bundleIdentifier": up.BUNDLES["iOS"], "bundleVersion": 100}]},
                                 up.BUNDLES["iOS"])

    def test_audit_accepts_normal_matching_phone_watch_and_extensions(self):
        phone = self.products()
        products, version = up.audit_products(phone, REVISION, "100")
        self.assertEqual(products["watchOS"], phone / "Watch/Ironroad.app")
        self.assertEqual(version, "0.1.0")

    def test_watch_only_audit_requires_its_extension_but_no_phone(self):
        watch = self.products() / "Watch/Ironroad.app"
        products, version = up.audit_products(watch, REVISION, "100", watch_only=True)
        self.assertEqual(products, {"watchOS": watch})
        self.assertEqual(version, "0.1.0")
        (watch / "PlugIns/IronroadComplications.appex/Info.plist").unlink()
        with self.assertRaisesRegex(up.UpdateError, "Missing bundled app or extension"):
            up.audit_products(watch, REVISION, "100", watch_only=True)

    def profile(self, bundle):
        platform = "watchOS" if "/Watch/" in str(bundle) else "iOS"
        return {"ProvisionedDevices": [platform + "-udid"], "UUID": "profile-id", "Name": "Test profile",
                "ExpirationDate": datetime.now() + timedelta(days=30)}

    def test_profile_checks_map_extensions_to_their_own_device(self):
        phone = self.products()
        products, _ = up.audit_products(phone, REVISION, "100")
        evidence = up.audit_device_profiles(products, {platform: platform + "-udid" for platform in up.BUNDLES}, self.profile)
        self.assertEqual(len(evidence), 6)
        self.assertTrue(all(row["deviceIncluded"] for row in evidence))
        self.assertNotIn("udid", json.dumps(evidence))
        reader = Mock(side_effect=self.profile)
        self.assertEqual(len(up.audit_device_profiles(products, {"iOS": "iOS-udid"}, reader)), 4)
        self.assertFalse(any("/Watch/" in str(call.args[0]) for call in reader.call_args_list))

    def test_missing_or_expired_profile_fails_closed(self):
        watch = self.products() / "Watch/Ironroad.app"
        for profile in ({}, {"ExpirationDate": datetime.now() - timedelta(days=1)},
                        {"ExpirationDate": datetime.now() + timedelta(days=1), "ProvisionedDevices": []},
                        {"ExpirationDate": datetime.now() + timedelta(days=1), "ProvisionedDevices": None}):
            with self.subTest(profile=profile), self.assertRaises(up.UpdateError):
                up.audit_device_profiles({"watchOS": watch}, {"watchOS": "watchOS-udid"}, lambda _: profile)

    def exercise_run(self, only, bad_complication=False, enforce_late_device_contact=False):
        calls = []
        def execute(arguments, **kwargs):
            words = [str(argument) for argument in arguments]
            calls.append(words)
            if "--is-shallow-repository" in words:
                return "false"
            if "rev-parse" in words:
                return REVISION
            if "rev-list" in words:
                return "100"
            return ""
        phone = self.products()
        products, version = up.audit_products(phone, REVISION, "100")
        updater = self.updater(execute=execute)
        platforms = {"phone": ["iOS"], "watch": ["watchOS"], None: list(up.BUNDLES)}[only]
        actions = []
        def result(arguments, name):
            actions.append((arguments, name))
            if name == "devices":
                # No other device exists: selecting it would fail.
                return {"devices": [device(platform, platform) for platform in platforms]}
            return {}
        def profile(bundle):
            result = self.profile(bundle)
            if bad_complication and bundle.name == "IronroadComplications.appex":
                result["ProvisionedDevices"] = ["iOS-udid"]
            return result
        reads = []
        def installed(platform, identifier, name, **kwargs):
            if enforce_late_device_contact:
                self.assertTrue(any(call[0] == "xcodebuild" for call in calls))
                self.assertTrue(any("verify-push-build-metadata.py" in word for call in calls for word in call))
                self.assertIn("provisioning", updater.status)
            reads.append((platform, identifier, name))
            return {"version": "0.1.0", "build": "1" if name.endswith("-before") else "100"}
        if enforce_late_device_contact:
            def locked(platform, identifier, name):
                self.assertTrue(any(call[0] == "xcodebuild" for call in calls))
                self.assertIn("provisioning", updater.status)
                return False
            updater.locked = Mock(side_effect=locked)
        args = Namespace(revision=None, phone=None, watch=None, only=only, check=False, build_only=False)
        with patch.object(up, "Updater", return_value=updater), \
                patch.object(updater, "prepare_checkout", return_value=self.root), \
                patch.object(updater, "device_result", side_effect=result), \
                patch.object(updater, "installed", side_effect=installed), \
                patch.object(up, "audit_products", return_value=(products, version)), \
                patch.object(up, "read_profile", side_effect=profile):
            outcome = up.foreground(self.directory, self.run_directory, updater.status, args)
        return updater, calls, actions, reads, outcome

    def test_build_keeps_devices_locked_until_audited_install_stage(self):
        updater, calls, actions, reads, outcome = self.exercise_run(
            "phone", enforce_late_device_contact=True)
        self.assertEqual(outcome, 0)
        build = next(call for call in calls if call[0] == "xcodebuild")
        self.assertIn("generic/platform=iOS", build)
        self.assertFalse(any("id=" in word for word in build))
        self.assertIn("Devices can stay locked while the apps build", self.output.getvalue())

    def test_each_selected_device_builds_queries_installs_and_notifies_without_the_other(self):
        for only, platform, scheme in (("phone", "iOS", "Ironroad"), ("watch", "watchOS", "IronroadWatch")):
            with self.subTest(only=only):
                # Each run gets fresh product fixtures.
                if only == "watch":
                    import shutil
                    shutil.rmtree(self.root / "Ironroad.app")
                updater, calls, actions, reads, outcome = self.exercise_run(only)
                self.assertEqual(outcome, 0)
                self.assertEqual(set(updater.status["devices"]), {platform})
                builds = [call for call in calls if call[0] == "xcodebuild"]
                self.assertEqual(len(builds), 1)
                self.assertEqual(builds[0][builds[0].index("-scheme") + 1], scheme)
                self.assertIn(f"generic/platform={platform}", builds[0])
                self.assertFalse(any("id=" in word for word in builds[0]))
                self.assertEqual([name for _, name in actions], ["devices", platform + "-install"])
                self.assertEqual([read[0] for read in reads], [platform, platform])
                updater.send_notice.assert_called_once_with(platform, platform, "0.1.0", "100")

    def test_bad_complication_profile_prevents_both_installs_and_notices(self):
        updater, calls, actions, reads, outcome = self.exercise_run(None, bad_complication=True)
        self.assertEqual(outcome, 1)
        self.assertIn("uk.co.ollie.ironroad.watch.complications does not include", updater.status["error"])
        self.assertEqual([name for _, name in actions], ["devices"])
        self.assertEqual(reads, [])
        updater.send_notice.assert_not_called()
        builds = [call for call in calls if call[0] == "xcodebuild"]
        self.assertEqual(len(builds), 1)
        self.assertIn("Ironroad", builds[0])
        self.assertIn("generic/platform=iOS", builds[0])

    def test_check_only_queries_selected_device_without_build_or_install(self):
        updater = self.updater(execute=Mock(side_effect=["", REVISION, "false", "100"]))
        args = Namespace(revision=None, phone=None, watch=None, only="watch", check=True, build_only=False)
        with patch.object(updater, "device_result", return_value={"devices": [device("watchOS", "watchOS")]}) as action, \
                patch.object(updater, "installed", return_value={"version": "0.1.0", "build": "100"}) as installed:
            updater.run(args)
        self.assertEqual(action.call_count, 1)
        installed.assert_called_once_with("watchOS", "watchOS", "watchOS-check")
        self.assertEqual(updater.status["phase"], "checked")
        self.assertEqual(set(updater.status["devices"]), {"watchOS"})
        updater.send_notice.assert_not_called()

    def test_background_worker_preserves_device_selection_and_existing_name_selector(self):
        with patch.object(up, "state_directory", return_value=self.directory), patch.object(up.subprocess, "Popen") as child:
            self.assertEqual(up.main(["--background", "--only", "watch", "--watch", "My Watch"]), 0)
        arguments = child.call_args.args[0]
        self.assertEqual(arguments[arguments.index("--only") + 1], "watch")
        self.assertEqual(arguments[arguments.index("--watch") + 1], "My Watch")

    def test_make_selection_aliases_and_flags(self):
        makefile = Path(__file__).resolve().parents[3] / "tools/Makefile"
        for goals, flags in ((["update-local"], []), (["update-device"], []), (["update-watch"], ["--only", "watch"]),
                             (["update-phone"], ["--only", "phone"]),
                             (["update-local", "--", "--watch"], ["--only", "watch"]),
                             (["update-local-check", "--", "--phone"], ["--check", "--only", "phone"]),
                             (["update-background", "--", "--watch"], ["--background", "--only", "watch"])):
            with self.subTest(goals=goals):
                output = subprocess.check_output(["make", "-n", "-f", str(makefile), *goals], cwd=self.root, text=True)
                commands = [line.split(" && ")[1].split() for line in output.splitlines() if "tools/scripts/update_apps.py" in line]
                self.assertEqual(commands, [["python3", "tools/scripts/update_apps.py", *flags]])
        rejected = subprocess.run(["make", "-n", "-f", str(makefile), "update", "--", "--phone", "--watch"],
                                  cwd=self.root, capture_output=True, text=True)
        self.assertNotEqual(rejected.returncode, 0)
        self.assertIn("Select either phone or watch", rejected.stderr)

    def test_audit_rejects_stale_watch_and_extension_versions(self):
        phone = self.products()
        for relative, key, value in (("Watch/Ironroad.app", "IronroadSourceRevision", "local"),
                                     ("PlugIns/IronroadNotificationService.appex", "CFBundleVersion", "1"),
                                     ("PlugIns/IronroadNotificationContent.appex", "CFBundleShortVersionString", "0.0.1"),
                                     ("Watch/Ironroad.app/PlugIns/IronroadComplications.appex", "CFBundleVersion", "1")):
            with self.subTest(relative=relative):
                path = phone / relative / "Info.plist"
                original = path.read_bytes()
                info = plistlib.loads(original)
                info[key] = value
                path.write_bytes(plistlib.dumps(info))
                with self.assertRaises(up.UpdateError):
                    up.audit_products(phone, REVISION, "100")
                path.write_bytes(original)

    def test_audit_requires_the_embedded_watch_complications(self):
        phone = self.products()
        (phone / "Watch/Ironroad.app/PlugIns/IronroadComplications.appex/Info.plist").unlink()
        with self.assertRaisesRegex(up.UpdateError, "Missing bundled app or extension"):
            up.audit_products(phone, REVISION, "100")

    def test_audit_requires_the_skills_widget_under_its_placed_identity(self):
        # A build without the widget, or with it renamed, leaves every widget
        # already on the Home Screen as a blank card.
        phone = self.products()
        info = phone / "PlugIns/IronroadSkillsWidget.appex/Info.plist"
        original = info.read_bytes()
        renamed = plistlib.loads(original)
        renamed["CFBundleIdentifier"] = "uk.co.ollie.ironroad.widgets.skills"
        info.write_bytes(plistlib.dumps(renamed))
        with self.assertRaisesRegex(up.UpdateError, "Wrong identity"):
            up.audit_products(phone, REVISION, "100")
        info.unlink()
        with self.assertRaisesRegex(up.UpdateError, "Missing bundled app or extension: IronroadSkillsWidget"):
            up.audit_products(phone, REVISION, "100")

    def test_audit_rejects_test_hosts_and_bundled_credentials(self):
        phone = self.products()
        for name in ("Watch/Ironroad.app/Tests.xctest", "BundledWorlds.json"):
            with self.subTest(name=name):
                path = phone / name
                path.touch()
                with self.assertRaises(up.UpdateError):
                    up.audit_products(phone, REVISION, "100")
                path.unlink()

    def test_watch_failure_keeps_verified_phone_and_retry_only_installs_watch(self):
        updater = self.updater()
        # The iPhone verifies before the Watch here, which would otherwise
        # trigger the new iPhone-delivery wait (default 300s, real sleep).
        # This test is about the direct-install failure/retry path, not
        # delivery, so disable the wait.
        updater.delivery_timeout = 0
        devices = {"iOS": "phone", "watchOS": "watch"}
        products = {"iOS": "Phone.app", "watchOS": "Watch.app"}
        installed = {"iOS": {"version": "0.1.0", "build": "1"}, "watchOS": None}
        calls = []
        fail_watch = True

        def result(arguments, name):
            calls.append(name)
            if name.endswith("-install"):
                platform = name.removesuffix("-install")
                if platform == "watchOS" and fail_watch:
                    raise up.UpdateError("Watch is disconnected")
                installed[platform] = {"version": "0.1.0", "build": "100"}
            return {}

        with patch.object(updater, "installed", side_effect=lambda platform, *_, **kwargs: installed[platform]), \
                patch.object(updater, "device_result", side_effect=result):
            with self.assertRaisesRegex(up.UpdateError, "incomplete for watchOS"):
                updater.install_pair(devices, products, "0.1.0", "100")
            receipt = json.loads((self.run_directory / "receipt.json").read_text())
            self.assertEqual(receipt["devices"]["iOS"]["state"], "installed and verified")
            self.assertEqual(receipt["devices"]["iOS"]["notice"], "update notice accepted by Apple")
            self.assertEqual(receipt["devices"]["watchOS"]["state"], "not verified")
            fail_watch = False
            calls.clear()
            updater.status["devices"] = {platform: {"state": "pending"} for platform in devices}
            updater.install_pair(devices, products, "0.1.0", "100")
        self.assertNotIn("iOS-install", calls)
        self.assertIn("watchOS-install", calls)
        self.assertFalse(any("launch" in call for call in calls))

    def test_delivery_reports_last_observation_without_claiming_delivery_failed(self):
        updater = self.updater()
        elapsed = [0]
        updater.clock = lambda: elapsed[0]
        updater.sleep = lambda seconds: elapsed.__setitem__(0, elapsed[0] + seconds)
        updater.delivery_timeout = 60
        readings = [{"version": "0.1.0", "build": "3505"},
                    up.UpdateError("tunnel timeout"), up.UpdateError("No route to host")]
        with patch.object(updater, "installed", side_effect=readings):
            result = updater._wait_for_watch_delivery("watch", {"version": "0.1.0", "build": "3508"})
        self.assertIsNone(result)
        output = self.output.getvalue()
        self.assertIn("3505", output)
        self.assertIn("verification unavailable", output)
        self.assertNotIn("has not delivered", output)
        receipt = json.loads((self.run_directory / "receipt.json").read_text())
        watch = receipt["devices"]["watchOS"]
        self.assertEqual(watch["lastObservedVersion"], {"version": "0.1.0", "build": "3505"})
        self.assertEqual(watch["deliveryChecksUnavailable"], 2)
        self.assertNotIn(watch["state"], up.INSTALLED_STATES)

    def test_delivery_check_failure_keeps_detail_in_log_and_raises(self):
        # Exercise the real installed -> device_result -> command path, replacing
        # only Apple's executable with a local failing process.
        terminal, log = io.StringIO(), io.StringIO()
        def execute(arguments, **kwargs):
            return up.command([sys.executable, "-c",
                               "import sys; print('No route to host'); sys.exit(7)"],
                              cwd=self.root, **kwargs)
        updater = self.updater(execute=execute)
        with redirect_stdout(up.RunOutput(terminal, log)):
            with self.assertRaises(up.UpdateError):
                updater.installed("watchOS", "watch", "poll", retryable=True)
        self.assertNotIn("[ERROR]", terminal.getvalue())
        self.assertNotIn("No route to host", terminal.getvalue())
        self.assertIn("No route to host", log.getvalue())
        self.assertIn("exit 7", log.getvalue())

    def test_mismatched_watch_readback_reports_latest_observed_version(self):
        updater = self.updater()
        updater.delivery_timeout = 0
        with patch.object(updater, "installed", side_effect=[
                {"version": "0.1.0", "build": "3505"},
                {"version": "0.1.0", "build": "3507"}]), \
                patch.object(updater, "device_result", return_value={}):
            with self.assertRaises(up.UpdateError):
                updater.install_pair({"watchOS": "watch"}, {"watchOS": "Watch.app"}, "0.1.0", "3508")
        up.show_device_results(updater.status)
        self.assertIn("Last confirmed version: 0.1.0 (3507)", self.output.getvalue())
        self.assertIn("Xcode", self.output.getvalue())
        self.assertEqual(updater.status["devices"]["watchOS"]["state"], "not verified")

    def test_recovered_delivery_is_verified_without_stale_uncertainty_in_summary(self):
        updater = self.updater()
        elapsed = [0]
        updater.clock = lambda: elapsed[0]
        updater.sleep = lambda seconds: elapsed.__setitem__(0, elapsed[0] + seconds)
        target = {"version": "0.1.0", "build": "3508"}
        readings = [target, target, {"version": "0.1.0", "build": "3505"},
                    up.UpdateError("tunnel timeout"), target]
        with patch.object(updater, "installed", side_effect=readings):
            updater.install_pair({"iOS": "phone", "watchOS": "watch"},
                                 {"iOS": "Phone.app", "watchOS": "Watch.app"}, "0.1.0", "3508")
        self.output.seek(0)
        self.output.truncate()
        up.show_device_results(updater.status)
        self.assertIn("Apple Watch: installed and verified", self.output.getvalue())
        self.assertNotIn("unverified", self.output.getvalue())
        self.assertNotIn("3505", self.output.getvalue())

    def test_retryable_timeout_is_logged_and_delivery_polling_continues(self):
        updater = self.updater()
        elapsed = [0]
        updater.clock = lambda: elapsed[0]
        updater.sleep = lambda seconds: elapsed.__setitem__(0, elapsed[0] + seconds)
        updater.delivery_timeout = 40
        terminal, log = io.StringIO(), io.StringIO()
        with patch.object(up.subprocess, "Popen", side_effect=subprocess.TimeoutExpired("devicectl", 60)), \
                redirect_stdout(up.RunOutput(terminal, log)):
            result = updater._wait_for_watch_delivery("watch", {"version": "0.1.0", "build": "3508"})
        self.assertIsNone(result)
        self.assertEqual(updater.status["devices"]["watchOS"]["deliveryChecksUnavailable"], 2)
        self.assertIn("timed out", log.getvalue())
        self.assertNotIn("[ERROR]", terminal.getvalue())
        self.assertIn("verification unavailable", terminal.getvalue())

    def test_delivery_unlisted_app_is_not_reported_as_missing(self):
        updater = self.updater()
        elapsed = [0]
        updater.clock = lambda: elapsed[0]
        updater.sleep = lambda seconds: elapsed.__setitem__(0, elapsed[0] + seconds)
        updater.delivery_timeout = 20
        with patch.object(updater, "installed", return_value=None):
            self.assertIsNone(updater._wait_for_watch_delivery(
                "watch", {"version": "0.1.0", "build": "3508"}))
        self.assertIn("did not return an Ironroad version", self.output.getvalue())
        self.assertNotIn("not installed", self.output.getvalue())

    def test_paired_update_watch_delivered_by_iphone_skips_direct_install(self):
        updater = self.updater()
        devices = {"iOS": "phone", "watchOS": "watch"}
        products = {"iOS": "Phone.app", "watchOS": "Watch.app"}
        target = {"version": "0.1.0", "build": "100"}
        updater.clock = Mock(side_effect=[0, 1, 2, 3, 4, 5, 6, 7])

        def installed(platform, identifier, name, **kwargs):
            if platform == "iOS":
                return target
            if name == "watchOS-before":
                return {"version": "0.1.0", "build": "1"}
            if name == "watchOS-delivery-1":
                return {"version": "0.1.0", "build": "1"}
            if name == "watchOS-delivery-2":
                return target
            raise AssertionError(f"unexpected installed() call: {name}")

        device_result = Mock(return_value={})
        with patch.object(updater, "installed", side_effect=installed), \
                patch.object(updater, "device_result", device_result), \
                patch.object(updater, "sleep") as sleep:
            updater.install_pair(devices, products, "0.1.0", "100")
        device_result.assert_not_called()
        self.assertEqual(updater.status["devices"]["watchOS"]["state"], "installed and verified")
        self.assertEqual(updater.status["devices"]["watchOS"]["route"], "delivered by iPhone")
        sleep.assert_called_once_with(20)
        updater.send_notice.assert_any_call("watchOS", "watch", "0.1.0", "100")
        self.assertIn("waiting up to 5 min", self.output.getvalue())
        self.assertIn("Apple Watch: installed and verified — 0.1.0 (100), delivered by iPhone", self.output.getvalue())

    def test_paired_update_watch_delivery_timeout_falls_back_to_direct_install(self):
        updater = self.updater()
        devices = {"iOS": "phone", "watchOS": "watch"}
        products = {"iOS": "Phone.app", "watchOS": "Watch.app"}
        target = {"version": "0.1.0", "build": "100"}
        sleeps = []
        updater.sleep = sleeps.append
        updater.clock = Mock(side_effect=[0, 10, 200, 300])

        def installed(platform, identifier, name, **kwargs):
            if platform == "iOS":
                return target
            if name == "watchOS-before":
                return {"version": "0.1.0", "build": "1"}
            if name == "watchOS-after":
                return target
            if name.startswith("watchOS-delivery-"):
                if name == "watchOS-delivery-1":
                    raise up.UpdateError("tunnel timeout")
                return {"version": "0.1.0", "build": "1"}
            raise AssertionError(f"unexpected installed() call: {name}")

        device_result_calls = []

        def device_result(arguments, name):
            device_result_calls.append(name)
            return {}

        with patch.object(updater, "installed", side_effect=installed), \
                patch.object(updater, "device_result", side_effect=device_result):
            updater.install_pair(devices, products, "0.1.0", "100")
        self.assertEqual(device_result_calls, ["watchOS-install"])
        self.assertEqual(updater.status["devices"]["watchOS"]["state"], "installed and verified")
        self.assertEqual(updater.status["devices"]["watchOS"]["route"], "direct install")
        self.assertEqual(sleeps, [20, 20])
        self.assertIn("Apple Watch: delivery not confirmed; trying direct installation…", self.output.getvalue())

    def test_iphone_install_failure_skips_watch_delivery_wait(self):
        updater = self.updater()
        devices = {"iOS": "phone", "watchOS": "watch"}
        products = {"iOS": "Phone.app", "watchOS": "Watch.app"}
        target = {"version": "0.1.0", "build": "100"}
        updater.clock = Mock(side_effect=AssertionError("clock must not be used"))
        updater.sleep = Mock(side_effect=AssertionError("sleep must not be used"))

        def installed(platform, identifier, name, **kwargs):
            if platform == "iOS":
                return {"version": "0.1.0", "build": "1"}
            if name == "watchOS-before":
                return None
            if name == "watchOS-after":
                return target
            raise AssertionError(f"unexpected installed() call: {name}")

        def device_result(arguments, name):
            if name == "iOS-install":
                raise up.UpdateError("iPhone disconnected")
            return {}

        with patch.object(updater, "installed", side_effect=installed), \
                patch.object(updater, "device_result", side_effect=device_result):
            with self.assertRaisesRegex(up.UpdateError, "incomplete for iOS"):
                updater.install_pair(devices, products, "0.1.0", "100")
        self.assertEqual(updater.status["devices"]["iOS"]["state"], "not verified")
        self.assertEqual(updater.status["devices"]["watchOS"]["state"], "installed and verified")
        self.assertEqual(updater.status["devices"]["watchOS"]["route"], "direct install")

    def test_watch_only_never_waits_for_iphone_delivery(self):
        updater = self.updater()
        updater.clock = Mock(side_effect=AssertionError("clock must not be used"))
        updater.sleep = Mock(side_effect=AssertionError("sleep must not be used"))
        with patch.object(updater, "installed", side_effect=[None, {"version": "0.1.0", "build": "100"}]), \
                patch.object(updater, "device_result", return_value={}) as action:
            updater.install_pair({"watchOS": "watch"}, {"watchOS": "Watch.app"}, "0.1.0", "100")
        action.assert_called_once_with(["device", "install", "app", "--device", "watch", "Watch.app"], "watchOS-install")
        self.assertEqual(updater.status["devices"]["watchOS"]["route"], "direct install")

    def test_force_reinstall_never_waits_for_iphone_delivery(self):
        updater = self.updater()
        devices = {"iOS": "phone", "watchOS": "watch"}
        products = {"iOS": "Phone.app", "watchOS": "Watch.app"}
        target = {"version": "0.1.0", "build": "100"}
        updater.clock = Mock(side_effect=AssertionError("clock must not be used"))
        updater.sleep = Mock(side_effect=AssertionError("sleep must not be used"))
        with patch.object(updater, "installed", return_value=target), \
                patch.object(updater, "device_result", return_value={}) as action:
            updater.install_pair(devices, products, "0.1.0", "100", force=True)
        self.assertIn("watchOS-install", [call.args[1] for call in action.call_args_list])
        self.assertEqual(updater.status["devices"]["watchOS"]["route"], "direct install")

    def test_zero_delivery_wait_disables_waiting(self):
        updater = self.updater()
        updater.delivery_timeout = 0
        devices = {"iOS": "phone", "watchOS": "watch"}
        products = {"iOS": "Phone.app", "watchOS": "Watch.app"}
        target = {"version": "0.1.0", "build": "100"}
        updater.clock = Mock(side_effect=AssertionError("clock must not be used"))
        updater.sleep = Mock(side_effect=AssertionError("sleep must not be used"))

        def installed(platform, identifier, name, **kwargs):
            if platform == "iOS":
                return target
            if name == "watchOS-before":
                return None
            if name == "watchOS-after":
                return target
            raise AssertionError(f"unexpected installed() call: {name}")

        with patch.object(updater, "installed", side_effect=installed), \
                patch.object(updater, "device_result", return_value={}) as action:
            updater.install_pair(devices, products, "0.1.0", "100")
        self.assertIn("watchOS-install", [call.args[1] for call in action.call_args_list])
        self.assertEqual(updater.status["devices"]["watchOS"]["route"], "direct install")

    def test_failed_direct_watch_install_gives_iphone_one_more_delivery_chance(self):
        # command() only raises "xcrun failed with exit 1; see the run log." —
        # the device's reason (e.g. a coordinated install already underway)
        # never reaches the exception, so the retry must not depend on it.
        target = {"version": "0.1.0", "build": "100"}
        for second_wait_matches in (True, False):
            with self.subTest(second_wait_matches=second_wait_matches):
                updater = self.updater()
                devices = {"iOS": "phone", "watchOS": "watch"}
                products = {"iOS": "Phone.app", "watchOS": "Watch.app"}
                now = [0]
                updater.clock = lambda: now[0]
                updater.sleep = Mock(side_effect=lambda seconds: now.__setitem__(0, now[0] + seconds))
                install_failed = []

                def installed(platform, identifier, name, **kwargs):
                    if platform == "iOS":
                        return target
                    if name == "watchOS-before":
                        return {"version": "0.1.0", "build": "1"}
                    if name.startswith("watchOS-delivery-"):
                        if install_failed and second_wait_matches:
                            return target
                        return {"version": "0.1.0", "build": "1"}
                    raise AssertionError(f"unexpected installed() call: {name}")

                def device_result(arguments, name):
                    if name == "watchOS-install":
                        install_failed.append(name)
                        raise up.UpdateError("xcrun failed with exit 1; see the run log.")
                    raise AssertionError(f"unexpected device command: {name}")

                with patch.object(updater, "installed", side_effect=installed), \
                        patch.object(updater, "device_result", side_effect=device_result):
                    if second_wait_matches:
                        updater.install_pair(devices, products, "0.1.0", "100")
                        self.assertEqual(updater.status["devices"]["watchOS"]["state"], "installed and verified")
                        self.assertEqual(updater.status["devices"]["watchOS"]["route"], "delivered by iPhone")
                    else:
                        with self.assertRaisesRegex(up.UpdateError, "incomplete for watchOS"):
                            updater.install_pair(devices, products, "0.1.0", "100")
                        self.assertEqual(updater.status["devices"]["watchOS"]["state"], "not verified")
                        self.assertIn("xcrun failed", updater.status["devices"]["watchOS"]["error"])
                self.assertEqual(install_failed, ["watchOS-install"])  # Never retries the install itself.

    def test_failed_direct_watch_install_without_verified_iphone_fails_immediately(self):
        updater = self.updater()
        updater.sleep = Mock()
        with patch.object(updater, "installed", return_value=None) as read, \
                patch.object(updater, "device_result", side_effect=up.UpdateError("xcrun failed with exit 1; see the run log.")):
            with self.assertRaises(up.UpdateError):
                updater.install_pair({"watchOS": "watch"}, {"watchOS": "Watch.app"}, "0.1.0", "100")
        self.assertFalse(any(call.args[-1].startswith("watchOS-delivery-") for call in read.call_args_list))
        updater.sleep.assert_not_called()

    def test_watch_delivery_wait_flag_parses_with_zero_disabling_it(self):
        with patch.object(up, "state_directory", return_value=self.directory), \
                patch.object(up, "Updater") as updater_cls:
            instance = updater_cls.return_value
            instance.run.side_effect = lambda args: setattr(instance, "seen_args", args)
            up.main(["--watch-delivery-wait", "0"])
        seen = instance.run.call_args.args[0]
        self.assertEqual(seen.watch_delivery_wait, 0)

    def test_watch_delivery_wait_default_not_forwarded_to_background_child(self):
        with patch.object(up, "state_directory", return_value=self.directory), patch.object(up.subprocess, "Popen") as child:
            self.assertEqual(up.main(["--background"]), 0)
        arguments = child.call_args.args[0]
        self.assertNotIn("--watch-delivery-wait", arguments)

    def test_watch_delivery_wait_nondefault_forwarded_to_background_child(self):
        with patch.object(up, "state_directory", return_value=self.directory), patch.object(up.subprocess, "Popen") as child:
            self.assertEqual(up.main(["--background", "--watch-delivery-wait", "0"]), 0)
        arguments = child.call_args.args[0]
        self.assertEqual(arguments[arguments.index("--watch-delivery-wait") + 1], "0")

    def test_run_sets_delivery_timeout_from_args_with_fallback_default(self):
        updater = self.updater(execute=Mock(side_effect=["", REVISION, "false", "100"]))
        args = Namespace(revision=None, phone=None, watch=None, only="watch", check=True, build_only=False)
        with patch.object(updater, "device_result", return_value={"devices": [device("watchOS", "watchOS")]}), \
                patch.object(updater, "installed", return_value={"version": "0.1.0", "build": "100"}):
            updater.run(args)
        self.assertEqual(updater.delivery_timeout, 300)

    def test_failed_notice_retains_installed_version_and_never_launches(self):
        updater = self.updater()
        with patch.object(updater, "installed", return_value={"version": "0.1.0", "build": "100"}), \
                patch.object(updater, "send_notice", side_effect=up.PushError("APNs unavailable")), \
                patch.object(updater, "device_result") as action, self.assertLogs(up.logger, level="ERROR") as logs:
            with self.assertRaises(up.UpdateError):
                updater.install_pair({"iOS": "phone"}, {"iOS": "Phone.app"}, "0.1.0", "100")
        self.assertFalse(action.called)
        self.assertEqual(updater.status["devices"]["iOS"]["state"], "installed and verified")
        state = json.loads((self.run_directory / "receipt.json").read_text())["devices"]["iOS"]
        self.assertEqual(state.get("noticeError"), "APNs unavailable")
        self.assertNotIn("error", state)
        self.assertIn("notification failed", "\n".join(logs.output))
        self.assertNotIn("ERROR:update_apps:iPhone: installed and verified", "\n".join(logs.output))
        up.show_device_results(updater.status)
        self.assertIn("Notification failed: APNs unavailable", self.output.getvalue())

    def test_bad_readback_is_not_reported_as_installed(self):
        updater = self.updater()
        with patch.object(updater, "installed", return_value={"version": "0.1.0", "build": "1"}), \
                patch.object(updater, "device_result", return_value={}) as action:
            with self.assertRaises(up.UpdateError):
                updater.install_pair({"iOS": "phone"}, {"iOS": "Phone.app"}, "0.1.0", "100")
        self.assertEqual(updater.status["devices"]["iOS"]["state"], "not verified")
        self.assertEqual(action.call_count, 1)
        updater.send_notice.assert_not_called()  # No acknowledgement of a stale product.

    def test_failed_before_query_does_not_prevent_install_and_post_read_is_required(self):
        for verification in ({"version": "0.1.0", "build": "100"}, up.UpdateError("offline")):
            with self.subTest(verification=verification):
                updater = self.updater()
                with patch.object(updater, "installed", side_effect=[up.UpdateError("offline"), verification, verification]), \
                        patch.object(updater, "device_result", return_value={}) as action:
                    if isinstance(verification, Exception):
                        with self.assertRaises(up.UpdateError):
                            updater.install_pair({"watchOS": "watch"}, {"watchOS": "Watch.app"}, "0.1.0", "100")
                        self.assertEqual(updater.status["devices"]["watchOS"]["state"], "not verified")
                        updater.send_notice.assert_not_called()
                    else:
                        updater.install_pair({"watchOS": "watch"}, {"watchOS": "Watch.app"}, "0.1.0", "100")
                        self.assertEqual(updater.status["devices"]["watchOS"]["state"], "installed and verified")
                        updater.send_notice.assert_called_once()
                action.assert_called_once_with(["device", "install", "app", "--device", "watch", "Watch.app"], "watchOS-install")

    def test_interrupted_post_read_retries_verification_without_reinstalling(self):
        updater = self.updater()
        with patch.object(updater, "installed", side_effect=[None, up.UpdateError("stream interrupted"),
                          {"version": "0.1.0", "build": "100"}]) as read, \
                patch.object(updater, "device_result", return_value={}) as action:
            updater.install_pair({"watchOS": "watch"}, {"watchOS": "Watch.app"}, "0.1.0", "100")
        self.assertEqual(action.call_count, 1)
        self.assertEqual(read.call_count, 3)
        self.assertEqual(read.call_args.args[-1], "watchOS-after-retry")
        updater.send_notice.assert_called_once()

    def install_record(self, bundle=up.BUNDLES["iOS"], location="file:///private/var/containers/Bundle/Application/B9D1/Ironroad.app/"):
        # Shape of devicectl 518.33's `device install app` JSON result, 27 Sep 2026.
        return {"deviceIdentifier": "phone", "installedApplications": [
            {"bundleID": bundle, "installationURL": location, "databaseSequenceNumber": 5116,
             "databaseUUID": "93FF", "launchServicesIdentifier": "unknown", "options": {}}]}

    def empty_listing_updater(self, record, all_apps=(), lock=(True,)):
        """The iPhone installs but lists no apps, as on the M5 Mac from 22 Sep 2026."""
        updater = self.updater(real_locks=True)
        names = []
        locks = iter(lock)

        def result(arguments, name):
            names.append(name)
            if "install" in arguments:
                return record
            if "lockState" in arguments:
                return {"passcodeRequired": next(locks)}
            if "--include-all-apps" in arguments:
                return {"apps": list(all_apps)}
            return {"apps": []}
        updater.unlock_timeout = 0
        return updater, names, result

    def test_empty_listing_after_install_is_confirmed_from_install_record_not_called_a_mismatch(self):
        phone = self.products()
        updater, names, result = self.empty_listing_updater(self.install_record(), lock=(True, True))
        with patch.object(updater, "device_result", side_effect=result):
            updater.install_pair({"iOS": "phone"}, {"iOS": phone}, "0.1.0", "100")
        state = updater.status["devices"]["iOS"]
        self.assertEqual(state["state"], up.READBACK_UNAVAILABLE)
        self.assertEqual((state["version"], state["build"]), ("0.1.0", "100"))
        self.assertIn("listed no apps at all", state["readback"])
        self.assertIn("(it was locked)", state["readback"])
        self.assertIn("B9D1/Ironroad.app", state["readback"])
        self.assertIn("iOS-install", names)
        updater.send_notice.assert_called_once_with("iOS", "phone", "0.1.0", "100")
        self.assertNotIn("did not match", self.output.getvalue())

    def test_twice_interrupted_read_back_falls_back_to_the_install_record(self):
        phone = self.products()
        updater, names, result = self.empty_listing_updater(self.install_record(), lock=(False, False))
        with patch.object(updater, "device_result", side_effect=result), \
                patch.object(updater, "installed", side_effect=[None, up.UpdateError("tunnel dropped"),
                                                                up.UpdateError("tunnel dropped")]):
            updater.install_pair({"iOS": "phone"}, {"iOS": phone}, "0.1.0", "100")
        self.assertEqual(updater.status["devices"]["iOS"]["state"], up.READBACK_UNAVAILABLE)
        self.assertEqual(names.count("iOS-install"), 1)

    def test_install_record_must_name_the_built_app_and_build(self):
        cases = {
            "another app": (self.install_record(bundle="uk.co.other"), "100"),
            "no location": (self.install_record(location=None), "100"),
            "another product": (self.install_record(location="file:///private/var/Other.app/"), "100"),
            "built product is another build": (self.install_record(), "101"),
        }
        for case, (record, build_number) in cases.items():
            with self.subTest(case=case):
                shutil.rmtree(self.root / "Ironroad.app", ignore_errors=True)
                phone = self.products()
                updater, _, result = self.empty_listing_updater(record, lock=(False, False))
                with patch.object(updater, "device_result", side_effect=result):
                    with self.assertRaises(up.UpdateError):
                        updater.install_pair({"iOS": "phone"}, {"iOS": phone}, "0.1.0", build_number)
                self.assertEqual(updater.status["devices"]["iOS"]["state"], "not verified")
                updater.send_notice.assert_not_called()

    def test_working_listing_without_the_app_is_not_excused_by_the_install_record(self):
        phone = self.products()
        updater, _, result = self.empty_listing_updater(
            self.install_record(), all_apps=[{"bundleIdentifier": "com.apple.mobilesafari"}], lock=(False,))
        with patch.object(updater, "device_result", side_effect=result):
            with self.assertRaises(up.UpdateError):
                updater.install_pair({"iOS": "phone"}, {"iOS": phone}, "0.1.0", "100")
        self.assertIn("lists its apps but not Ironroad", updater.status["devices"]["iOS"]["error"])
        updater.send_notice.assert_not_called()

    def test_already_current_empty_read_without_install_is_unconfirmed_not_mismatched(self):
        updater = self.updater()
        with patch.object(updater, "installed", side_effect=[{"version": "0.1.0", "build": "100"}, None, None]) as read, \
                patch.object(updater, "device_result") as action:
            with self.assertRaises(up.UpdateError):
                updater.install_pair({"watchOS": "watch"}, {"watchOS": "Watch.app"}, "0.1.0", "100")
        self.assertFalse(action.called)
        self.assertEqual(read.call_count, 3)
        self.assertIn("could not be read back", updater.status["devices"]["watchOS"]["error"])
        updater.send_notice.assert_not_called()

    def test_already_current_watch_retries_empty_verification_without_reinstalling(self):
        updater = self.updater()
        target = {"version": "0.1.0", "build": "100"}
        with patch.object(updater, "installed", side_effect=[target, None, target]) as read, \
                patch.object(updater, "device_result") as action:
            try:
                updater.install_pair({"watchOS": "watch"}, {"watchOS": "Watch.app"}, "0.1.0", "100")
            except up.UpdateError as error:
                self.fail(f"A transient empty verification should recover: {error}")
        action.assert_not_called()
        self.assertEqual(read.call_count, 3)
        self.assertEqual(updater.status["devices"]["watchOS"]["state"], "installed and verified")
        updater.send_notice.assert_called_once_with("watchOS", "watch", "0.1.0", "100")

    def test_locked_phone_is_asked_to_unlock_before_installing(self):
        phone = self.products()
        updater, names, result = self.empty_listing_updater(self.install_record(), lock=(True, True, False, False))
        updater.unlock_timeout, updater.unlock_interval = 60, 5
        now = [0]
        updater.clock = lambda: now[0]
        updater.sleep = Mock(side_effect=lambda seconds: now.__setitem__(0, now[0] + seconds))
        with patch.object(updater, "device_result", side_effect=result):
            updater.install_pair({"iOS": "phone"}, {"iOS": phone}, "0.1.0", "100")
        self.assertEqual(names[:4], ["iOS-before", "iOS-lock", "iOS-lock-1", "iOS-lock-2"])
        self.assertLess(names.index("iOS-lock-2"), names.index("iOS-install"))
        self.assertIn("iPhone is locked. Unlock it", self.output.getvalue())
        self.assertIn("iPhone unlocked; continuing", self.output.getvalue())
        self.assertIn("until its installation finishes", self.output.getvalue())
        self.assertNotIn("until the update finishes", self.output.getvalue())
        self.assertNotIn("(it was locked)", updater.status["devices"]["iOS"]["readback"])

    def test_phone_that_stays_locked_is_installed_after_bounded_wait(self):
        phone = self.products()
        updater, names, result = self.empty_listing_updater(self.install_record(), lock=[True] * 20)
        updater.unlock_timeout, updater.unlock_interval = 10, 5
        now = [0]
        updater.clock = lambda: now[0]
        updater.sleep = Mock(side_effect=lambda seconds: now.__setitem__(0, now[0] + seconds))
        with patch.object(updater, "device_result", side_effect=result):
            updater.install_pair({"iOS": "phone"}, {"iOS": phone}, "0.1.0", "100")
        self.assertEqual(updater.sleep.call_count, 2)
        self.assertIn("iOS-install", names)
        self.assertIn("still locked; installing anyway", self.output.getvalue())

    def test_confirmed_phone_install_still_lets_the_watch_wait_for_delivery(self):
        phone = self.products()
        updater, _, result = self.empty_listing_updater(self.install_record(), lock=[False] * 5)
        target = {"version": "0.1.0", "build": "100"}
        watch_reads = iter([None, target])

        def installed(platform, identifier, name, **kwargs):
            return None if platform == "iOS" else next(watch_reads)
        updater.delivery_interval = 0
        updater.sleep = Mock()
        with patch.object(updater, "installed", side_effect=installed), \
                patch.object(updater, "device_result", side_effect=result):
            updater.install_pair({"iOS": "phone", "watchOS": "watch"},
                                 {"iOS": phone, "watchOS": phone / "Watch/Ironroad.app"}, "0.1.0", "100")
        self.assertEqual(updater.status["devices"]["iOS"]["state"], up.READBACK_UNAVAILABLE)
        self.assertEqual(updater.status["devices"]["watchOS"]["state"], up.VERIFIED)
        self.assertEqual(updater.status["devices"]["watchOS"]["route"], "delivered by iPhone")

    def test_summary_reports_unavailable_readback_and_succeeds(self):
        phone = self.products()
        updater, _, result = self.empty_listing_updater(self.install_record(), lock=(False, False))

        def run(_):
            updater.install_pair({"iOS": "phone"}, {"iOS": phone}, "0.1.0", "100")
            updater.phase("complete")
        with patch.object(up, "Updater", return_value=updater), \
                patch.object(updater, "device_result", side_effect=result), \
                patch.object(updater, "run", side_effect=run):
            outcome = up.foreground(self.directory, self.run_directory, updater.status, Namespace())
        self.assertEqual(outcome, 0)
        summary = self.output.getvalue().split("Update result: ")[-1]
        self.assertIn("iPhone: installed; version read-back unavailable · 0.1.0 (100)", summary)
        self.assertIn("Version read-back unavailable: the iPhone listed no apps at all", summary)

    def test_lock_state_reads_devicectl_and_tolerates_failure(self):
        payloads = iter([{"passcodeRequired": True}, {"passcodeRequired": False}, {}])

        def execute(arguments, **kwargs):
            Path(arguments[arguments.index("--json-output") + 1]).write_text(
                json.dumps({"info": {"outcome": "success"}, "result": next(payloads)}))
        updater = self.updater(real_locks=True, execute=execute)
        self.assertIs(updater.locked("iOS", "phone", "lock-a"), True)
        self.assertIs(updater.locked("iOS", "phone", "lock-b"), False)
        self.assertIsNone(updater.locked("iOS", "phone", "lock-c"))
        updater.execute = Mock(side_effect=up.UpdateError("Could not allocate a resource"))
        self.assertIsNone(updater.locked("iOS", "phone", "lock-d"))

    def test_check_reports_unknown_version_when_the_device_lists_no_apps(self):
        updater = self.updater(execute=Mock(side_effect=["", REVISION, "false", "100"]))
        args = Namespace(revision=None, phone=None, watch=None, only="phone", check=True, build_only=False)

        def result(arguments, name):
            return {"devices": [device("iOS", "iOS")]} if name == "devices" else {"apps": []}
        with patch.object(updater, "device_result", side_effect=result), \
                patch.object(updater, "installed", return_value=None):
            updater.run(args)
        self.assertEqual(updater.status["devices"]["iOS"]["state"],
                         "installed version unknown: the device listed no apps")

    def test_successful_notice_is_deduplicated_and_failed_notice_retries_same_identity(self):
        updater = self.updater(real_notices=True)
        with patch.object(up, "send_update_push", side_effect=[up.PushError("offline"), {}, {}]) as sender:
            with self.assertRaises(up.PushError):
                updater.send_notice("iOS", "phone", "0.1.0", "100")
            self.assertEqual(updater.send_notice("iOS", "phone", "0.1.0", "100"), "update notice accepted by Apple")
            self.assertEqual(updater.send_notice("iOS", "phone", "0.1.0", "100"), "already acknowledged")
            updater.send_notice("watchOS", "watch", "0.1.0", "100")
        self.assertEqual(sender.call_count, 3)
        self.assertEqual(sender.call_args_list[0].args[-1], sender.call_args_list[1].args[-1])
        self.assertNotEqual(sender.call_args_list[1].args[-1], sender.call_args_list[2].args[-1])

    def test_build_failure_writes_failed_receipt_without_device_actions(self):
        def execute(arguments, **kwargs):
            words = [str(argument) for argument in arguments]
            if "--is-shallow-repository" in words:
                return "false"
            if "rev-parse" in words:
                return REVISION
            if "rev-list" in words:
                return "100"
            if words[0] == "xcodebuild":
                raise up.UpdateError("Signing failed")
            return ""

        updater = self.updater(execute=execute)
        args = Namespace(revision=None, phone=None, watch=None, only=None, check=False, build_only=True)
        with patch.object(up, "Updater", return_value=updater), \
                patch.object(updater, "prepare_checkout", return_value=self.root), \
                patch.object(updater, "device_result") as device_call, patch.object(up, "audit_products") as audit:
            self.assertEqual(up.foreground(self.directory, self.run_directory, updater.status, args), 1)
        self.assertFalse(device_call.called)
        self.assertFalse(audit.called)
        self.assertEqual(up.read_status(self.directory)["phase"], "failed")
        self.assertIn("Signing failed", up.read_status(self.directory)["error"])

    def test_candidate_and_master_with_same_history_count_have_distinct_builds(self):
        builds = []

        def execute(arguments, **kwargs):
            words = [str(argument) for argument in arguments]
            if "--is-shallow-repository" in words:
                return "false"
            if "rev-parse" in words:
                return REVISION
            if "rev-list" in words:
                return "100"
            if words[0] == "xcodebuild":
                self.assertIn("MARKETING_VERSION=60", words)
                builds.append(next(word for word in words if word.startswith("CURRENT_PROJECT_VERSION=")))
                raise up.UpdateError("Stop before a real build")
            return ""

        for revision in (None, REVISION):
            updater = self.updater(execute=execute)
            args = Namespace(revision=revision, phone=None, watch=None, only=None, check=False, build_only=True)
            with patch.object(updater, "prepare_checkout", return_value=self.root), self.assertRaises(up.UpdateError):
                updater.run(args)
        self.assertEqual(builds, ["CURRENT_PROJECT_VERSION=100", "CURRENT_PROJECT_VERSION=100.1"])

    def test_device_command_requires_successful_json_result(self):
        def execute(arguments, **kwargs):
            Path(arguments[arguments.index("--json-output") + 1]).write_text(
                json.dumps({"info": {"outcome": "failure"}, "result": {"apps": []}}))
        with self.assertRaisesRegex(up.UpdateError, "did not report success"):
            self.updater(execute=execute).installed("iOS", "phone", "query")

    def test_raw_build_output_is_saved_while_terminal_only_shows_progress(self):
        path = self.run_directory / "update.log"
        with path.open("w", buffering=1) as log:
            with redirect_stdout(up.RunOutput(self.output, log)):
                print("stage")
                up.command([sys.executable, "-c", "import sys; print('compiler output'); print('compiler warning', file=sys.stderr)"],
                           cwd=self.root, build=True)
        self.assertIn("stage", path.read_text())
        self.assertIn("compiler output", path.read_text())
        self.assertIn("compiler warning", path.read_text())
        self.assertEqual(self.output.getvalue(), "stage\n")

    def test_child_output_reaches_saved_log_before_command_finishes_without_terminal_noise(self):
        acknowledged = self.root / "progress observed"

        class SavedLog(io.StringIO):
            def write(self, value):
                count = super().write(value)
                if "live progress\n" in self.getvalue():
                    acknowledged.touch()
                return count

        script = (
            "import pathlib, time, sys\n"
            f"ack = pathlib.Path({str(acknowledged)!r})\n"
            "print('live progress', flush=True)\n"
            "deadline = time.monotonic() + 20\n"
            "while not ack.exists() and time.monotonic() < deadline: time.sleep(0.01)\n"
            "sys.exit(0 if ack.exists() else 7)\n"
        )
        # Exercise both compiler output and captured device-command output.
        for build in (False, True):
            acknowledged.unlink(missing_ok=True)
            terminal, log = io.StringIO(), SavedLog()
            with redirect_stdout(up.RunOutput(terminal, log)):
                output = up.command([sys.executable, "-c", script], cwd=self.root, build=build, timeout=30)
            self.assertTrue(acknowledged.exists())
            self.assertIn("live progress\n", log.getvalue())
            self.assertEqual(terminal.getvalue(), "")
            self.assertEqual(output, "" if build else "live progress")

    def test_closed_stdin_keeps_child_off_an_open_terminal_input(self):
        # Release tests run from a Terminal tab must not wait on its input.
        read_end, write_end = os.pipe()
        saved = os.dup(0)
        os.dup2(read_end, 0)
        try:
            with redirect_stdout(io.StringIO()):
                output = up.command([sys.executable, "-c", "import sys; print(repr(sys.stdin.read()))"],
                                    cwd=self.root, timeout=5, stdin=subprocess.DEVNULL)
        finally:
            os.dup2(saved, 0)
            for descriptor in (saved, read_end, write_end):
                os.close(descriptor)
        self.assertEqual(output, "''")

    def test_plain_activity_message_reaches_terminal_before_long_command_finishes(self):
        acknowledged = self.root / "activity observed"

        class Terminal(io.StringIO):
            def write(self, value):
                count = super().write(value)
                if "[INFO] Still building the apps" in self.getvalue():
                    acknowledged.touch()
                return count

        script = (
            "import pathlib, time, sys\n"
            f"ack = pathlib.Path({str(acknowledged)!r})\n"
            "print('raw compiler detail', flush=True)\n"
            "deadline = time.monotonic() + 20\n"
            "while not ack.exists() and time.monotonic() < deadline: time.sleep(0.01)\n"
            "sys.exit(0 if ack.exists() else 7)\n"
        )
        terminal, log = Terminal(), io.StringIO()
        with patch.object(up, "PROGRESS_INTERVAL", 0.05), redirect_stdout(up.RunOutput(terminal, log)):
            up.command([sys.executable, "-c", script], cwd=self.root, build=True, timeout=30)
        self.assertTrue(acknowledged.exists())
        self.assertNotIn("raw compiler detail", terminal.getvalue())
        self.assertIn("raw compiler detail", log.getvalue())

    def test_failure_replays_only_bounded_recent_output_and_keeps_full_log(self):
        log = io.StringIO()
        script = "import sys; [print('raw line %d' % n) for n in range(100)]; sys.exit(7)"
        with redirect_stdout(up.RunOutput(self.output, log)), self.assertRaises(up.UpdateError):
            up.command([sys.executable, "-c", script], cwd=self.root)
        self.assertIn("[ERROR]", self.output.getvalue())
        self.assertNotIn("raw line 0\n", self.output.getvalue())
        self.assertNotIn("raw line 59\n", self.output.getvalue())
        self.assertIn("raw line 60\n", self.output.getvalue())
        self.assertIn("raw line 99\n", self.output.getvalue())
        self.assertIn("raw line 0\n", log.getvalue())
        self.assertEqual(log.getvalue().count("raw line 99\n"), 1)

    def test_detached_worker_keeps_progress_and_raw_output_without_duplicate_error_tail(self):
        log = io.StringIO()
        with redirect_stdout(up.RunOutput(None, log)):
            up.logger.info("Building the apps…")
            with self.assertRaises(up.UpdateError):
                up.command([sys.executable, "-c", "import sys; print('raw failure'); sys.exit(7)"], cwd=self.root)
        self.assertIn("[INFO] Building the apps…", log.getvalue())
        self.assertIn("[ERROR]", log.getvalue())
        self.assertEqual(log.getvalue().count("raw failure\n"), 1)

    def test_repeated_installing_receipt_writes_do_not_repeat_progress(self):
        updater = self.updater()
        updater.phase("building")
        updater.phase("building")
        updater.phase("installing")
        updater.phase("installing")
        self.assertEqual(self.output.getvalue(), "[INFO] Building the iPhone and Apple Watch apps…\n")

    def test_streaming_timeout_stops_child_and_preserves_its_output(self):
        pid_path = self.root / "child.pid"
        script = (
            "import os, pathlib, time\n"
            f"pathlib.Path({str(pid_path)!r}).write_text(str(os.getpid()))\n"
            "print('waiting for device', flush=True)\n"
            "time.sleep(60)\n"
        )
        with self.assertRaisesRegex(up.UpdateError, "could not finish"):
            up.command([sys.executable, "-c", script], cwd=self.root, timeout=5)
        self.assertIn("waiting for device\n", self.output.getvalue())
        with self.assertRaises(ProcessLookupError):
            os.kill(int(pid_path.read_text()), 0)

    def test_streaming_nonzero_exit_preserves_stderr_and_fails(self):
        with self.assertRaisesRegex(up.UpdateError, "exit 7"):
            up.command([sys.executable, "-c", "import sys; print('device error', file=sys.stderr); sys.exit(7)"],
                       cwd=self.root)
        self.assertIn("device error\n", self.output.getvalue())

    def test_final_summary_confirms_each_device_and_exposes_partial_failure(self):
        for fail_watch in (False, True):
            with self.subTest(fail_watch=fail_watch):
                self.output.seek(0)
                self.output.truncate()
                updater = self.updater()
                # The iPhone verifies before the Watch here; disable the new
                # iPhone-delivery wait so a failing Watch read doesn't sit
                # through a real 300s timeout — this test is about the
                # summary/exit-code, not delivery.
                updater.delivery_timeout = 0
                devices = {"iOS": "phone", "watchOS": "watch"}

                def installed(platform, *_, **kwargs):
                    if platform == "watchOS" and fail_watch:
                        raise up.UpdateError("Watch is disconnected")
                    return {"version": "0.1.0", "build": "100"}

                def run(_):
                    updater.install_pair(devices, {"watchOS": "Watch.app"}, "0.1.0", "100")
                    updater.phase("complete")

                with patch.object(up, "Updater", return_value=updater), \
                        patch.object(updater, "installed", side_effect=installed), \
                        patch.object(updater, "device_result", return_value={}), \
                        patch.object(updater, "run", side_effect=run):
                    result = up.foreground(self.directory, self.run_directory, updater.status, Namespace())
                self.assertEqual(result, 1 if fail_watch else 0)
                summary = self.output.getvalue().split("Update result: ")[-1]
                self.assertIn("iPhone: installed and verified · 0.1.0 (100)", summary)
                if fail_watch:
                    self.assertIn("Apple Watch: not verified", summary)
                    self.assertIn("Watch is disconnected", summary)
                    self.assertNotIn("complete", summary.splitlines()[0])
                else:
                    self.assertIn("Apple Watch: installed and verified · 0.1.0 (100)", summary)
                    self.assertTrue(summary.startswith("complete\n"))

    def test_interruption_has_nonzero_exit_and_keeps_verified_device_result(self):
        updater = self.updater()
        updater.status["devices"]["iOS"].update(state="installed and verified", version="0.1.0", build="100")
        with patch.object(up, "Updater", return_value=updater), \
                patch.object(updater, "run", side_effect=KeyboardInterrupt):
            result = up.foreground(self.directory, self.run_directory, updater.status, Namespace())
        self.assertEqual(result, 130)
        self.assertEqual(up.read_status(self.directory)["phase"], "interrupted")
        self.assertIn("iPhone: installed and verified · 0.1.0 (100)", self.output.getvalue())

    def test_background_child_retains_lock_after_parent_closes_handle(self):
        # Exercise the same fd handoff as --background, using a bounded child.
        with up.update_lock(self.directory) as lock:
            child = subprocess.Popen([sys.executable, "-c", "import sys; sys.stdin.read(1)"],
                                     stdin=subprocess.PIPE, pass_fds=(lock.fileno(),))
        try:
            with self.assertRaises(up.UpdateError):
                with up.update_lock(self.directory):
                    pass
        finally:
            child.communicate(b"x", timeout=5)
        with up.update_lock(self.directory):
            pass

    def test_stale_active_receipt_is_reported_as_interrupted(self):
        up.atomic_json(self.directory / "status.json", {"phase": "building", "log": "example.log"})
        up.show_status(self.directory)
        self.assertIn("interrupted", self.output.getvalue())


class ReleaseLogNoticeTests(unittest.TestCase):
    """`Updater.release_log_notice`: a non-blocking warning when app-visible

    commits landed since `app/sources/Shared/releases.json` was last touched, plus
    a log line naming the newest release the build ships. Real Git, like
    `GitIsolationTests` below, because the pathspec/range semantics this
    relies on are exactly the kind of thing a stubbed `execute` would fake
    past.
    """

    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name) / "repo"
        self.root.mkdir()
        self.output = io.StringIO()
        self.capture = redirect_stdout(self.output)
        self.capture.__enter__()
        self.addCleanup(self.capture.__exit__, None, None, None)
        (self.root / "app/sources" / "Shared").mkdir(parents=True)
        (self.root / "game/sources").mkdir(parents=True)
        (self.root / "Docs").mkdir()
        self.write_releases([{"date": "2026-09-10", "label": None, "notes": ["First."]}])
        self.git("init", "-q", "-b", "main")
        self.git("config", "user.email", "test@example.invalid")
        self.git("config", "user.name", "Updater test")
        self.commit_all("initial")

    def git(self, *arguments):
        return subprocess.check_output(["git", "-C", str(self.root), *arguments],
                                       stderr=subprocess.DEVNULL, text=True).strip()

    def commit_all(self, message):
        self.git("add", "-A")
        self.git("commit", "-q", "-m", message)
        return self.git("rev-parse", "HEAD")

    def write_releases(self, releases):
        (self.root / "app/sources" / "Shared" / "releases.json").write_text(
            json.dumps({"version": 1, "releases": releases}))

    def updater(self):
        directory = up.state_directory(self.root)
        run_directory = directory / "runs" / ("test-" + uuid.uuid4().hex[:8])
        run_directory.mkdir(parents=True)
        return up.Updater(directory, run_directory, {}, root=self.root)

    def test_warns_with_the_count_of_app_and_server_commits_since_the_last_update(self):
        (self.root / "app/sources" / "Feature.swift").write_text("first")
        self.commit_all("add a phone feature")
        (self.root / "game/sources" / "Server.swift").write_text("second")
        self.commit_all("add a server change")
        (self.root / "Docs" / "notes.md").write_text("third")
        revision = self.commit_all("docs only, should not count")
        self.updater().release_log_notice(self.root, revision)
        output = self.output.getvalue()
        self.assertIn(
            "What's new: 2 commit(s) changed the apps since app/sources/Shared/releases.json "
            "was last updated — check Settings → What's new covers them.", output)
        self.assertIn("What's new: newest release shipped is 2026-09-10.", output)

    def test_silent_and_reports_the_new_date_once_releases_json_is_current(self):
        self.write_releases([{"date": "2026-09-20", "label": None, "notes": ["Second."]}])
        revision = self.commit_all("update release log")
        self.updater().release_log_notice(self.root, revision)
        output = self.output.getvalue()
        self.assertNotIn("commit(s) changed the apps", output)
        self.assertIn("What's new: newest release shipped is 2026-09-20.", output)

    def test_merge_commits_are_excluded_from_the_count(self):
        # A real conflict, resolved inside the merge commit itself: without
        # --no-merges this merge commit would show up a third time in the
        # pathspec-filtered log, since it carries a real diff of its own.
        self.git("checkout", "-q", "-b", "topic")
        (self.root / "app/sources" / "Feature.swift").write_text("topic change")
        self.commit_all("topic edits feature")
        self.git("checkout", "-q", "main")
        (self.root / "app/sources" / "Feature.swift").write_text("main change")
        self.commit_all("main edits feature")
        subprocess.run(["git", "-C", str(self.root), "merge", "--no-ff", "-q", "-m", "merge topic", "topic"],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        (self.root / "app/sources" / "Feature.swift").write_text("resolved")
        revision = self.commit_all("merge topic")
        self.updater().release_log_notice(self.root, revision)
        self.assertIn("What's new: 2 commit(s) changed the apps", self.output.getvalue())

    def test_never_raises_when_the_checkout_or_file_is_missing(self):
        revision = self.git("rev-parse", "HEAD")
        missing = self.root.parent / "no-such-checkout"
        self.updater().release_log_notice(missing, revision)
        output = self.output.getvalue()
        self.assertNotIn("commit(s) changed the apps", output)
        self.assertIn("What's new: newest release shipped is none recorded.", output)


class GitIsolationTests(unittest.TestCase):
    def test_managed_checkout_advances_without_touching_dirty_development_work(self):
        with tempfile.TemporaryDirectory() as temporary, redirect_stdout(io.StringIO()):
            root = Path(temporary) / "repo with spaces"
            root.mkdir()

            def git(*arguments):
                return subprocess.check_output(["git", "-C", str(root), *arguments], stderr=subprocess.DEVNULL,
                                               text=True).strip()

            git("init", "-b", "development")
            git("config", "user.email", "test@example.invalid")
            git("config", "user.name", "Updater test")
            (root / "work.txt").write_text("first")
            git("add", ".")
            git("commit", "-m", "first")
            first = git("rev-parse", "HEAD")
            (root / "work.txt").write_text("second")
            git("commit", "-am", "second")
            second = git("rev-parse", "HEAD")
            (root / "work.txt").write_text("unsaved work")
            (root / "new.txt").write_text("untracked work")
            before = git("status", "--porcelain")
            directory = up.state_directory(root)
            run_directory = directory / "runs" / "test"
            run_directory.mkdir(parents=True)
            updater = up.Updater(directory, run_directory, {}, root=root)
            source = updater.prepare_checkout(first)
            self.assertEqual((source / "work.txt").read_text(), "first")
            updater.prepare_checkout(second)
            self.assertEqual((source / "work.txt").read_text(), "second")
            self.assertEqual(git("status", "--porcelain"), before)
            self.assertEqual(git("branch", "--show-current"), "development")
            self.assertEqual((root / "work.txt").read_text(), "unsaved work")
            self.assertEqual(up.state_directory(source), directory)
            (source / "work.txt").write_text("keep managed edits too")
            with self.assertRaisesRegex(up.UpdateError, "has edits"):
                updater.prepare_checkout(first)
            self.assertEqual((source / "work.txt").read_text(), "keep managed edits too")


if __name__ == "__main__":
    unittest.main()
