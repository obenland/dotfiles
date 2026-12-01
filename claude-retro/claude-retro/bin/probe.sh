#!/usr/bin/env bash
#
# Runs a command in an environment like the one launchd gives the nightly retro job, so headless
# runs can be tested by hand without retyping the env. USER and LOGNAME are needed for Claude to
# find its Keychain login.
#
# Usage: bin/probe.sh <command> [args...]
#   e.g. bin/probe.sh ~/claude-retro/run.sh

exec env -i HOME="$HOME" USER="$USER" LOGNAME="$USER" PATH=/usr/bin:/bin:/usr/sbin:/sbin TMPDIR="$TMPDIR" "$@"
