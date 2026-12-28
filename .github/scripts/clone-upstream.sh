#!/bin/bash
#
# clone-upstream.sh - git clone that survives short outages of the server
#
# Usage: clone-upstream.sh [git clone options] URL DIR
#
# git has no connect timeout, so a server that does not answer blocks the
# clone for more than two minutes. Cut each attempt short and try again.
#
# Optional environment:
#   CLONE_ATTEMPTS   how many times to try (default 6)
#   CLONE_TIMEOUT    seconds allowed per attempt (default 45)
#   CLONE_WAIT       seconds to wait after the first failure, one more
#                    CLONE_WAIT after each following one (default 15)

set -uo pipefail

ATTEMPTS=${CLONE_ATTEMPTS:-6}
TIMEOUT=${CLONE_TIMEOUT:-45}
WAIT=${CLONE_WAIT:-15}

dir=${!#}
if [ -e "$dir" ]; then
	echo "clone-upstream: $dir already exists" >&2
	exit 1
fi

for ((i = 1; i <= ATTEMPTS; i++)); do
	timeout "$TIMEOUT" git clone -q "$@" </dev/null && exit 0
	echo "clone-upstream: attempt $i/$ATTEMPTS failed: $*" >&2
	# a clone that was cut short may leave a partial directory
	rm -rf -- "$dir"
	[ "$i" -lt "$ATTEMPTS" ] && sleep $((WAIT * i))
done
exit 1
