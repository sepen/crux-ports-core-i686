#!/bin/bash
#
# upstream-check.sh - compare a CRUX ports overlay against its upstream collection
#
# Usage: upstream-check.sh OVERLAY_DIR UPSTREAM_DIR [SINCE_SHA]
#
#   OVERLAY_DIR   checkout of the overlay (one port per directory)
#   UPSTREAM_DIR  git clone of the upstream collection, at the branch to follow
#   SINCE_SHA     upstream commit of the previous check; when given, also lists
#                 what changed upstream since then (new, removed and updated ports)
#
# Optional environment:
#   COMMIT_URL         printf template to link upstream commits, e.g.
#                      'https://git.crux.nu/ports/core.git/commit/?id=%s'
#   DIFF_BUDGET        max characters of Pkgfile diffs in the report (default 45000, 0 = no limit)
#
# Prints a Markdown report on stdout. The last line is a marker with the
# upstream HEAD, '<!-- upstream-head: SHA -->', to pass as SINCE_SHA next time.

set -euo pipefail

OVERLAY=$1
UPSTREAM=$2
SINCE=${3:-}
DIFF_BUDGET=${DIFF_BUDGET:-45000}

pkgver() {
	# version-release of a Pkgfile
	local v r
	v=$(sed -n 's/^version=//p' "$1" | head -1)
	r=$(sed -n 's/^release=//p' "$1" | head -1)
	echo "$v-$r"
}

commit_link() {
	# "abc1234 subject" -> linked line
	local sha=${1%% *} msg=${1#* }
	if [ -n "${COMMIT_URL:-}" ]; then
		# shellcheck disable=SC2059
		printf -- "- [\`%s\`]($COMMIT_URL) %s\n" "$sha" "$sha" "$msg"
	else
		printf -- "- \`%s\` %s\n" "$sha" "$msg"
	fi
}

anchor() {
	# GitHub heading slug of "Diff: PORT"
	echo "diff $1" | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9 _-' | tr ' ' '-'
}

pkgfile_diff() {
	# Pkgfile diff of one port, overlay -> upstream
	diff -u --label "overlay/$1/Pkgfile" --label "upstream/$1/Pkgfile" \
		"$OVERLAY/$1/Pkgfile" "$UPSTREAM/$1/Pkgfile" || true
}

overlay_ports=$(cd "$OVERLAY" && for d in */; do [ -f "$d/Pkgfile" ] && echo "${d%/}"; done || true)
head_sha=$(git -C "$UPSTREAM" rev-parse HEAD)

# --- Status of the overlaid ports ------------------------------------------
outdated="" ahead="" gone="" diffed=""
for p in $overlay_ports; do
	ov=$(pkgver "$OVERLAY/$p/Pkgfile")
	if [ ! -f "$UPSTREAM/$p/Pkgfile" ]; then
		gone+="- \`$p\` ($ov)"$'\n'
		continue
	fi
	uv=$(pkgver "$UPSTREAM/$p/Pkgfile")
	[ "$ov" = "$uv" ] && continue
	diffed+="$p "
	link="[diff](#$(anchor "$p"))"
	if [ "$(printf '%s\n%s\n' "$ov" "$uv" | sort -V | tail -1)" = "$uv" ]; then
		outdated+="| \`$p\` | $ov | **$uv** | $link |"$'\n'
	else
		ahead+="| \`$p\` | $ov | $uv | $link |"$'\n'
	fi
done

echo "## Overlay status"
echo
echo "Upstream at \`${head_sha:0:7}\`, $(echo "$overlay_ports" | grep -c . || true) ports in the overlay."
echo
if [ -n "$outdated" ]; then
	echo "### Outdated: upstream has a newer version"
	echo
	echo "| Port | Overlay | Upstream | Diff |"
	echo "|---|---|---|---|"
	printf '%s' "$outdated"
	echo
fi
if [ -n "$ahead" ]; then
	echo "### Overlay ahead of upstream"
	echo
	echo "| Port | Overlay | Upstream | Diff |"
	echo "|---|---|---|---|"
	printf '%s' "$ahead"
	echo
fi
if [ -n "$gone" ]; then
	echo "### Not in upstream any more"
	echo
	printf '%s' "$gone"
	echo
fi
if [ -z "$outdated$ahead$gone" ]; then
	echo "All overlaid ports match upstream."
	echo
fi

# --- Pkgfile diff of each port that differs, overlay -> upstream -----------
if [ -n "$diffed" ]; then
	echo "## Pkgfile diffs (overlay → upstream)"
	echo
	used=0
	for p in $diffed; do
		d=$(pkgfile_diff "$p")
		echo "### Diff: $p"
		echo
		if [ "$DIFF_BUDGET" -gt 0 ] && [ $((used + ${#d})) -gt "$DIFF_BUDGET" ]; then
			echo "Too long for this report."
			echo
			continue
		fi
		used=$((used + ${#d}))
		echo "<details><summary>Pkgfile</summary>"
		echo
		echo '````diff'
		printf '%s\n' "$d"
		echo '````'
		echo
		echo "</details>"
		echo
	done
fi

# --- What changed upstream since the previous check -------------------------
if [ -n "$SINCE" ] && [ "$SINCE" != "$head_sha" ] && git -C "$UPSTREAM" cat-file -e "$SINCE^{commit}" 2>/dev/null; then
	range="$SINCE..$head_sha"
	added=$(git -C "$UPSTREAM" diff --name-only --diff-filter=A "$range" -- '*/Pkgfile' | cut -d/ -f1)
	removed=$(git -C "$UPSTREAM" diff --name-only --diff-filter=D "$range" -- '*/Pkgfile' | cut -d/ -f1)
	# shellcheck disable=SC2086
	ours=$(git -C "$UPSTREAM" log --no-merges --format='%h %s' "$range" -- $overlay_ports)
	all=$(git -C "$UPSTREAM" log --no-merges --format='%h %s' "$range")
	others=$(grep -vxF -f <(printf '%s\n' "$ours") <<<"$all" || true)

	echo "## Upstream changes since \`${SINCE:0:7}\`"
	echo
	if [ -n "$added" ]; then
		echo "### New ports"
		echo
		for p in $added; do echo "- \`$p\` $(pkgver "$UPSTREAM/$p/Pkgfile")"; done
		echo
	fi
	if [ -n "$removed" ]; then
		echo "### Removed ports"
		echo
		for p in $removed; do echo "- \`$p\`"; done
		echo
	fi
	if [ -n "$ours" ]; then
		echo "### Commits to ports in this overlay"
		echo
		while IFS= read -r c; do commit_link "$c"; done <<<"$ours"
		echo
	fi
	if [ -n "$others" ]; then
		echo "<details><summary>Other upstream commits ($(echo "$others" | wc -l | tr -d ' '))</summary>"
		echo
		while IFS= read -r c; do commit_link "$c"; done <<<"$others"
		echo
		echo "</details>"
		echo
	fi
fi

echo "<!-- upstream-head: $head_sha -->"
