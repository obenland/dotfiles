#!/bin/bash
#
# Helpers shared by the retro's shell scripts. Source it; it defines functions only.

# limit <seconds> <command...>: a time limit, so a passphrase, pinentry or network prompt can't hang the night.
limit() {
	local secs="$1"
	shift
	perl -e 'alarm shift @ARGV; exec @ARGV or die "exec failed: $!\n"' "$secs" "$@"
}

# The first 200 characters of a command's stderr, on one line.
err_text() {
	head -c 200 "$1" | tr '\n' ' '
}

# owner/repo from a GitHub remote URL; empty for other hosts.
gh_slug() {
	sed -nE 's#^(git@github\.com:|ssh://git@github\.com/|https://github\.com/)([^/]+/[^/]+)$#\2#p' <<<"$1" | sed 's/\.git$//'
}

# insert_block <report> <block>: puts a block below the marker line and the title, so the marker stays first.
insert_block() {
	BLOCK="$2" awk '
		!done && NR <= 3 && /^<!-- retro:/ { print; next }
		!done && NR <= 3 && /^$/ { print; next }
		!done && NR <= 3 && /^# / { print; print ""; print ENVIRON["BLOCK"]; done = 1; next }
		!done { print ENVIRON["BLOCK"]; print ""; done = 1 }
		{ print }
		END { if (!done) print ENVIRON["BLOCK"] }
	' "$1" > "$1.tmp" && mv "$1.tmp" "$1"
}
