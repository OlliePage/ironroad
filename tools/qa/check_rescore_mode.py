#!/usr/bin/env python3
"""Prove the built administrative entrypoint using a disposable database."""
import argparse
import json
import os
from pathlib import Path
import socket
import sqlite3
import subprocess
import tempfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary', required=True, type=Path)
    args = parser.parse_args()
    binary = args.binary.resolve(strict=True)
    with tempfile.TemporaryDirectory(prefix='ironroad-rescore-proof-') as directory, socket.socket() as port_guard:
        port_guard.bind(('127.0.0.1', 0))
        port_guard.listen()
        database = Path(directory) / 'administration.sqlite'
        environment = os.environ.copy()
        environment.update(
            DATABASE_PATH=str(database), HOST='127.0.0.1', PORT=str(port_guard.getsockname()[1]),
            HEVY_API_KEY='qa-unused-source-key',
            HEVY_WEBHOOK_SECRET='Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8',
            READ_API_KEY='qa-read-1234567890abcdefghijklmnopqrstuv',
            APP_WRITE_API_KEY='qa-write-1234567890abcdefghijklmnopqrstuv',
            NOTIFICATION_WRITE_API_KEY='qa-notify-1234567890abcdefghijklmnopqrstuv',
            BODY_MASS_KG='80', PUSH_ENABLED='false', LOG_LEVEL='critical')

        def run(arguments, expected):
            result = subprocess.run([str(binary), *arguments], env=environment,
                                    capture_output=True, text=True, timeout=10)
            assert result.returncode == expected, f'Expected exit {expected}; received {result.returncode}'
            return result.stdout

        invalid = [
            ['rescore'], ['rescore', '--to', '999', '--operation', 'check'],
            ['rescore', '--to', '2', '--operation', 'bad/id'], ['--print-migrations', 'extra']]
        for invocation in invalid:
            run(invocation, 64)
            assert not database.exists(), 'Invalid invocation created the database'
        invocation = ['rescore', '--to', '2', '--operation', 'w7-process-proof']
        original = json.loads(run(invocation, 0))
        assert original['schemaVersion'] == 1 and original['runID'] > 0
        assert original['workoutsReplayed'] == 0 and original['levelsChanged'] == {}
        assert json.loads(run(invocation, 0)) == original
        run(['rescore', '--to', '1', '--operation', 'w7-process-proof'], 65)
        with sqlite3.connect(database) as connection:
            assert connection.execute('SELECT COUNT(*) FROM projection_run').fetchone()[0] == 1
            assert connection.execute('PRAGMA foreign_key_check').fetchall() == []
        print(json.dumps(dict(invalidInvocations=len(invalid), invalidExit=64,
            databaseCreatedByInvalidArgs=False, validReceipt=original,
            repeatSameReceipt=True, conflictExit=65, projectionRuns=1,
            foreignKeyViolations=0, configuredListenerPortHeldThroughout=True), sort_keys=True))


if __name__ == '__main__':
    main()
