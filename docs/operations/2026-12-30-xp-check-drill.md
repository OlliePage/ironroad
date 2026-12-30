# When an XP check is late

Run `python3 tools/scripts/xp_check_drill.py` in the top folder. The drill uses two made-up accounts in memory. It takes no credentials, database path or connection. It exits with an error if either incident fails to raise or clear the local alarm.

| Event | Expected observation |
| --- | --- |
| Both accounts checked on startup | Clear |
| First account misses a day, then saves a workout | One overdue full comparison even though the change was checked one second ago |
| Its daily check completes | Clear |
| The second account differs by 2 XP on the same skill twice | One persistent difference |
| The figures agree again | Clear |

The exercise uses a 25-hour allowance for a daily comparison and two consecutive checks for persistence. Both are trial settings. The [existing release check](../../tools/scripts/snapshot_rehearsal.py) still rejects a single difference greater than 1 XP. The test runs its SQL on the same in-memory tables.

## Reading the result

Each line records counts and elapsed seconds. `different` counts account and skill pairs outside the 1 XP tolerance in the latest comparison. `persistent` counts pairs outside tolerance in both of the latest two comparisons for that account. Closed accounts are excluded. A partial or ambiguous latest batch raises `incomplete`.

`oldest_good_seconds` is the longest wait among accounts with a complete, agreeing check. `oldest_good_full_seconds` uses only startup and daily checks because only they compare fading. Ages are null if none qualified. An account with no good full comparison counts towards `missing_full`. One beyond the allowance counts towards `overdue`.

The input shape follows [SQLiteXPLogs](../../game/sources/IronroadPersistence/SQLiteXPLogs.swift), which writes all fifteen skills with one timestamp per account. [XPLogs](../../game/sources/IronroadServer/XPLogs.swift) defines the three occasions and the tolerance. Recheck the drill when the skill list or those rules change.

## What remains

This is an offline rehearsal. It cannot prove a workout was submitted, how long its award took, whether an alert reached anyone or whether a backup can restore a reward. Before using these decisions for live monitoring, measure the normal startup and daily cadence, account creation grace period and query cost. Then exercise a deliberate delay and recovery against a private test alert destination. Record both deliveries using counts and ages alone.
