#!/usr/bin/env python3
"""Preserve applied history while appending newly registered GRDB migrations."""
import sys


def expected_applied_identifiers(before, registered):
    if not registered or len(set(registered)) != len(registered):
        raise ValueError('The registered migration ledger is empty or contains duplicates.')
    if len(set(before)) != len(before):
        raise ValueError('The source migration ledger contains duplicates.')
    if set(before) - set(registered):
        raise ValueError('The source migration ledger contains an unregistered migration.')
    applied = set(before)
    return [*before, *(identifier for identifier in registered if identifier not in applied)]


def main():
    if len(sys.argv) != 3:
        print('Usage: migration_ledger.py BEFORE_IDENTIFIERS REGISTERED_IDENTIFIERS', file=sys.stderr)
        return 64
    try:
        expected = expected_applied_identifiers(sys.argv[1].splitlines(), sys.argv[2].splitlines())
    except ValueError as error:
        print(error, file=sys.stderr)
        return 65
    print('\n'.join(expected))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
