# claude-retro

A nightly retro of my Claude Code sessions. Each night it reads the day's session transcripts, looks for friction (corrections, repeated explanations, failed or looping tool calls, approvals I keep giving), and turns the fixes into changes I can accept or reject with one click.

Stow installs this folder as `~/claude-retro/` (the `claude-retro/claude-retro/` nesting is the stow package layout).

## What happens each night

1. **launchd** starts `run.sh` at the time in `config/schedule`, and retries every 30 minutes until the Mac is fully awake and online.
2. **`bin/retro-digest.py`** builds a model-free digest of the window: my typed messages and friction counts per session.
3. **A headless `claude -p`** (`prompt.md`) reads the digest, writes `reports/<date>.md`, and leaves proposals in `work/`. It has read-only tools, no shell, no network and no MCP.
4. **`bin/review-setup-proposals.sh`** runs a second, tool-less model call (`review-prompt.md`) that sees only the setup proposals, my CLAUDE.md and my own typed messages. It decides each one's lane: direct commit, PR, or drop. A direct commit needs quotes from my messages, and the script checks them word for word.
5. **`bin/apply-setup-proposals.sh`** applies the setup proposals to `~/dotfiles`:
   - **direct commit** to `trunk` for a short CLAUDE.md addition that only asks for more care or clarity (at most 3 a day);
   - **a PR** for everything else (at most 3 new a day, none while 5 are open).

   Hooks, skill scripts and anything that loosens a permission stay in the report as diffs.
6. **`bin/apply-proposals.sh`** opens draft PRs for repo-level fixes (AGENTS.md, CLAUDE.md) on my forks.
7. A **notification** says what happened; clicking it opens the open retro PRs, or the report.
8. A clean `~/dotfiles` is fast-forwarded, so merged fixes are live the next day.

## Acting on it

- **PR:** merge it to apply, close it to decline. The next run reads both.
- **Direct commit:** keep it, or `git -C ~/dotfiles revert <sha>` to decline it. The report lists each commit with its undo command.
- **Report only:** `reports/<date>.md` has every finding, the diffs that didn't become changes, and anything "Left for you".

## By hand

- `RETRO_DAYS=7 ~/claude-retro/run.sh`: a one-off review of the last 7 days, with its own `-7d` report; the nightly window is untouched.
- `RETRO_FORCE=1 ~/claude-retro/run.sh`: run the nightly slot now.
- `bin/probe.sh <command>`: run something in a launchd-like environment (use it to start `run.sh` from inside Claude Code).
- `RETRO_MAX_NEW`, `RETRO_MAX_OPEN`, `RETRO_MAX_DIRECT`: lift the daily caps for a one-off backlog flush.
- `install.sh`: (re)installs the LaunchAgent (or a crontab on Linux). `touch ~/claude-retro/disabled` turns the retro off on that machine.

## Tests

`bin/test-*.sh` cover the digest, the schedule gate, the repo PRs, the setup changes and the review. Each one runs against throwaway repos and stubs, and prints `N passed, M failed`.
