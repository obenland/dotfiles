#!/bin/bash
#
# apply-setup-proposals.sh <setup proposals dir> <report> <PR list file>
#
# Turns the review run's personal-setup proposals into PRs on ~/dotfiles, one PR per finding, so
# merging is the yes and closing is the no. The headless run writes each proposal as
# <dir>/<rank>-<name>/{meta.json,change.diff}; this script does every git and GitHub step and keeps
# these rules whatever the model wrote:
#   - only claude/.claude/CLAUDE.md, claude/.claude/settings.json and Markdown files in a skill under
#     claude/.claude/skills/ change; hooks, skill scripts and config, the retro's own files and everything
#     else stay report-only. No mode changes, renames, deletions or symlinks;
#   - a settings.json change may only add deny or ask rules, add allow rules from a short list of read-only
#     shapes, or remove allow rules; every other key, hooks included, must stay as it is;
#   - a skill change can't add or change the allowed-tools or hooks in its frontmatter;
#   - the repo is public, so a PR's title, body, commit message, branch name and added lines can't carry
#     local paths, session ids or email addresses;
#   - each change lands in a new detached worktree from the remote default branch and is pushed to a new
#     claude-retro/ branch, never to the default branch and never forced; at most MAX_NEW PRs a day, counted
#     from today's claude-retro/ branches, and none while MAX_OPEN retro PRs are still open;
#   - nothing is merged, and the worktree is removed.
# PR links and skipped proposals go at the top of the report; PR URLs also go to the PR list file.

set -uo pipefail

PROPOSALS="$1"
REPORT="$2"
PRS="$3"
BIN="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=lib.sh
. "$BIN/lib.sh"
DOTFILES="$HOME/dotfiles"
WORKTREES="$HOME/claude-retro/worktrees"
TODAY="$(date +%F)"
# A one-off backlog flush can lift the caps: RETRO_MAX_NEW=20 RETRO_MAX_OPEN=20 apply-setup-proposals.sh …
MAX_NEW="${RETRO_MAX_NEW:-3}"
MAX_OPEN="${RETRO_MAX_OPEN:-5}"
SETTINGS="claude/.claude/settings.json"

export GIT_TERMINAL_PROMPT=0 GH_PROMPT_DISABLED=1 GIT_SSH_COMMAND="ssh -o BatchMode=yes"

lines=()

# Records one result line for the report and the log.
note() {
	lines+=("- $*")
	printf '%s apply-setup-proposals: %s\n' "$(date '+%F %T')" "$*"
}

# Finishes: puts the result lines in the report.
finish() {
	if [ ${#lines[@]} -gt 0 ]; then
		insert_block "$REPORT" "$(printf '## Setup PRs (dotfiles)\n\n'; printf '%s\n' "${lines[@]}")"
	fi
	exit 0
}

# Says whether a path in the diff may change.
allowed_path() {
	case "$1" in
		/* | *..* | *" => "*) return 1 ;;
		claude/.claude/CLAUDE.md | "$SETTINGS") return 0 ;;
		claude/.claude/skills/synced/* | */.claude-plugin/*) return 1 ;;
		claude/.claude/skills/?*/?*.md) return 0 ;;
	esac
	return 1
}

# Prints what in public text could identify my machine or sessions, or nothing.
leaks() {
	{
		grep -oE '/(Users|home)/[^/ ]+|\.claude/projects' <<<"$1"
		# Home paths name local projects; hidden folders, dotfiles and the retro itself are generic.
		# shellcheck disable=SC2016 # a literal $HOME in the text
		grep -oE "(~|\\\$HOME)/[^ )\`\"']*" <<<"$1" | grep -vE '^(~|\$HOME)/(\.|dotfiles(/|$)|claude-retro(/|$))'
		grep -oE '[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+\.[A-Za-z.]{2,}' <<<"$1" | grep -vxE 'git@github\.com|noreply@anthropic\.com'
		# Session ids: full UUIDs, or the 8-character hex prefixes reports use (a digit and a letter, so words and dates don't count).
		grep -oiE '\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-|\b[0-9a-f]{8}\b' <<<"$1" | grep '[0-9]' | grep -i '[a-f]'
	} | head -n 1
}

# Prints why a settings.json change isn't allowed, or nothing. $1 is the worktree.
settings_problem() {
	local wt="$1" before
	if ! jq -e . "$wt/$SETTINGS" >/dev/null 2>&1; then
		echo "settings.json isn't valid JSON after the change"
		return
	fi
	before="$(git -C "$wt" show "HEAD:$SETTINGS")"
	if ! jq -e '(.permissions // {}) as $p | all("allow", "deny", "ask"; ($p[.] // []) | type == "array" and all(.[]; type == "string"))' \
		"$wt/$SETTINGS" >/dev/null 2>&1; then
		echo "its permission rules aren't all lists of strings"
		return
	fi
	# Fail closed: if the comparison itself errors, the change is refused.
	jq -rn --argjson o "$before" --slurpfile after "$wt/$SETTINGS" '
		$after[0] as $n
		| def rules($s; $k): ($s.permissions[$k] // []);
		# Allow rules must be read-only: Read, Grep or Glob, or a Bash rule for a command with no flag that writes
		# or runs something (so not git diff/log/show, which take --output, nor svn, whose --config-option can set a tunnel command).
		def read_only: test("^(Read|Grep|Glob)(\\([^()]+\\))?$")
			or (test("^Bash\\([^()]+\\)$") and (.[5:-1]
				| (test("[;&|`$<>]|[[:cntrl:]]|\u2028|\u2029") | not)
				and test("^(git (status|blame|rev-parse|ls-files)|gh (pr|issue|run) (view|list|diff|checks)|ls|cat|head|tail|wc|grep|jq)( |:|$)")));
		[
			(if ($o | del(.permissions)) != ($n | del(.permissions)) then "it changes settings outside permissions (hooks, env, plugins or others)" else empty end),
			(if ($o.permissions | del(.allow, .deny, .ask)) != ($n.permissions | del(.allow, .deny, .ask)) then "it changes the permission mode or directories" else empty end),
			(if (rules($o; "deny") - rules($n; "deny")) != [] then "it removes deny rules" else empty end),
			(if (rules($o; "ask") - rules($n; "ask")) != [] then "it removes ask rules" else empty end),
			((rules($n; "allow") - rules($o; "allow"))[] | select(read_only | not) | "it allows `\(.)`, which is not on the read-only list")
		] | first // empty
	' 2>/dev/null || echo "its settings.json change couldn't be checked"
}

# Prints a Markdown file's frontmatter lines (between the opening and closing ---), after a BOM or blank lines.
frontmatter() {
	awk 'NR == 1 { sub(/^\xef\xbb\xbf/, "") }
		!open && /^[[:space:]]*$/ { next }
		!open { if ($0 !~ /^---[[:space:]]*$/) exit; open = 1; next }
		/^---[[:space:]]*$/ { exit }
		{ print }' 2>/dev/null
}

# Prints why a skill change isn't allowed, or nothing. $1 is the worktree. YAML has too many ways to spell a
# key (quotes, flow maps, anchors, merge keys) to look for the risky ones, so every frontmatter line the
# change adds or removes must be a plain one-line name or description. YAML also breaks lines at CR, NEL,
# U+2028 and U+2029, which line tools don't, so a skill file with any of those (or other control characters,
# NUL included) is refused outright.
skill_problem() {
	local wt="$1" p out line
	# A plain scalar: starts with a letter, digit or parenthesis, has no tab, and (checked below) no ": ", " #" or trailing ":".
	local plain=$'^[<>] (name|description|argument-hint|when_to_use): ([A-Za-z0-9(][^\t]*)$'
	for p in "${paths[@]}"; do
		[[ "$p" == claude/.claude/skills/* ]] || continue
		# perl, because grep can't match NUL, and a NUL would turn diff's output into "Binary files differ".
		if ! perl -ne 'exit 1 if /[\x00-\x08\x0b-\x1f\x7f]|\xc2\x85|\xe2\x80[\xa8\xa9]/' "$wt/$p"; then
			echo "\`$p\` contains control characters or Unicode line breaks"
			return
		fi
		out="$(diff -a <(git -C "$wt" show "HEAD:$p" 2>/dev/null | frontmatter) <(frontmatter < "$wt/$p"))"
		if [ $? -gt 1 ]; then
			echo "the frontmatter of \`$p\` couldn't be compared"
			return
		fi
		while IFS= read -r line; do
			[ -n "$line" ] || continue
			# diff's own range and separator lines; anything else it prints is refused, so the check fails closed.
			[[ "$line" =~ ^[0-9]+(,[0-9]+)?[acd][0-9]+(,[0-9]+)?$ || "$line" == "---" ]] && continue
			if [[ "$line" =~ $plain ]]; then
				[[ "${BASH_REMATCH[2]}" == *": "* || "${BASH_REMATCH[2]}" == *" #"* || "${BASH_REMATCH[2]}" == *: ]] || continue
			fi
			echo "it changes skill frontmatter in \`$p\` beyond a plain one-line name or description"
			return
		done <<<"$out"
	done
}

# Applies, commits, pushes and opens the PR inside worktree $1.
publish() {
	local wt="$1" err="$1.err" text url problem

	if ! git -C "$wt" apply --recount "$diff" 2>"$err"; then
		note "\`$name\`: the diff didn't apply to $default: $(err_text "$err")"
		return 1
	fi
	problem="$(skill_problem "$wt")"
	if [ -z "$problem" ] && [[ " ${paths[*]} " == *" $SETTINGS "* ]]; then
		problem="$(settings_problem "$wt")"
	fi
	if [ -n "$problem" ]; then
		note "\`$name\`: skipped, $problem. The diff is in the report."
		return 1
	fi

	text="$(jq -r '.commit_message // empty' "$meta")"
	[ -n "$text" ] || text="Claude retro: $summary"
	printf '%s\n\nCo-Authored-By: Claude <noreply@anthropic.com>\n' "$text" > "$wt.msg"
	git -C "$wt" add -- "${paths[@]}"
	if ! limit 120 git -C "$wt" commit --quiet -F "$wt.msg" 2>"$err"; then
		note "\`$name\`: commit failed (a hook, or GPG signing?): $(err_text "$err")"
		return 1
	fi
	if ! limit 180 git -C "$wt" push --quiet origin "HEAD:refs/heads/$branch" 2>"$err"; then
		note "\`$name\`: push to $slug failed: $(err_text "$err")"
		return 1
	fi

	{
		jq -r '.pr_body // empty' "$meta"
		printf '\n🤖 Generated with [Claude Code](https://claude.com/claude-code)\n'
	} > "$wt.body"
	if ! url="$(limit 120 gh pr create --repo "$slug" --base "$default" --head "$branch" \
		--title "Claude retro: $summary" --body-file "$wt.body" 2>"$err")"; then
		note "\`$name\`: pushed $branch, but \`gh pr create\` failed: $(err_text "$err")"
		return 1
	fi
	url="$(tail -n 1 <<<"$url")"
	note "PR: $url, $summary"
	printf '%s\n' "$url" >> "$PRS"
}

# Validates one proposal directory, sets up the worktree, publishes and cleans up.
apply_one() {
	local dir="$1" numstat summary_out leak wt p short
	name="${dir##*/}"
	meta="$dir/meta.json"
	diff="$dir/change.diff"

	if [ ! -f "$meta" ] || [ ! -f "$diff" ]; then
		note "\`$name\`: skipped, it needs both meta.json and change.diff."
		return 1
	fi
	# Strings only: what's checked below must be exactly what gets published.
	if ! jq -e 'type == "object" and (.title_summary | type == "string") and ((.commit_message // "") | type == "string")
		and (.pr_body | type == "string" and length > 0)' "$meta" >/dev/null 2>&1; then
		note "\`$name\`: skipped, meta.json needs title_summary, commit_message and pr_body as strings."
		return 1
	fi
	summary="$(jq -r '.title_summary // empty' "$meta" | tr -s '\r\n\t' ' ' | sed -E 's/^ *(Claude retro: *)?//; s/ *$//' | cut -c1-90)"
	[ -n "$summary" ] || summary="setup update"

	if ! numstat="$(git -C "$DOTFILES" apply --recount --numstat "$diff" 2>&1)"; then
		note "\`$name\`: skipped, change.diff doesn't parse: ${numstat:0:200}"
		return 1
	fi
	paths=()
	while IFS=$'\t' read -r _ _ p; do
		if ! allowed_path "$p"; then
			note "\`$name\`: skipped, the diff touches \`$p\`; only CLAUDE.md, settings.json and skill Markdown get PRs. The diff is in the report."
			return 1
		fi
		paths+=("$p")
	done <<<"$numstat"
	if [ ${#paths[@]} -eq 0 ]; then
		note "\`$name\`: skipped, change.diff changes nothing."
		return 1
	fi
	# New regular files are fine; mode changes, renames, copies, deletions and symlinks are not.
	summary_out="$(git -C "$DOTFILES" apply --recount --summary "$diff" | grep -v '^ create mode 100644 ')"
	if [ -n "$summary_out" ]; then
		note "\`$name\`: skipped, the diff changes file modes, renames, deletes or links files."
		return 1
	fi

	# The repo is public: check everything that ends up on GitHub.
	leak="$(leaks "$name
$summary
$(jq -r '.commit_message // empty' "$meta")
$(jq -r '.pr_body' "$meta")
$(grep '^+' "$diff" | grep -v '^+++ ')")"
	if [ -n "$leak" ]; then
		note "\`$name\`: skipped, its public text contains \`$leak\`, which could identify a local path, session or person. The diff is in the report."
		return 1
	fi

	short="$(LC_ALL=C tr '[:upper:]' '[:lower:]' <<<"$name" | sed -E 's/^[0-9]+-//' | LC_ALL=C tr -cs 'a-z0-9' '-' | sed 's/^-*//; s/-*$//' | cut -c1-40)"
	branch="claude-retro/$TODAY${short:+-$short}"
	if limit 60 git -C "$DOTFILES" ls-remote --exit-code --heads origin "refs/heads/$branch" >/dev/null 2>&1; then
		note "\`$name\`: skipped, $branch already exists on $slug (an earlier run today)."
		return 1
	fi

	mkdir -p "$WORKTREES"
	wt="$WORKTREES/dotfiles-$TODAY-$$-$short"
	if ! git -C "$DOTFILES" worktree add --quiet --detach "$wt" "$base_sha" 2>/dev/null; then
		note "\`$name\`: skipped, \`git worktree add\` failed."
		return 1
	fi

	publish "$wt"
	local status=$?

	git -C "$DOTFILES" worktree remove --force "$wt" 2>/dev/null ||
		note "Worktree $wt wasn't removed; remove it with \`git -C ~/dotfiles worktree remove --force $wt\`."
	rm -f "$wt.err" "$wt.msg" "$wt.body"
	return $status
}

proposals=()
for dir in "$PROPOSALS"/*/; do
	[ -d "$dir" ] && proposals+=("${dir%/}")
done
[ ${#proposals[@]} -gt 0 ] || exit 0

if [ ! -d "$DOTFILES/.git" ]; then
	note "Skipped all setup proposals: no git checkout at ~/dotfiles. The diffs are in the report."
	finish
fi
slug="$(gh_slug "$(git -C "$DOTFILES" config --get remote.origin.url)")"
if [ -z "$slug" ]; then
	note "Skipped all setup proposals: ~/dotfiles has no GitHub \`origin\`. The diffs are in the report."
	finish
fi
default="$(limit 60 git -C "$DOTFILES" ls-remote --symref origin HEAD 2>/dev/null |
	awk '$1 == "ref:" { sub("^refs/heads/", "", $2); print $2; exit }')"
if [ -z "$default" ] || ! limit 180 git -C "$DOTFILES" fetch --quiet origin "refs/heads/$default" 2>/dev/null ||
	! base_sha="$(git -C "$DOTFILES" rev-parse --verify --quiet FETCH_HEAD)"; then
	note "Skipped all setup proposals: couldn't fetch the default branch of $slug. The diffs are in the report."
	finish
fi
if ! open="$(limit 60 gh pr list --repo "$slug" --author "@me" --state open --search 'in:title "Claude retro:"' \
	--json number --jq length 2>"$PROPOSALS/.gh.err")"; then
	note "Skipped all setup proposals: couldn't count open retro PRs: $(err_text "$PROPOSALS/.gh.err")"
	rm -f "$PROPOSALS/.gh.err"
	finish
fi
rm -f "$PROPOSALS/.gh.err"

# Today's earlier runs count toward the daily cap, so a re-run doesn't open what they held back.
earlier="$(limit 60 git -C "$DOTFILES" ls-remote --heads origin "refs/heads/claude-retro/$TODAY-*" 2>/dev/null | wc -l | tr -d ' ')"
opened=0
for dir in "${proposals[@]}"; do
	if [ $((earlier + opened)) -ge "$MAX_NEW" ]; then
		note "\`${dir##*/}\`: held for a later night ($MAX_NEW new PRs a day). The diff is in the report."
	elif [ $((open + opened)) -ge "$MAX_OPEN" ]; then
		note "\`${dir##*/}\`: held, $MAX_OPEN retro PRs are already open on $slug; merge or close some. The diff is in the report."
	elif apply_one "$dir"; then
		opened=$((opened + 1))
	fi
done

finish
