#!/usr/bin/env bash
#
# Shut down what a QA session leaves running: the QA server, and the Linux
# container VM if one was started to reproduce CI locally.
#
# This stops processes. It deletes nothing — no database, no clock, no
# fixtures, no qa.env, no certificate. Wiping QA state is `ironroad-qa reset`,
# which is a separate, deliberate act with its own safety gate; conflating the
# two would make "tidy up after myself" capable of destroying a speedrun.
#
# The QA server is found through its own pidfile (`tools/qa/data/server.pid`), the
# same file `reset` consults. A pidfile can outlive the process that wrote it,
# and PIDs are recycled, so the pid is never signalled on the strength of the
# file alone: `ps` must confirm the process is actually an ironroad-qa-server
# before anything is sent to it. Killing a stranger's process because a stale
# file named its number would be a far worse bug than failing to stop a
# server.
#
#     tools/scripts/qa-teardown.sh                # server, and the VM if idle
#     tools/scripts/qa-teardown.sh --keep-docker  # server only
#
# Both steps are idempotent: nothing running is not an error, and the script
# says so rather than failing.

set -euo pipefail

keep_docker=false
for argument in "$@"; do
    case "$argument" in
        --keep-docker) keep_docker=true ;;
        -h|--help)
            sed -n '2,22p' "$0" | sed 's/^#\{1,2\} \{0,1\}//'
            exit 0
            ;;
        *)
            echo "Unknown argument: $argument" >&2
            echo "Usage: $0 [--keep-docker]" >&2
            exit 64 # EX_USAGE
            ;;
    esac
done

repository_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
pidfile="${QA_DATA_DIR:-$repository_root/qa/data}/server.pid"
process_pattern='ironroad-qa-server'

# Returns 0 when $1 is a live process whose command line is the QA server.
is_qa_server() {
    local pid="$1"
    local command
    command="$(ps -p "$pid" -o command= 2>/dev/null || true)"
    [[ -n "$command" && "$command" == *"$process_pattern"* ]]
}

# Sends SIGTERM and waits up to ~10s for the process to go. SIGTERM rather
# than SIGKILL: the server drains in-flight ingest and removes its own pidfile
# on a clean shutdown, and a killed server leaves both behind.
stop_pid() {
    local pid="$1"
    kill -TERM "$pid" 2>/dev/null || true
    for _ in $(seq 1 20); do
        if ! kill -0 "$pid" 2>/dev/null; then
            return 0
        fi
        sleep 0.5
    done
    return 1
}

echo "== QA server =="
stopped_pid=""

if [[ -f "$pidfile" ]]; then
    # The pidfile is JSON: {"processID":1234,"port":8443}
    recorded_pid="$(grep -o '"processID"[[:space:]]*:[[:space:]]*[0-9]\{1,\}' "$pidfile" \
        | grep -o '[0-9]\{1,\}' || true)"
    if [[ -z "$recorded_pid" ]]; then
        echo "  $pidfile exists but names no process id; ignoring it."
    elif ! is_qa_server "$recorded_pid"; then
        echo "  $pidfile names pid $recorded_pid, which is not a running QA server."
        echo "  Leaving that process alone — a recycled pid must never be signalled."
    else
        if stop_pid "$recorded_pid"; then
            echo "  Stopped pid $recorded_pid (from the pidfile)."
            stopped_pid="$recorded_pid"
        else
            echo "  pid $recorded_pid did not exit within 10s of SIGTERM." >&2
            echo "  Investigate before forcing it: a stuck server may be mid-write." >&2
            exit 75 # EX_TEMPFAIL
        fi
    fi
else
    echo "  No pidfile at $pidfile."
fi

# A server started without writing a pidfile, or one whose pidfile was
# removed, still holds the port. Sweep for any remaining match so the script's
# promise ("nothing is left running") is true rather than merely likely.
remaining="$(pgrep -f "$process_pattern" 2>/dev/null || true)"
for pid in $remaining; do
    [[ "$pid" == "$stopped_pid" ]] && continue
    is_qa_server "$pid" || continue
    if stop_pid "$pid"; then
        echo "  Stopped pid $pid (found by name, not in the pidfile)."
    else
        echo "  pid $pid did not exit within 10s of SIGTERM." >&2
        exit 75
    fi
done

if [[ -z "$stopped_pid" && -z "$remaining" ]]; then
    echo "  Nothing running."
fi

echo "== Linux container VM =="
if [[ "$keep_docker" == true ]]; then
    echo "  Left running (--keep-docker)."
elif ! command -v colima >/dev/null 2>&1; then
    echo "  colima is not installed; nothing to stop."
elif ! colima status >/dev/null 2>&1; then
    echo "  Not running."
else
    # Only this repository's CI reproduction should be shut down. If anything
    # else is using the daemon, stopping the VM would take that with it.
    running_containers="$(docker ps --quiet 2>/dev/null | wc -l | tr -d ' ')"
    if [[ "$running_containers" != "0" ]]; then
        echo "  $running_containers container(s) still running; leaving the VM up."
        echo "  Stop them first, or run: colima stop"
    else
        colima stop >/dev/null 2>&1
        echo "  Stopped."
    fi
fi

echo
echo "QA state on disk is untouched. To wipe it: ironroad-qa reset"
