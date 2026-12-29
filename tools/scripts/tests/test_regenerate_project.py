"""Regression checks for the actual Watch-scheme normalizer in the generator."""
from pathlib import Path
import sys
import unittest
from unittest.mock import Mock, patch
import xml.etree.ElementTree as ET


ROOT = Path(__file__).resolve().parents[3]
SCRIPT = (ROOT / "tools/scripts/regenerate-project.sh").read_text(encoding="utf-8")
NORMALIZER = SCRIPT.split('python3 - "$watch_scheme" <<\'PY\'\n', 1)[1].split("\nPY", 1)[0]


def normalize(source):
    asset = Mock()
    asset.read_text.return_value = source
    with patch("pathlib.Path", return_value=asset), patch.object(sys, "argv", ["normalizer", "watch.xcscheme"]):
        exec(compile(NORMALIZER, "regenerate-project.sh:watch_scheme", "exec"), {})
    return asset.write_text.call_args.args[0]


class WatchSchemeNormalizationTests(unittest.TestCase):
    def test_renames_only_the_watch_product(self):
        source = 'BuildableName = "IronroadWatch.app"\nBuildableName = "IronroadTests.xctest"'
        self.assertEqual(normalize(source), 'BuildableName = "Ironroad.app"\nBuildableName = "IronroadTests.xctest"')

    def test_removes_false_defaults_and_empty_arguments(self):
        source = '''<Scheme
   version = "1.7">
   <BuildAction
      buildImplicitDependencies = "YES"
      runPostActionsOnFailure = "NO">
   </BuildAction>
   <TestAction
      shouldUseLaunchSchemeArgsEnv = "YES"
      onlyGenerateCoverageForSpecifiedTargets = "NO">
      <CommandLineArguments>
      </CommandLineArguments>
   </TestAction>
</Scheme>
'''
        result = normalize(source)
        tree = ET.fromstring(result)
        self.assertEqual(tree.get("version"), "1.3")
        self.assertNotIn("runPostActionsOnFailure", result)
        self.assertNotIn("onlyGenerateCoverageForSpecifiedTargets", result)
        self.assertNotIn("CommandLineArguments", result)

    def test_preserves_nondefault_flags_and_real_arguments(self):
        source = '''<Scheme
   version = "1.7">
   <BuildAction
      runPostActionsOnFailure = "YES">
   </BuildAction>
   <TestAction
      onlyGenerateCoverageForSpecifiedTargets = "YES">
      <CommandLineArguments>
         <CommandLineArgument argument = "--example" isEnabled = "YES"/>
      </CommandLineArguments>
   </TestAction>
</Scheme>
'''
        self.assertEqual(normalize(source), source)

    def test_is_idempotent(self):
        source = '   version = "1.7">\nBuildableName = "IronroadWatch.app"'
        self.assertEqual(normalize(normalize(source)), normalize(source))

    def test_generated_scheme_references_the_actual_watch_product(self):
        scheme = ROOT / "app/Ironroad.xcodeproj/xcshareddata/xcschemes/IronroadWatch.xcscheme"
        references = [node for node in ET.parse(scheme).iter("BuildableReference")
                      if node.get("BlueprintName") == "IronroadWatch"]
        self.assertEqual(len(references), 4)
        self.assertTrue(all(node.get("BuildableName") == "Ironroad.app" for node in references))


if __name__ == "__main__":
    unittest.main()
