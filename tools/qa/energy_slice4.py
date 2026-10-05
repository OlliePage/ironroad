"""Pure contracts for disposable slice4 QA; never reads credentials or writes state."""
import datetime as dt
import uuid


def rfc3339(unix_seconds):
    return dt.datetime.fromtimestamp(unix_seconds, dt.timezone.utc).isoformat(timespec='milliseconds').replace('+00:00', 'Z')


def snapshot_payload(balance, cursor, now, anchor, phase):
    return dict(schemaVersion=1, snapshotID=str(uuid.uuid4()),
                storeInstanceID='qa-slice4-cache-' + phase, ledgerRevision=0,
                energyRulesVersion=1, balance=balance, asOf=rfc3339(now),
                workoutCursor=cursor, passiveAnchor=rfc3339(anchor))


def lower_attestation(challenge, now):
    return dict(schemaVersion=1, formulaVersion=challenge['formulaVersion'],
                evidenceVersion=challenge['evidenceVersion'], workoutID=challenge['workoutID'],
                challenge=challenge['challenge'], preWorkoutBalance=7,
                energyRulesVersion=challenge['energyRulesVersion'],
                storeInstanceID='qa-slice4-lower-attestation', ledgerRevision=0,
                workoutCursor=challenge['requiredDebitCursor'], computedAt=now - 978307200,
                evidenceStatus='complete')


def assert_timeline(snapshot, late_end, target_start, target_end, wall_now):
    assert snapshot < late_end < target_start < target_end <= wall_now


def original_score(row):
    return {key: value for key, value in row.items() if key.startswith('scored_')}


def assert_levels(before, after):
    old = {x['skill']: x['level'] for x in before}
    new = {x['skill']: x['level'] for x in after}
    assert old.keys() == new.keys(), 'Canonical skill set changed'
    assert all(new[skill] >= level for skill, level in old.items()), 'A shown level fell'
