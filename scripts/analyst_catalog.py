#!/usr/bin/env python3
"""Generate a metadata-only Markdown catalogue from a migrated SQLite database."""
import argparse
from pathlib import Path
import sqlite3
from analyst_export import schema_metadata, quote


def render(source):
    metadata = schema_metadata(source)
    out = ['# Source schema reference', '',
           'Generated from a fully migrated SQLite schema; no row data is included.',
           'Types and foreign keys below are physical declarations, not a guarantee of logical ownership.',
           'See [schema audit](schema-audit.md) for business meaning and missing account-key relationships.', '',
           f'{len(metadata)} tables including the migration ledger.', '',
           'NULL semantics depend on the field; unknown values must not be assumed to be zero.', '']
    for table in metadata:
        name=table['name']; out += [f'## {name}', '', '| Column | Declared type | NOT NULL | Primary-key position |', '|---|---|---|---|']
        for col in table['columns']:
            out.append(f"| `{col['name']}` | {col['type']} | {'yes' if col['notnull'] else 'no'} | {col['pk'] or '—'} |")
        out += ['']
        if table['foreign_keys']:
            out += ['Declared foreign-key columns (same constraint number means a composite key):', '']
            for fk in table['foreign_keys']:
                out.append(f"- FK {fk['id']}: `{fk['from']}` → `{fk['table']}.{fk['to'] or '(parent primary key)'}`")
            out += ['']
        else:
            out += ['No declared foreign keys. Logical joins require the audit/data dictionary.', '']
    return '\n'.join(out)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source');parser.add_argument('--output')
    args=parser.parse_args()
    source=Path(args.source or input('Migrated SQLite path: ').strip()).expanduser().resolve(strict=True)
    output=Path(args.output or input('New catalogue Markdown path: ').strip()).expanduser()
    with sqlite3.connect(source.as_uri()+'?mode=ro',uri=True) as db:
        db.row_factory=sqlite3.Row;db.execute('PRAGMA query_only=ON');db.execute('BEGIN')
        text=render(db)
    with output.open('x') as stream: stream.write(text+'\n')
    print('Wrote schema metadata catalogue:',output)

if __name__=='__main__': main()
