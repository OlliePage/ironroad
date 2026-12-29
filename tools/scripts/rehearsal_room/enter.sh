#!/bin/bash
#
# Start a program of one server image in a place of its own on the rehearsal
# machine: that image's files and nobody else's, one copy of the database at
# /data, no network but its own loopback, and the image's own user.
#
# `inside.py` runs this under `unshare --net --mount`, with only the settings
# the server is to have. Each step becomes the next, so the process that
# `inside.py` started is the server itself, and hears when it should stop.
#
# Usage: enter.sh ROOT DATA PROGRAM [ARGUMENT ...]

set -euo pipefail

root=$1
data=$2
shift 2

# Nothing mounted from here on is seen outside, and it goes when the program ends.
mount --make-rprivate /
mkdir -p "$root/data" "$root/dev" "$root/proc"
mount --bind "$data" "$root/data"
mount --rbind /dev "$root/dev"
mount -t proc proc "$root/proc"
ip link set lo up

exec chroot --userspec=10001:10001 "$root" /bin/sh -c 'cd /app && exec "$@"' sh "$@"
