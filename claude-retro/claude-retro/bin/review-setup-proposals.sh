#!/bin/bash
#
# review-setup-proposals.sh <setup proposals dir> <lanes file> <CLAUDE.md> <digest>...
#
# A second, separate model call that decides how each personal-setup proposal is applied: committed
# directly, opened as a PR, or dropped. It never sees a transcript: only the proposals' titles and diffs,
# the current CLAUDE.md, and my own typed messages from the model-free digests. It has no tools.
#
# Its verdict can only make a proposal stricter. A "direct" verdict stands only when every quote it gives
# as evidence is found word for word in my typed messages; otherwise it becomes "pr". apply-setup-proposals.sh
# then also requires its own mechanical checks before committing anything directly.
#
# Writes one line per proposal to the lanes file: name, lane (direct, pr or drop), reason, tab-separated.
# Every proposal gets a line; when the review fails, all of them are "pr".

set -uo pipefail

PROPOSALS="$1"
LANES="$2"
CLAUDE_MD="$3"
shift 3
BIN="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=lib.sh
. "$BIN/lib.sh"
RETRO_DIR="$(cd "$BIN/.." && pwd)"
CLAUDE_BIN="${CLAUDE_BIN:-$HOME/.local/bin/claude}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

: > "$LANES"
names=()
for dir in "$PROPOSALS"/*/; do
	# Other names are skipped by apply-setup-proposals.sh, and could forge lines in the lanes file.
	[ -d "$dir" ] && [[ "$(basename "$dir")" =~ ^[0-9]{1,3}-[a-z0-9]+(-[a-z0-9]+)*$ ]] && names+=("$(basename "$dir")")
done
[ ${#names[@]} -gt 0 ] || exit 0

# Writes every proposal's lane as "pr" with a reason, and stops.
all_pr() {
	local n
	: > "$LANES"
	for n in "${names[@]}"; do
		printf '%s\tpr\t%s\n' "$n" "$1" >> "$LANES"
	done
	echo "review-setup-proposals: $1" >&2
	exit 0
}

[ -s "$RETRO_DIR/review-prompt.md" ] || all_pr "the review prompt is missing"
[ -s "$CLAUDE_MD" ] || all_pr "CLAUDE.md is missing"

# My typed messages, newest last, capped so the prompt stays a reasonable size.
cat "$@" 2>/dev/null | jq -c 'select(.subagent | not) | (.transcript | split("/") | last | .[0:8]) as $s
	| .typed[]? | {session: $s, when, text}' 2>/dev/null | jq -sc 'unique_by(.when, .text) | sort_by(.when) | .[-1500:]' > "$WORK/typed.json" ||
	all_pr "my messages couldn't be read from the digests"

{
	cat "$RETRO_DIR/review-prompt.md"
	printf '\n## Current CLAUDE.md\n\n```markdown\n'
	cat "$CLAUDE_MD"
	printf '```\n\n## Proposals\n'
	for n in "${names[@]}"; do
		printf '\n### %s\n\nTitle: %s\n\n```diff\n' "$n" "$(jq -r '.title_summary // "" | tostring' "$PROPOSALS/$n/meta.json" 2>/dev/null | head -c 200)"
		head -c 20000 "$PROPOSALS/$n/change.diff" 2>/dev/null
		printf '\n```\n'
	done
	printf '\n## My messages\n\n'
	jq -c '.[]' "$WORK/typed.json"
} > "$WORK/prompt.md"

SCHEMA='{"type":"object","properties":{"reviews":{"type":"array","items":{"type":"object","properties":{
"name":{"type":"string"},"verdict":{"enum":["direct","pr","drop"]},"reason":{"type":"string"},
"evidence":{"type":"array","items":{"type":"string"}}},"required":["name","verdict","reason"]}}},"required":["reviews"]}'

# No tools, no MCP servers, no user settings: the prompt is all it gets.
if ! limit 600 "$CLAUDE_BIN" -p \
	--settings "$RETRO_DIR/config/settings.json" \
	--setting-sources project \
	--strict-mcp-config \
	--tools "" \
	--permission-mode dontAsk \
	--output-format json \
	--json-schema "$SCHEMA" \
	< "$WORK/prompt.md" > "$WORK/out.json" 2>"$WORK/err"; then
	all_pr "the review call failed: $(err_text "$WORK/err")"
fi
jq -e '.structured_output.reviews | type == "array"' "$WORK/out.json" >/dev/null 2>&1 ||
	all_pr "the review returned no verdicts"

# Quotes must be found word for word (whitespace collapsed, as in the digest) in one of my messages.
for n in "${names[@]}"; do
	jq -r --arg n "$n" --slurpfile typed "$WORK/typed.json" '
		def norm: gsub("\\s+"; " ") | ltrimstr(" ") | rtrimstr(" ");
		($typed[0] | map(.text | norm)) as $texts
		| (first(.structured_output.reviews[] | select(.name == $n)) // null) as $r
		| if $r == null then [$n, "pr", "the review gave no verdict"]
		elif $r.verdict == "direct" then
			(($r.evidence // []) | map(tostring | norm)) as $q
			| if ($q | length) > 0 and all($q[]; length >= 12 and (. as $x | any($texts[]; contains($x))))
				then [$n, "direct", $r.reason]
				else [$n, "pr", "the review said direct, but its quotes weren'"'"'t found in your messages"] end
		elif $r.verdict == "drop" then [$n, "drop", $r.reason]
		else [$n, "pr", $r.reason] end
		| map(tostring | gsub("[\\t\\r\\n]+"; " ") | .[0:300]) | @tsv
	' "$WORK/out.json" >> "$LANES" 2>/dev/null || printf '%s\tpr\t%s\n' "$n" "its verdict couldn't be read" >> "$LANES"
done
