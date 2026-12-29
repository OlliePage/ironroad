"""Behaviour checks for the private, account-scoped DataGrip export."""
import json
import sqlite3
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SCRIPT = ROOT / 'tools' / 'scripts' / 'analyst_export.py'

class AnalystExportTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.source = self.root / 'source.sqlite'
        self.output = self.root / 'analyst.sqlite'
        with sqlite3.connect(self.source) as db:
            db.executescript((Path(__file__).parent / 'fixtures/analyst-v71-schema.sql').read_text())
            db.execute("INSERT INTO grdb_migrations VALUES ('v71-energy-checks')")
            for account, workout in [('alice', 'w1'), ('bob', 'w2')]:
                db.execute('INSERT INTO xp_award(workout_id,kind,occurred_at,user_id) VALUES (?,\'earned\',1000,?)', (workout,account))
                db.execute('INSERT INTO workout_log(workout_id,kind,title,started_at,ended_at,user_id,scoring_version) VALUES (?,\'earned\',\'Lifts\',900,1000,?,4)', (workout,account))
                db.execute('INSERT INTO workout_exercise VALUES (?,0,\'Squat\',NULL,?)', (workout,account))
                db.execute('INSERT INTO workout_set VALUES (?,0,0,\'normal\',50,5,NULL,NULL,8,1,NULL,?)', (workout,account))
                db.execute('INSERT INTO workout_set_xp VALUES (?,0,0,\'chest\',100,?)', (workout,account))
                db.execute('INSERT INTO xp_event(workout_id,skill,xp,kind,occurred_at,user_id) VALUES (?,\'chest\',100,\'earned\',1000,?)', (workout,account))
            db.execute("INSERT INTO energy_history_source VALUES ('alice','award','w1',1,1100,1000,'beforeEnergyCheck','w1','{}')")
            db.execute("INSERT INTO energy_history_origin_amount VALUES ('alice','award','w1','chest','earned',100)")
            # Sensitive operational data must never become analyst data.
            db.executescript("CREATE TABLE private_token(user_id TEXT, token TEXT); INSERT INTO private_token VALUES ('alice','DO-NOT-EXPORT-ME');")
        self.original = self.source.read_bytes()

    def run_export(self, *args):
        return subprocess.run([sys.executable,str(SCRIPT),'--source',str(self.source), '--output',str(self.output),'--account','alice',*args],capture_output=True,text=True)

    def test_account_scope_keys_dictionary_and_unknown_originals(self):
        result=self.run_export()
        self.assertEqual(result.returncode,0,result.stderr)
        self.assertEqual(self.source.read_bytes(),self.original)
        with sqlite3.connect(self.output) as db:
            self.assertEqual(db.execute('SELECT account_id,workout_id FROM workouts').fetchall(),[('alice','w1')])
            self.assertEqual(db.execute('SELECT skill_code,xp_before_energy FROM workout_set_skill_xp_current').fetchall(),[('chest',100)])
            self.assertEqual(db.execute('SELECT capture_reason FROM history_sources').fetchone()[0],'beforeEnergyCheck')
            self.assertEqual(db.execute('SELECT COUNT(*) FROM workout_calculations').fetchone()[0],0)
            self.assertIsNone(db.execute("SELECT unit FROM column_dictionary WHERE table_name='history_skill_adjustments' AND column_name='xp_component'").fetchone()[0])
            self.assertEqual(db.execute('PRAGMA foreign_key_check').fetchall(),[])
            self.assertTrue(db.execute('PRAGMA foreign_key_list(workout_set_skill_xp_current)').fetchall())
            self.assertGreater(db.execute('SELECT COUNT(*) FROM source_column_dictionary').fetchone()[0],300)
            self.assertEqual(db.execute("SELECT value FROM export_manifest WHERE key='receipt_capture_available'").fetchone()[0],'false')
            names={r[0] for r in db.execute("SELECT name FROM sqlite_schema WHERE type='table'")}
            self.assertNotIn('device_push_registration',names)
            self.assertNotIn('notification_preference',names)
            self.assertNotIn('calculation_private_inputs',names)
        self.assertEqual(self.output.stat().st_mode & 0o777,0o600)

    def test_activity_is_classified_and_not_counted_as_lifting_xp(self):
        with sqlite3.connect(self.source) as db:
            db.execute("INSERT INTO activity VALUES ('alice','w1','running',1000,4,4,1,'r1','heartRate','complete',NULL,100,NULL,NULL)")
            db.execute("INSERT INTO activity_award_skill VALUES ('alice','w1','endurance',100)")
        result=self.run_export()
        self.assertEqual(result.returncode,0,result.stderr)
        with sqlite3.connect(self.output) as db:
            self.assertEqual(db.execute('SELECT logged_entity_type FROM workouts').fetchone()[0],'canonical_activity')
            self.assertEqual(db.execute('SELECT COUNT(*) FROM workout_skill_xp_current').fetchone()[0],0)
            self.assertEqual(db.execute('SELECT xp_before_energy FROM activity_skill_base_xp').fetchone()[0],100)

    def add_receipt(self, version=1):
        with sqlite3.connect(self.source) as db:
            db.executescript((Path(__file__).parent/'fixtures/analyst-v72-receipt-schema.sql').read_text())
            db.execute("INSERT INTO workout_calculation_skill VALUES ('alice','w1','chest',100,110,0,50,160,1,2)")
            db.execute("INSERT INTO workout_calculation_set VALUES ('alice','w1',0,0,'chest',100,110)")
            db.execute("""INSERT INTO workout_calculation_receipt(
                user_id,workout_id,receipt_schema_version,recorded_at,completeness,scoring_version,
                source_workout_json,energy_outcome_json,energy_status,energy_multiplier_numerator,
                energy_multiplier_denominator,energy_formula_version,intervening_debits_json)
                VALUES ('alice','w1',1,1000,'sourceInputsUnavailable',4,'{}','{}','applied',11,10,1,'[]')""")
            if version != 1:
                db.execute('DROP TRIGGER workout_calculation_receipt_no_update')
                db.execute('PRAGMA ignore_check_constraints=ON')
                db.execute('UPDATE workout_calculation_receipt SET receipt_schema_version=?',(version,))

    def test_receipt_export_preserves_original_amounts_without_private_payloads(self):
        self.add_receipt()
        result=self.run_export()
        self.assertEqual(result.returncode,0,result.stderr)
        with sqlite3.connect(self.output) as db:
            self.assertEqual(db.execute('SELECT earned_xp_before_energy,earned_xp_after_energy FROM calculation_skill_xp').fetchone(),(100,110))
            self.assertEqual(db.execute("SELECT value FROM export_manifest WHERE key='receipt_capture_available'").fetchone()[0],'true')
            self.assertEqual(db.execute('PRAGMA foreign_key_check').fetchall(),[])
        self.assertNotIn(b'DO-NOT-EXPORT-ME',self.output.read_bytes())

    def test_restricted_inputs_require_opt_in(self):
        self.add_receipt()
        result=self.run_export('--include-calculation-inputs')
        self.assertEqual(result.returncode,0,result.stderr)
        with sqlite3.connect(self.output) as db:
            self.assertEqual(db.execute('SELECT source_workout_json FROM calculation_private_inputs').fetchone()[0],'{}')
            self.assertEqual(db.execute("SELECT value FROM export_manifest WHERE key='private_inputs_included'").fetchone()[0],'true')
            self.assertEqual(db.execute('PRAGMA foreign_key_check').fetchall(),[])
            self.assertEqual(db.execute("SELECT COUNT(*) FROM column_dictionary WHERE table_name='calculation_private_inputs'").fetchone()[0],7)

    def test_examples_execute_and_catalogue_never_contains_source_rows(self):
        result=self.run_export()
        self.assertEqual(result.returncode,0,result.stderr)
        with sqlite3.connect(self.output) as db:
            query=''
            for line in (ROOT/'docs/analytics/queries.sql').read_text().splitlines():
                query+=line+'\n'
                if sqlite3.complete_statement(query):
                    db.execute(query,{'account_id':'alice','workout_id':'w1'}).fetchall()
                    query=''
        catalogue=self.root/'catalogue.md'
        result=subprocess.run([sys.executable,str(ROOT/'tools/scripts/analyst_catalog.py'),'--source',str(self.source),'--output',str(catalogue)],capture_output=True,text=True)
        self.assertEqual(result.returncode,0,result.stderr)
        self.assertIn('## workout_set_xp',catalogue.read_text())
        self.assertNotIn('DO-NOT-EXPORT-ME',catalogue.read_text())

    def test_unsupported_receipt_version_fails_closed(self):
        self.add_receipt(version=2)
        result=self.run_export()
        self.assertNotEqual(result.returncode,0)
        self.assertFalse(self.output.exists())

    def test_flattened_check_and_dictionary_are_complete(self):
        totals={'version':1,'skills':[{'skill':'chest','beforeRaw':123.5,'beforeTotal':123.5,'beforeLevel':2,
                 'afterRaw':123.5,'afterTotal':123.5,'afterLevel':2,'floorCredit':0,'affected':False}]}
        with sqlite3.connect(self.source) as db:
            db.execute("""INSERT INTO recovery_energy_check(user_id,workout_id,operation_key,evidence_sha256,
                final_totals_json,source,changed,from_status,from_tier,from_balance,from_multiplier_numerator,
                from_multiplier_denominator,to_tier,to_balance,to_multiplier_numerator,to_multiplier_denominator,
                snapshot_row,debit_high_water,checked_at) VALUES ('alice','w1','op',?,?,'serverReestimate',0,
                'applied','normal',50,1,1,'normal',50,1,1,1,0,1000)""",('a'*64,json.dumps(totals)))
        result=self.run_export()
        self.assertEqual(result.returncode,0,result.stderr)
        with sqlite3.connect(self.output) as db:
            self.assertEqual(db.execute('SELECT account_xp_before,account_xp_after FROM energy_check_skill_totals').fetchone(),(123.5,123.5))
            for table, in db.execute('SELECT table_name FROM table_dictionary'):
                actual={r[1] for r in db.execute('PRAGMA table_info("'+table+'")')}
                documented={r[0] for r in db.execute('SELECT column_name FROM column_dictionary WHERE table_name=?',(table,))}
                self.assertEqual(actual,documented,table)

    def test_existing_destination_is_never_overwritten(self):
        self.output.write_bytes(b'keep')
        result=self.run_export()
        self.assertNotEqual(result.returncode,0)
        self.assertEqual(self.output.read_bytes(),b'keep')

    def test_unknown_account_fails_without_publishing_empty_extract(self):
        result=self.run_export('--account','missing')
        self.assertNotEqual(result.returncode,0)
        self.assertFalse(self.output.exists())

    def test_inconsistent_ownership_is_rejected_by_export_foreign_keys(self):
        with sqlite3.connect(self.source) as db:
            db.execute("UPDATE workout_set_xp SET user_id='alice' WHERE workout_id='w2'")
        result=self.run_export()
        self.assertNotEqual(result.returncode,0)
        self.assertFalse(self.output.exists())

    def test_non_finite_measure_fails_without_publishing(self):
        with sqlite3.connect(self.source) as db:
            db.execute("UPDATE workout_set_xp SET xp=? WHERE user_id='alice'",(float('inf'),))
        result=self.run_export()
        self.assertNotEqual(result.returncode,0)
        self.assertFalse(self.output.exists())

    def test_source_without_required_schema_fails_closed(self):
        with sqlite3.connect(self.source) as db:
            db.execute('DROP TABLE workout_set_xp')
        result=self.run_export()
        self.assertNotEqual(result.returncode,0)
        self.assertFalse(self.output.exists())

if __name__ == '__main__': unittest.main()
