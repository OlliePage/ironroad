#!/usr/bin/env python3
"""Create a private, account-scoped SQLite reporting database for DataGrip.

Run without arguments for prompts. Source access is read-only. Existing output
files are never overwritten; use a fresh filename for each refresh.
"""
import argparse
from datetime import datetime, timezone
import hashlib
import json
import math
import os
from pathlib import Path
import sqlite3
import sys
import tempfile

from analyst_export_schema import TABLES, columns


def quote(name):
    return '"' + name.replace('"', '""') + '"'


def checked(value):
    if isinstance(value,float) and not math.isfinite(value):
        raise ValueError("Non-finite source measure")
    return value


def utc(value):
    if value is None:
        return None
    if not isinstance(value, (int, float)) or not math.isfinite(value):
        raise ValueError('Invalid source timestamp')
    return datetime.fromtimestamp(value, timezone.utc).isoformat(timespec='microseconds').replace('+00:00', 'Z')


def schema_metadata(source):
    result = []
    for row in source.execute("SELECT name FROM sqlite_schema WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name"):
        name = row[0]
        result.append({'name': name,
                       'columns': [dict(r) for r in source.execute('PRAGMA table_xinfo(' + quote(name) + ')')],
                       'foreign_keys': [dict(r) for r in source.execute('PRAGMA foreign_key_list(' + quote(name) + ')')]})
    return result


def select_expression(table, source_column):
    if source_column == '__entity_type':
        return """CASE
          WHEN EXISTS (SELECT 1 FROM activity a WHERE a.user_id=workout_log.user_id AND a.activity_id=workout_log.workout_id) THEN 'canonical_activity'
          WHEN EXISTS (SELECT 1 FROM derived_award d WHERE d.user_id=workout_log.user_id AND d.award_id=workout_log.workout_id) THEN 'derived_award'
          WHEN EXISTS (SELECT 1 FROM workout_scoring_input i WHERE i.user_id=workout_log.user_id AND i.workout_id=workout_log.workout_id) THEN 'scored_workout'
          ELSE 'legacy_unclassified' END"""
    return quote(source_column)


def make_table(db, table):
    keys = table.primary_key.split(',')
    definitions = [quote(name) + ' ' + kind.rstrip('@') + (' NOT NULL' if name in keys else '')
                   for _, name, kind in columns(table)]
    definitions.append('PRIMARY KEY (' + ','.join(map(quote, keys)) + ')')
    definitions.append('FOREIGN KEY (account_id) REFERENCES accounts(account_id)')
    for child, parent, target in table.foreign_keys:
        definitions.append('FOREIGN KEY (' + child + ') REFERENCES ' + quote(parent) + '(' + target + ')')
    db.execute('CREATE TABLE ' + quote(table.name) + '(' + ','.join(definitions) + ')')
    # Child FK lookup indexes aid joins as well as DataGrip navigation.
    for index, (child, _, _) in enumerate(table.foreign_keys):
        if not table.primary_key.startswith(child):
            db.execute(f'CREATE INDEX {quote(table.name + "_join_" + str(index))} ON {quote(table.name)}({child})')


def make_dictionary(db, metadata):
    db.executescript('''
        CREATE TABLE export_manifest(key TEXT PRIMARY KEY, value TEXT NOT NULL);
        CREATE TABLE table_dictionary(table_name TEXT PRIMARY KEY, source_table TEXT NOT NULL,
            row_grain TEXT NOT NULL, meaning TEXT NOT NULL, exported_row_count INTEGER NOT NULL);
        CREATE TABLE column_dictionary(table_name TEXT NOT NULL, column_name TEXT NOT NULL,
            source_column TEXT NOT NULL, data_type TEXT NOT NULL, unit TEXT,
            meaning TEXT NOT NULL, primary_key_position INTEGER NOT NULL,
            PRIMARY KEY(table_name,column_name), FOREIGN KEY(table_name) REFERENCES table_dictionary(table_name));
        CREATE TABLE source_table_dictionary(table_name TEXT PRIMARY KEY, export_status TEXT NOT NULL);
        CREATE TABLE source_column_dictionary(table_name TEXT NOT NULL, column_name TEXT NOT NULL,
            declared_type TEXT NOT NULL, is_not_null INTEGER NOT NULL, primary_key_position INTEGER NOT NULL,
            PRIMARY KEY(table_name,column_name), FOREIGN KEY(table_name) REFERENCES source_table_dictionary(table_name));
        CREATE TABLE source_foreign_key_dictionary(table_name TEXT NOT NULL, constraint_id INTEGER NOT NULL,
            column_position INTEGER NOT NULL, source_column TEXT, referenced_table TEXT NOT NULL, referenced_column TEXT,
            PRIMARY KEY(table_name,constraint_id,column_position));
    ''')
    mapped = {t.source for t in TABLES}
    for table in metadata:
        status = 'allowlisted columns only' if table['name'] in mapped else 'catalogued only; row data not exported'
        db.execute('INSERT INTO source_table_dictionary VALUES (?,?)', (table['name'], status))
        for col in table['columns']:
            db.execute('INSERT INTO source_column_dictionary VALUES (?,?,?,?,?)',
                       (table['name'], col['name'], col['type'], col['notnull'], col['pk']))
        for fk in table['foreign_keys']:
            db.execute('INSERT INTO source_foreign_key_dictionary VALUES (?,?,?,?,?,?)',
                       (table['name'], fk['id'], fk['seq'], fk['from'], fk['table'], fk['to']))


def document_table(db, table, count):
    db.execute('INSERT INTO table_dictionary VALUES (?,?,?,?,?)',
               (table.name, table.source, table.grain, table.semantics, count))
    keys = table.primary_key.split(',')
    for source, name, kind in columns(table):
        unit = ('UTC ISO-8601' if kind.endswith('@') else
                'seconds' if name.endswith('_seconds') else
                'kg' if name.endswith('_kg') else 'metres' if name.endswith('_metres') else
                'XP' if 'xp' in name and kind.rstrip('@') in ('REAL','INTEGER') else '0-based index' if name.endswith('_index') else None)
        meaning = name.replace('_', ' ').capitalize() + '. ' + table.semantics
        if kind.endswith('@'):
            meaning += ' Converted from Unix seconds; NULL remains unknown/not applicable.'
        db.execute('INSERT INTO column_dictionary VALUES (?,?,?,?,?,?,?)',
                   (table.name, name, (select_expression(table,source) if source.startswith('__') else table.source + '.' + source), kind.rstrip('@'), unit,
                    meaning, keys.index(name) + 1 if name in keys else 0))


def extra_tables(db, source, account, include_inputs, receipts_available):
    db.execute('''CREATE TABLE energy_check_skill_totals(
        account_id TEXT NOT NULL, energy_check_id INTEGER NOT NULL, skill_code TEXT NOT NULL,
        account_raw_xp_before REAL NOT NULL, account_xp_before REAL NOT NULL, account_level_before INTEGER NOT NULL,
        account_raw_xp_after REAL NOT NULL, account_xp_after REAL NOT NULL, account_level_after INTEGER NOT NULL,
        level_protection_xp REAL NOT NULL, is_affected INTEGER NOT NULL,
        PRIMARY KEY(account_id,energy_check_id,skill_code),
        FOREIGN KEY(account_id,energy_check_id) REFERENCES energy_checks(account_id,energy_check_id))''')
    for row in source.execute('SELECT id,final_totals_json FROM recovery_energy_check WHERE user_id=?', (account,)):
        totals = json.loads(row['final_totals_json'])
        if totals.get('version') != 1:
            raise ValueError('Unsupported Energy check totals version')
        for entry in totals['skills']:
            values = [checked(entry[k]) for k in ('skill','beforeRaw','beforeTotal','beforeLevel','afterRaw','afterTotal','afterLevel','floorCredit','affected')]
            db.execute('INSERT INTO energy_check_skill_totals VALUES (?,?,?,?,?,?,?,?,?,?,?)', (account,row['id'],*values))
    db.execute('INSERT INTO table_dictionary VALUES (?,?,?,?,?)', ('energy_check_skill_totals','recovery_energy_check.final_totals_json',
               'one account skill total per accepted Energy check','Before/after account totals, including level protection. Not per-workout XP.',
               db.execute('SELECT COUNT(*) FROM energy_check_skill_totals').fetchone()[0]))
    if include_inputs:
        db.execute('''CREATE TABLE calculation_private_inputs(
            account_id TEXT NOT NULL, workout_id TEXT NOT NULL, scoring_input_json TEXT,
            source_workout_json TEXT, calculation_context_json TEXT, snapshot_json TEXT, intervening_debits_json TEXT,
            PRIMARY KEY(account_id,workout_id), FOREIGN KEY(account_id,workout_id) REFERENCES workout_calculations(account_id,workout_id))''')
        if receipts_available:
            for row in source.execute('''SELECT user_id,workout_id,scoring_input_json,source_workout_json,
                     calculation_context_json,snapshot_json,intervening_debits_json
                     FROM workout_calculation_receipt WHERE user_id=?''',(account,)):
                db.execute('INSERT INTO calculation_private_inputs VALUES (?,?,?,?,?,?,?)',tuple(row))
        db.execute('INSERT INTO table_dictionary VALUES (?,?,?,?,?)', ('calculation_private_inputs','workout_calculation_receipt',
                   'one restricted input bundle per initial calculation','Explicit opt-in: sensitive workout/body-mass/device provenance; keep private.',
                   db.execute('SELECT COUNT(*) FROM calculation_private_inputs').fetchone()[0]))


def document_auxiliary_tables(db):
    db.execute('INSERT INTO table_dictionary VALUES (?,?,?,?,?)',('accounts','account keys across exported facts',
               'one selected account','Account IDs are private source identifiers, not anonymised values.',1))
    for table, source, _, semantics, _ in db.execute('SELECT * FROM table_dictionary').fetchall():
        for row in db.execute('PRAGMA table_info('+quote(table)+')').fetchall():
            name, kind, key = row[1], row[2], row[5]
            unit = 'XP' if 'xp' in name and kind in ('REAL','INTEGER') else None
            db.execute('INSERT OR IGNORE INTO column_dictionary VALUES (?,?,?,?,?,?,?)',
                       (table,name,source,kind,unit,name.replace('_',' ').capitalize()+'. '+semantics,key))


def export(source_path, destination, account, include_inputs=False):
    source_path = Path(source_path).expanduser().resolve(strict=True)
    destination = Path(destination).expanduser().absolute()
    if not source_path.is_file() or destination.exists() or destination.is_symlink():
        raise ValueError('Source must be a file and destination must not already exist')
    if not destination.parent.is_dir():
        raise ValueError('Create the destination directory first')
    temp_path = None
    source = sqlite3.connect(source_path.as_uri() + '?mode=ro', uri=True, timeout=10)
    source.row_factory = sqlite3.Row
    try:
        source.execute('PRAGMA query_only=ON')
        source.execute('BEGIN')  # All metadata and rows come from one consistent snapshot, including WAL.
        metadata = schema_metadata(source)
        available = {t['name'] for t in metadata}
        receipt_tables = {t.source for t in TABLES if t.optional}
        if available & receipt_tables and not receipt_tables <= available:
            raise ValueError('Incomplete calculation-receipt schema')
        receipts_available = receipt_tables <= available
        if receipts_available and source.execute('SELECT 1 FROM workout_calculation_receipt WHERE user_id=? AND receipt_schema_version<>1 LIMIT 1',(account,)).fetchone():
            raise ValueError('Unsupported calculation receipt version')
        for table in TABLES:
            if not table.optional and table.source not in available:
                raise ValueError('Missing required source table: ' + table.source)
        if not source.execute('SELECT 1 FROM workout_log WHERE user_id=? LIMIT 1', (account,)).fetchone():
            raise ValueError('Account has no stored workouts; verify the account ID and source snapshot')
        handle, temp_path = tempfile.mkstemp(prefix='.analyst-',suffix='.sqlite',dir=destination.parent)
        os.close(handle)
        db = sqlite3.connect(temp_path)
        try:
            db.execute('PRAGMA foreign_keys=ON')
            db.execute('CREATE TABLE accounts(account_id TEXT PRIMARY KEY NOT NULL)')
            db.execute('INSERT INTO accounts VALUES (?)',(account,))
            make_dictionary(db, metadata)
            for table in TABLES:
                make_table(db, table)
                count = 0
                if table.source in available:
                    selected = ','.join(select_expression(table,c[0]) for c in columns(table))
                    query = 'SELECT ' + selected + ' FROM ' + quote(table.source) + ' WHERE user_id=?'
                    if table.where: query += ' AND (' + table.where + ')'
                    for row in source.execute(query,(account,)):
                        values = [utc(value) if kind.endswith('@') else checked(value) for value,(_,_,kind) in zip(row,columns(table))]
                        db.execute('INSERT INTO '+quote(table.name)+' VALUES ('+','.join('?' for _ in values)+')',values)
                        count += 1
                document_table(db, table, count)
            extra_tables(db, source, account, include_inputs, receipts_available)
            document_auxiliary_tables(db)
            migrations = [r[0] for r in source.execute('SELECT identifier FROM grdb_migrations ORDER BY identifier')]
            manifest = {'format_version':'1','exported_at_utc':utc(datetime.now(timezone.utc).timestamp()),
                        'source_file_name':source_path.name, 'source_schema_sha256':hashlib.sha256(json.dumps(metadata,sort_keys=True).encode()).hexdigest(),
                        'source_migrations':json.dumps(migrations),'account_id':account,
                        'receipt_capture_available':str(receipts_available).lower(),
                        'private_inputs_included':str(include_inputs).lower(),
                        'source_snapshot_freshness':'Export time is not backup time; verify backup provenance separately.',
                        'coverage':'Workouts, activities, Energy checks, history adjustments and new immutable calculations. Other domains catalogued only.',
                        'privacy':'Private account health/workout data. Not anonymised; do not publish row data.'}
            db.executemany('INSERT INTO export_manifest VALUES (?,?)',manifest.items())
            if db.execute('PRAGMA foreign_key_check').fetchall():
                raise ValueError('Export has inconsistent ownership or missing relationship targets')
            if db.execute('PRAGMA integrity_check').fetchone()[0] != 'ok':
                raise ValueError('Export integrity check failed')
            db.commit()
        finally:
            db.close()
        # Hard-link publication is atomic and refuses an existing destination.
        os.link(temp_path,destination)
        return destination
    finally:
        source.close()
        if temp_path is not None:
            Path(temp_path).unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source')
    parser.add_argument('--output')
    parser.add_argument('--account')
    parser.add_argument('--include-calculation-inputs',action='store_true',help='Include restricted raw calculation context, including body mass and device provenance.')
    args = parser.parse_args()
    try:
        source = args.source or input('Source SQLite snapshot path: ').strip()
        output = args.output or input('New analyst SQLite file path: ').strip()
        account = args.account or input('Exact account ID: ').strip()
        path = export(source,output,account,args.include_calculation_inputs)
        print('Created private analyst database:',path)
        return 0
    except (ValueError,OSError,sqlite3.Error,KeyError,TypeError,EOFError) as error:
        print('Export failed:',error,file=sys.stderr)
        return 1

if __name__ == '__main__':
    raise SystemExit(main())
