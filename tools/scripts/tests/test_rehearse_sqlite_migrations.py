"""Exercise rehearsal guards and compiler boundaries without compiling Swift.

Only Swift is substituted: the shell, SQLite checks, ledger helper, and test
wrapper are real. Fixtures are synthetic and bounded; TMPDIR selects storage.
"""
import hashlib
import json
import os
from pathlib import Path
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[3]


def busy_timeout(seconds):
    """Stretch a time limit while the Mac is busy (Ollie, 12 Oct 2026).

    The fake toolchain runs in well under a second, so a quiet Mac needs only
    the base limit; with other projects compiling alongside, a 20 s limit
    failed TestFlight release gates on 2 and 12 Oct and passed once the load
    fell. The limit still catches a hang, just later.
    """
    load = os.getloadavg()[0] / (os.cpu_count() or 1)
    return seconds * max(1.0, min(6.0, 1 + 2 * load))
FAKE_SWIFT = r'''#!/usr/bin/env python3
import json, os, pathlib, sqlite3, sys
a = sys.argv[1:]
with open(os.environ['CALL_LOG'], 'a') as f:
    f.write(json.dumps({'args': a, 'env': {k: os.environ.get(k) for k in
        ['TMPDIR', 'XDG_CACHE_HOME', 'CLANG_MODULE_CACHE_PATH', 'SWIFTPM_MODULECACHE_OVERRIDE']}})+'\n')
mode = os.environ.get('FAIL_MODE', '')
if a[0] == 'test': sys.exit(1 if mode == 'test' else 0)
# The real script passes this program with -e and pipes nothing into it.
if '-e' in a:
    if mode == 'import':
        print('do { print("IRONROAD_MIGRATION_OK") }')
        print("error: no such module 'CNIOAtomics'"); sys.exit(0)
    if mode == 'migration': print('IRONROAD_MIGRATION_OK'); print('migration failed'); sys.exit(1)
    with sqlite3.connect(os.environ['IRONROAD_REHEARSAL_DATABASE']) as db:
        db.execute("INSERT INTO grdb_migrations VALUES ('v2')")
        if mode == 'fingerprint': db.execute("UPDATE game_event SET payload='changed'")
        if mode == 'foreign-key': db.execute('INSERT INTO child VALUES (999)')
        if mode == 'ledger': db.execute("INSERT INTO grdb_migrations VALUES ('unknown')")
        if mode == 'exercise-column': db.execute("ALTER TABLE exercise_template ADD COLUMN later TEXT DEFAULT 'x'")
        if mode == 'exercise-renamed': db.execute("UPDATE exercise_template SET title='Other' WHERE id='own-1'")
        if mode == 'exercise-dated': db.execute("UPDATE exercise_template SET fetched_at=fetched_at+0.001 WHERE id='own-1'")
        if mode == 'exercise-added': db.execute("INSERT INTO exercise_template VALUES ('AAAA0002', 'New', 0)")
        if mode == 'exercise-swapped': db.execute("UPDATE exercise_template SET id='own-2' WHERE id='own-1'")
    print('IRONROAD_MIGRATION_OK'); sys.exit(0)
scratch = pathlib.Path(a[a.index('--scratch-path')+1]) if '--scratch-path' in a else pathlib.Path(os.environ['OLD_BUILD'])
binary = scratch/'arm64-apple-macosx/debug'
if '--show-bin-path' in a: print(binary); sys.exit(0)
if '--repl' in a:
    sys.stdin.read()
    if mode == 'repl-build': sys.exit(1)
    for path in [binary/'libIronroad__REPL.dylib', binary/'Modules/placeholder',
                 scratch/'out/Intermediates.noindex/GeneratedModuleMaps/CNIOAtomics.modulemap',
                 scratch/'checkouts/csqlite/include/module.modulemap']:
        path.parent.mkdir(parents=True, exist_ok=True); path.touch()
    extra = scratch/'checkouts/unused/Tests/module.modulemap'
    extra.parent.mkdir(parents=True, exist_ok=True); extra.touch()
    if mode != 'missing-plan':
        maps = [scratch/'out/Intermediates.noindex/GeneratedModuleMaps/CNIOAtomics.modulemap',
                scratch/'checkouts/csqlite/include/module.modulemap']
        plan = {'swiftCommands': {'persistence': {'moduleName': 'IronroadPersistence',
                'otherArguments': [arg for p in maps for arg in ['-Xcc', '-fmodule-map-file='+str(p)]]}}}
        (binary/'description.json').write_text(json.dumps(plan))
    sys.exit(0)
if '--print-migrations' in a: print('v1\nv2'); sys.exit(0)
sys.exit('Unexpected Swift command')
'''


@unittest.skipUnless(shutil.which('sqlite3'), 'SQLite CLI is required')
class MigrationRehearsalTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='migration rehearsal ')
        self.addCleanup(self.temp.cleanup)
        # The helper resolves its work directory (pwd -P), and macOS's default
        # TMPDIR is under the /var -> /private/var symlink: compare real paths.
        self.base = Path(self.temp.name).resolve()
        self.repo = self.base/'repository with spaces'
        # A tiny, explicit compiler fixture, not a repository or state copy.
        for name in ['tools/scripts/rehearse-sqlite-migrations.sh', 'tools/scripts/test.sh',
                     'tools/scripts/check_brand.py', 'tools/qa/migration_ledger.py']:
            target = self.repo/name
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT/name, target)
        for name in ['game/sources/IronroadQA', 'game/sources/ironroad-qa-server']:
            (self.repo/name).mkdir(parents=True)
        self.bin = self.base/'bin'; self.bin.mkdir()
        self.executable('swift', FAKE_SWIFT)
        self.executable('lsof', '#!/bin/sh\nexit 1\n')
        self.executable('diskutil', '''#!/usr/bin/env python3
import os, plistlib, sys
mode = os.environ.get('SSD_MODE', '')
if mode == 'missing': sys.exit(1)
info = {'MountPoint': '/Volumes/2TB_SSD_Storage', 'VolumeUUID': '74D12A56-7E2E-3D69-8DC7-16D8FA0AA851',
        'Writable': True, 'WritableMedia': True, 'WritableVolume': True, 'FreeSpace': 8*1024**3}
if mode == 'wrong': info['VolumeUUID'] = 'wrong-volume'
if mode == 'unmounted': info.pop('MountPoint')
if mode == 'readonly': info['WritableVolume'] = False
if mode == 'full': info['FreeSpace'] = 1024
sys.stdout.buffer.write(plistlib.dumps(info))
''')
        clt = self.base/'CLT'
        (clt/'Library/Developer/Frameworks/Testing.framework').mkdir(parents=True)
        (clt/'Library/Developer/Frameworks/_Testing_Foundation.framework/Versions/A/Modules').mkdir(parents=True)
        self.executable('xcode-select', '#!/bin/sh\nprintf "%s\\n" "$FAKE_CLT"\n')
        self.database = self.base/'copy.rehearsal.sqlite'
        with sqlite3.connect(self.database) as db:
            db.executescript("""CREATE TABLE grdb_migrations(identifier TEXT PRIMARY KEY);
                INSERT INTO grdb_migrations VALUES ('v1');
                CREATE TABLE game_event(id INTEGER PRIMARY KEY, payload TEXT);
                INSERT INTO game_event VALUES (1, 'keep');
                CREATE TABLE child(parent INTEGER REFERENCES game_event(id));
                INSERT INTO child VALUES (1);
                CREATE TABLE xp_event(xp REAL); INSERT INTO xp_event VALUES (12.5);
                CREATE TABLE exercise_template(id TEXT PRIMARY KEY, title TEXT, fetched_at DOUBLE);
                INSERT INTO exercise_template VALUES ('AAAA0001', 'Bench', 1767000000.1234567),
                    ('own-1', 'Two' || char(10) || 'lines', 1767000000.5);""")
        self.work = self.base/'work directory'
        self.log = self.base/'calls.jsonl'
        self.env = dict(os.environ, PATH=str(self.bin)+os.pathsep+os.environ['PATH'],
                        CALL_LOG=str(self.log), FAKE_CLT=str(clt),
                        OLD_BUILD=str(self.base/'old build'), PYTHONDONTWRITEBYTECODE='1')
        self.env.pop('DATABASE_PATH', None)
        self.env.pop('IRONROAD_REHEARSAL_JOBS', None)

    def executable(self, name, contents):
        path = self.bin/name; path.write_text(contents); path.chmod(0o755)

    def run_script(self, *args, mode='', database=None, work=True):
        argv = ['bash', str(self.repo/'tools/scripts/rehearse-sqlite-migrations.sh'),
                str(database or self.database), '--confirm-disposable-copy']
        if work: argv += ['--work-dir', str(self.work)]
        return subprocess.run(argv+list(args), cwd=self.base,
                              env=dict(self.env, FAIL_MODE=mode), text=True,
                              stdin=subprocess.DEVNULL, capture_output=True, timeout=busy_timeout(20))

    def calls(self):
        return [json.loads(line) for line in self.log.read_text().splitlines()] if self.log.exists() else []

    def fingerprint(self):
        return hashlib.sha256(self.database.read_bytes()).hexdigest()

    def test_missing_or_relative_work_directory_stops_before_swift(self):
        before = self.fingerprint()
        for args in [[], ['--work-dir', 'relative'], ['--work-dir']]:
            with self.subTest(args=args):
                result = self.run_script(*args, work=False)
                self.assertEqual(result.returncode, 64, result.stderr)
                self.assertEqual(self.calls(), [])
                self.assertEqual(self.fingerprint(), before)

    def test_external_storage_failure_stops_before_directory_creation_or_swift(self):
        if not self.base.is_relative_to('/Volumes/2TB_SSD_Storage'):
            self.skipTest('External-volume guard requires the SSD test TMPDIR')
        original = self.database.read_bytes()
        for mode in ['missing', 'wrong', 'unmounted', 'readonly', 'full']:
            with self.subTest(mode=mode):
                self.work = self.base/('rejected '+mode)
                self.env['SSD_MODE'] = mode
                self.log.unlink(missing_ok=True)
                self.database.write_bytes(original)
                result = self.run_script()
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(self.work.exists())
                self.assertEqual(self.calls(), [])
                self.assertEqual(self.database.read_bytes(), original)

    def test_output_symlinks_cannot_redirect_storage_outside_work_directory(self):
        before = self.fingerprint()
        for name in ['build', 'cache', 'module-cache', 'tmp', 'config', 'security']:
            with self.subTest(name=name):
                self.work = self.base/('work '+name); self.work.mkdir()
                escaped = self.base/('outside '+name); escaped.mkdir()
                (self.work/name).symlink_to(escaped, target_is_directory=True)
                self.log.unlink(missing_ok=True)
                result = self.run_script()
                self.assertEqual(result.returncode, 69, result.stderr)
                self.assertEqual(self.calls(), [])
                self.assertEqual(list(escaped.iterdir()), [])
                self.assertEqual(self.fingerprint(), before)

    def test_ssd_path_resolving_off_volume_stops_before_mkdir(self):
        if not self.base.is_relative_to('/Volumes/2TB_SSD_Storage'):
            self.skipTest('External-volume guard requires the SSD test TMPDIR')
        self.work.symlink_to('/', target_is_directory=True)
        # A regressed guard records the attempted mkdir without writing outside
        # this fixture, especially not to the internal disk.
        audit = self.base/'mkdir-called'
        self.env['MKDIR_AUDIT'] = str(audit)
        self.executable('mkdir', '#!/usr/bin/env python3\nimport os, pathlib, sys\npathlib.Path(os.environ["MKDIR_AUDIT"]).touch()\nsys.exit(77)\n')
        result = self.run_script()
        self.assertEqual(result.returncode, 69, result.stderr)
        self.assertFalse(audit.exists())
        self.assertEqual(self.calls(), [])

    def test_all_compiler_storage_is_explicit_and_paths_with_spaces_survive(self):
        result = self.run_script()
        self.assertEqual(result.returncode, 0, result.stdout+result.stderr)
        calls = self.calls()
        self.assertEqual([c['args'][0] for c in calls], ['test', 'run', 'build', '-I', 'run'])
        for call in calls:
            args = call['args']
            for key in ['TMPDIR', 'XDG_CACHE_HOME', 'CLANG_MODULE_CACHE_PATH', 'SWIFTPM_MODULECACHE_OVERRIDE']:
                self.assertTrue(Path(call['env'][key]).is_relative_to(self.work), (key, call))
            if '-e' not in args:
                self.assertIn('--jobs', args)
                self.assertIn(args[args.index('--jobs')+1], ['2', str(os.cpu_count())])
                # Swift 6.4 defaults to Swift Build, which writes no build plan.
                self.assertIn('--build-system', args)
                self.assertEqual(args[args.index('--build-system')+1], 'native')
                for flag in ['--scratch-path', '--cache-path', '--config-path', '--security-path']:
                    self.assertTrue(Path(args[args.index(flag)+1]).is_relative_to(self.work), args)
            self.assertTrue(any('module-cache' in a or 'fmodules-cache-path=' in a for a in args), args)
        self.assertIn('-disable-cross-import-overlays', calls[0]['args'])
        self.assertIn('Build: '+str(self.work/'build'), result.stdout)
        self.assertIn('Temporary: '+str(self.work/'tmp'), result.stdout)
        repl = calls[3]['args']
        scratch = Path(calls[0]['args'][calls[0]['args'].index('--scratch-path')+1])
        self.assertIn(str(scratch/'arm64-apple-macosx/debug/Modules'), repl)
        for path in [scratch/'checkouts/csqlite/include/module.modulemap',
                     scratch/'out/Intermediates.noindex/GeneratedModuleMaps/CNIOAtomics.modulemap']:
            index = repl.index('-fmodule-map-file='+str(path))
            self.assertEqual(repl[index-1], '-Xcc')
        self.assertFalse(any('/unused/Tests/' in arg for arg in repl))
        with sqlite3.connect(self.database) as db:
            self.assertEqual(db.execute('SELECT identifier FROM grdb_migrations ORDER BY rowid').fetchall(), [('v1',), ('v2',)])
            self.assertEqual(db.execute('SELECT payload FROM game_event').fetchone(), ('keep',))

    def sysctl(self, memory, cpus):
        self.executable('sysctl', '#!/bin/sh\ncase "$2" in hw.memsize) echo %d;; hw.logicalcpu) echo %d;; esac\n' % (memory, cpus))

    def jobs_used(self, result):
        self.assertEqual(result.returncode, 0, result.stdout+result.stderr)
        args = self.calls()[0]['args']
        return args[args.index('--jobs')+1]

    def test_job_count_follows_memory_and_can_be_overridden(self):
        self.sysctl(48*1024**3, 18)
        result = self.run_script()
        self.assertEqual(self.jobs_used(result), '18')
        self.assertIn('Compiler jobs: 18', result.stdout)
        self.sysctl(16*1024**3, 8)
        self.log.unlink()
        self.database_reset()
        self.assertEqual(self.jobs_used(self.run_script()), '2')
        self.env['IRONROAD_REHEARSAL_JOBS'] = '5'
        self.log.unlink()
        self.database_reset()
        self.assertEqual(self.jobs_used(self.run_script()), '5')
        self.env['IRONROAD_REHEARSAL_JOBS'] = 'many'
        self.assertEqual(self.run_script().returncode, 64)

    def database_reset(self):
        with sqlite3.connect(self.database) as db:
            db.execute("DELETE FROM grdb_migrations WHERE identifier='v2'")

    def test_package_cache_is_shared_but_build_output_is_per_work_directory(self):
        cache = self.base/'shared package cache'
        caches = []
        for name in ['attempt one', 'attempt two']:
            self.work = self.base/name
            self.log.unlink(missing_ok=True)
            self.database_reset()
            result = self.run_script('--package-cache', str(cache))
            self.assertEqual(result.returncode, 0, result.stdout+result.stderr)
            self.assertIn('SwiftPM cache: '+str(cache), result.stdout)
            for call in self.calls():
                args = call['args']
                if '--cache-path' in args:
                    self.assertEqual(args[args.index('--cache-path')+1], str(cache))
                    self.assertTrue(Path(args[args.index('--scratch-path')+1]).is_relative_to(self.work))
            caches.append(cache.exists())
        self.assertEqual(caches, [True, True])
        self.assertFalse((self.base/'attempt one/cache/swiftpm').exists() and
                         any((self.base/'attempt one/cache/swiftpm').iterdir()))

    def test_package_cache_must_be_absolute_and_on_the_ssd_with_an_ssd_work_directory(self):
        before = self.fingerprint()
        for bad in ['relative', '/']:
            with self.subTest(bad=bad):
                self.assertEqual(self.run_script('--package-cache', bad).returncode, 64)
        if self.base.is_relative_to('/Volumes/2TB_SSD_Storage'):
            internal = Path(tempfile.mkdtemp(prefix='internal-cache-', dir='/private/tmp'))
            self.addCleanup(shutil.rmtree, internal, True)
            result = self.run_script('--package-cache', str(internal))
            self.assertEqual(result.returncode, 69, result.stderr)
            self.assertEqual(self.calls(), [])
            self.assertEqual(os.listdir(internal), [])
        self.assertEqual(self.fingerprint(), before)

    def test_closed_wal_copy_without_sidecars_can_be_rehearsed(self):
        with sqlite3.connect(self.database) as db:
            self.assertEqual(db.execute('PRAGMA journal_mode=WAL').fetchone(), ('wal',))
        db.close()
        self.assertFalse(Path(str(self.database)+'-wal').exists())
        self.assertFalse(Path(str(self.database)+'-shm').exists())
        result = self.run_script()
        self.assertEqual(result.returncode, 0, result.stdout+result.stderr)
        self.assertIn('Migration rehearsal passed:', result.stdout)
        with sqlite3.connect(self.database) as db:
            self.assertEqual(db.execute('SELECT identifier FROM grdb_migrations ORDER BY rowid').fetchall(), [('v1',), ('v2',)])
            self.assertEqual(db.execute('SELECT payload FROM game_event').fetchone(), ('keep',))

    def test_inspection_connections_refuse_sql_writes(self):
        before = self.fingerprint()
        self.env['REAL_SQLITE'] = shutil.which('sqlite3')
        # Inject an accidental write into the first inspection query, then let
        # the real SQLite CLI enforce the connection's query-only policy.
        self.executable('sqlite3', r'''#!/usr/bin/env python3
import os, sys
args = sys.argv[1:]
if args[-1] == 'PRAGMA integrity_check;':
    args[-1] += " UPDATE game_event SET payload='unexpected';"
os.execv(os.environ['REAL_SQLITE'], [os.environ['REAL_SQLITE'], *args])
''')
        result = self.run_script()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.calls(), [])
        self.assertEqual(self.fingerprint(), before)

    def test_configured_database_symlink_and_open_copy_are_refused(self):
        before = self.fingerprint()
        self.env['DATABASE_PATH'] = str(self.database)
        self.assertEqual(self.run_script().returncode, 64)
        self.env.pop('DATABASE_PATH')
        link = self.base/'link.rehearsal.sqlite'; link.symlink_to(self.database)
        self.assertEqual(self.run_script(database=link).returncode, 64)
        self.executable('lsof', '#!/bin/sh\nexit 0\n')
        self.assertEqual(self.run_script().returncode, 75)
        self.assertEqual(self.calls(), [])
        self.assertEqual(self.fingerprint(), before)

    def test_import_and_migration_failures_never_report_success_or_delete_copy(self):
        before = self.fingerprint()
        for mode in ['import', 'migration']:
            with self.subTest(mode=mode):
                result = self.run_script(mode=mode)
                self.assertEqual(result.returncode, 70, result.stderr)
                self.assertNotIn('Migration rehearsal passed:', result.stdout)
                self.assertEqual(self.fingerprint(), before)
                self.assertNotIn('--print-migrations', self.calls()[-1]['args'])

    def test_missing_build_plan_stops_before_migration(self):
        before = self.fingerprint()
        result = self.run_script(mode='missing-plan')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('module map', result.stderr.lower())
        self.assertEqual([c['args'][0] for c in self.calls()], ['test', 'run', 'build'])
        self.assertEqual(self.fingerprint(), before)

    def test_repl_library_failure_is_visible_and_stops_before_migration(self):
        before = self.fingerprint()
        result = self.run_script(mode='repl-build')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual([c['args'][0] for c in self.calls()], ['test', 'run'])
        self.assertEqual(self.fingerprint(), before)

    def test_failed_focused_tests_stop_before_repl(self):
        before = self.fingerprint()
        result = self.run_script(mode='test')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual([c['args'][0] for c in self.calls()], ['test'])
        self.assertEqual(self.fingerprint(), before)

    def test_protected_row_content_foreign_keys_and_ledger_are_still_enforced(self):
        original = self.database.read_bytes()
        for mode in ['fingerprint', 'foreign-key', 'ledger']:
            with self.subTest(mode=mode):
                self.database.write_bytes(original)
                result = self.run_script(mode=mode)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn({'fingerprint': 'Protected data changed', 'foreign-key': 'foreign_key_check failed',
                               'ledger': 'Unexpected migration ledger'}[mode], result.stderr)
                self.assertNotIn('Migration rehearsal passed:', result.stdout)
                self.assertTrue(self.database.is_file())

    def test_no_exercise_may_change_while_only_migrations_run(self):
        original = self.database.read_bytes()
        for mode in ['exercise-renamed', 'exercise-dated', 'exercise-added', 'exercise-swapped']:
            with self.subTest(mode=mode):
                self.database.write_bytes(original)
                result = self.run_script(mode=mode)
                self.assertEqual(result.returncode, 65, result.stdout+result.stderr)
                self.assertIn('Protected data changed in exercise_template (before 2:', result.stderr)

    def test_a_migration_may_give_the_exercises_a_new_column(self):
        result = self.run_script(mode='exercise-column')
        self.assertEqual(result.returncode, 0, result.stdout+result.stderr)


@unittest.skipUnless(shutil.which('sqlite3'), 'SQLite CLI is required')
class TerminalInputTests(unittest.TestCase):
    def test_rehearsal_tests_ignore_an_open_stdin(self):
        # make -C tools update runs these tests from a Terminal tab. On 2 October 2026 the
        # fake Swift waited on that open input until every rehearsal call timed out.
        name = ('test_rehearse_sqlite_migrations.MigrationRehearsalTests.'
                'test_job_count_follows_memory_and_can_be_overridden')
        read_end, write_end = os.pipe()
        self.addCleanup(os.close, write_end)
        try:
            child = subprocess.run([sys.executable, '-B', '-m', 'unittest', name],
                                   cwd=Path(__file__).parent, stdin=read_end,
                                   capture_output=True, text=True, timeout=busy_timeout(120))
        finally:
            os.close(read_end)
        self.assertEqual(child.returncode, 0, child.stderr)


if __name__ == '__main__':
    unittest.main()
