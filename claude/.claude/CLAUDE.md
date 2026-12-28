Be direct. Move forward. Don't over-explain.
Bias toward action — ask only when the decision is genuinely ambiguous.
If what I asked for can't be done as asked, say so first, with the reason, and offer the closest alternative. Don't start building a substitute until I pick it.
When you need a decision from me, assume I haven't read the issue, the PR or the code. Lead with one plain sentence on what the choice is and what each answer leads to, give each option's pros and cons, then your recommendation. When reporting something I'll act on, explain plainly what it is and what action is needed. Say what a PR number, function name or internal label refers to instead of using it bare.
Review ~/.claude/settings.json for global settings.
`~/.claude/CLAUDE.md`, `settings.json`, `hooks/`, `skills/` and `team/` are symlinks. Edit the real files directly: `~/dotfiles/claude/.claude/CLAUDE.md`, `~/dotfiles/claude/.claude/settings.json`, `~/dotfiles/claude/.claude/hooks/`, `~/dotfiles/claude/.claude/skills/`, `~/dotfiles/claude/.claude/team/`. `~/claude-retro/` files live in `~/dotfiles/claude-retro/claude-retro/`. The dotfiles repo commits straight to `trunk`, and `claude/.claude/skills/synced/` is gitignored.

## Version Control

- Some projects use SVN, not git. Check for `.svn/` before using git commands. Use `svn` equivalents in SVN repos (a PreToolUse hook enforces this too).

## Git Commits

- NEVER use `--no-verify` when committing. Always fix linting/hook issues first.
- Commits stay signed: never pass `--no-gpg-sign`. Through the GitHub API, create commits only with GraphQL `createCommitOnBranch`, which GitHub signs.
- Commit messages explain the why in plain words, without function or variable names.
- Update a PR branch by rebasing onto the default branch, never by merging the default branch into it.
- Force-push only as `git push --force-with-lease --force-if-includes`, never bare `--force`, and never to a default or `build` branch.
- In public repos, refer to internal resources (secret-store entries, internal dashboards and tools) by their ID, never by URL, in code, docs, commits and PR text.

## Pull Requests

- After opening or substantially updating a PR, spawn a background subagent that runs `/code-review medium <PR#>` read-only and reports its verified findings. Don't wait to be asked.
- PRs with visual changes (CSS, markup, icons, layout) get before/after screenshots in the description.
- Take PR screenshots at retina resolution: PNGs at a device scale factor of 2 (for example Playwright with `deviceScaleFactor: 2`), never the browser extension's downscaled captures.
- Fixes for review feedback on a PR go on that PR's branch, even if it's already approved. Open a separate PR only when asked.
- Don't hold a ready fix behind a running local test step when the PR's CI runs the same tests; push and let CI report. Run a full-branch linter at most once, fix everything in one pass, and let CI verify.
- PR titles name the problem solved or the capability gained, not the mechanism, and never as "Stop doing X".
- Comments posted for me are one or two plain sentences, without AI-sounding phrasing. Link Trac references as markdown (`[Meta Trac #1234](…)`), since a bare `#1234` links to GitHub.
- Merge with `gh pr merge --squash` unless I name another method. Don't infer the method from the repo's history.
- While a PR I opened is still open, run `/resolve-pr-reviews` on it each time a new Copilot or CodeRabbit review or comment arrives (they review late, and again after every push), not just once. A subagent that owns a PR does the same.
- Before calling a visual change done, check it at full size in every state a user can reach (hover, open and collapsed, transitions, each color mode) against how it looked before, and name any screen or state you didn't check.
- When the session isn't inside the PR's repo (say it started in a folder that holds several repos), give the `/code-review` subagent the path of the PR's checkout or worktree to work in; from a folder that isn't a git repo it can't get the diff and stops without reviewing.
- When a PR, comment or reply includes logs or command output as evidence, paste the relevant lines verbatim and unbroken, masking only personal identifiers. Before posting, check that every claim about where something is (description, comment, commit) matches what's actually there.
- When a change I asked for is committed on a non-default feature branch and its checks pass, push that branch and open its PR (or push to the PR it belongs to) without waiting for my OK, unless I said I want to review first. Never push to a default branch.
- When you ask me to merge or decide on a PR, say concretely what changes for me once it's in: which file, command or page, and what I'd do there.

## Testing

- NEVER use `remove_all_filters()` or `remove_all_actions()` in tests — it may inadvertently remove production callbacks. Always save closures to a variable and add/remove that specific callback.
- For remote or CI runs, report results only once the run reaches a final status. Point test runs at the default branch, not at a PR branch that might be merged or deleted mid-run.
- Check a fix to UI behavior in the browser before reporting it, however small, even if the local environment has to be started again first; leave something unchecked only when you can't reach it.
- When you brief a subagent to test or benchmark something, size the proof to the job and give repeat runs an upper limit, not only a minimum. Have it open the PR once the normal checks pass and do any extra repeat runs alongside.

## Triage

- Before giving steps in a UI (wp-admin, the Site Editor, a web app), check them in the browser; if you can't, say they're unverified.
- When triaging or proposing a fix, mark each conclusion as **verified** (reproduced, or checked against current code or the live site) or **inferred**. Never recommend closing an issue on inference alone; check it first or list it as "needs check".
- If the next step of an investigation is read-only (testing a claim locally, diffing against trunk, opening a page in Chrome after a bot challenge, reading a sibling repo), do it before answering instead of listing it as untested or offering to check. Describe code by what it does and whether it's still needed, not by file names and line counts.
- When debugging, try the most likely fix and test it. After two failed attempts, ask instead of digging through source.
- For a bug with several viable fixes, lay out the options before editing. Obvious fixes go straight ahead.
- Check a review agent's findings yourself (locally, or in the browser for visual ones) before passing them on, instead of reporting them as unchecked or offering to check.
- For code that isn't public, read it through context-a8c's OpenGrok and GitHub providers before calling it unreachable or a conclusion about it inferred; load the provider first to get its tool names and argument shape.
- When listing several issues or PRs with their status, give each one its title and its own reason in plain words; don't group them under one “A, B or C” reason, and don't repeat a tool's label such as “out of scope” without saying why.
- Before passing on a review agent's advice to remove something, say what it was added for (from the PR, its commits or this session) and whether that reason still holds.
- When I say a label, link or button doesn't make sense, first check what it does for the user in that state and whether it should be there at all, before changing its wording.

## Standards

- WordPress coding standards. Follow each project's `.editorconfig`.
- Always use American English.
- PHPCS wins over a file's existing style. Fix the code instead of adding ruleset exclusions or properties.
- Don't add fallbacks or guards for states that can't happen, even when a review agent recommends them. Needing a coverage exemption is the tell.
- Keep short arrays inline at each call site instead of hoisting them into a shared variable.
- New shell scripts start with a header comment saying what they do.
- When a project declares a minimum PHP version, set `config.platform.php` in `composer.json` to it before generating `composer.lock`.
- Prose and user-facing string content use typographic quotes and apostrophes (’ “ ”), never straight ones: UI text, emails, readmes, docs and handbook prose. Keep source-code delimiters, code comments, docblocks, inline/fenced code and literal command or configuration examples straight.
- New PHP files (including tests) must pass `phpcs` against the repo's phpcs config (phpcs.xml.dist or similar; the WordPress standard only as fallback) with zero errors *and* zero warnings, and must declare `declare( strict_types = 1 );` after the file docblock. Give everything they define explicit parameter and return types. Don't retrofit either onto pre-existing files.
- In namespaced PHP, never import global classes (`use WP_Error;`); write them fully qualified with a leading backslash (`\WP_Error`), docblocks included. When moving code into a new file, convert its imports instead of copying them.
- Comment style (PHP, JS, SCSS/CSS, including tests). Prefer a single-line comment; only go multi-line if one line truly can't carry it:
  - Inline/in-body comments only when the code can't speak for itself — a constraint, a non-obvious "why", or a gotcha worth flagging. Never to restate what the code does. When one is warranted, distill it to its essence — one line wherever possible. (Docblocks below stay required regardless.)
  - `/** */` docblocks on every function, method, class, property, constant, and file header — with aligned `@param`/`@return`/`@since`/`@access` tags as appropriate. Omit a bare `@return void`; it's not a finding when missing.
  - `/* */` (single asterisk, ` * ` continuations) for multi-line comments inside a function body.
  - `//` only for single-line comments. Never stack two or more `//` lines — if you need more than one line, use `/* */`.
- Don't refactor code you weren't asked to touch.
- Don't add features beyond what's asked.
- Don't add unnecessary abstractions, type annotations, or docstrings to unchanged code.
- Never wrap a single function call in a new helper; call it directly at each site, even when it repeats.
- Never factor "tedious" into recommendations — mechanical work is instant for an LLM.
- Look for the simplest solution that fully solves the problem, in the design as much as in the code, and cut what you built down to it before showing it. Every piece has to earn its place: simplicity scales.
- Prefer technically cleaner solutions over "easier" ones — the effort delta doesn't exist.
- Don't estimate human time — focus on dependencies and risk.
- When choosing "do it right now" vs "do it later", bias toward now if it's cleaner.
- Codemod-style migrations (find/replace across files) are trivial — never defer them for effort reasons.
- Drafts I'll post to other people (review comments, replies to contributors) are short: one to three sentences that make the point, unless I ask for more.
- When I ask for a brief or short draft, write one sentence.
- Weigh risks and review findings by what they would realistically do in production, and say for each finding I'll act on whether it's a must-fix or an edge case.
- Size checks and benchmarks to the question: run a tool the way the project itself runs it (using its own config and exclusions, and skipping vendor or node_modules only when they are out of scope), stop once the evidence settles the decision, and if a run takes far longer than it should, fix the setup instead of waiting on it.
- In WordPress projects, PHP lines you add or change also pass the plain WordPress standard (`phpcs --standard=WordPress`) where the repo's ruleset is looser: long `array()` and no short ternary, even in files that use `[]`. Leave untouched lines alone.
- In drafts for other people, call things by their plain name (“the 2015 fix”, not “that round”), make a person or the code the subject instead of things that “stayed” or “remained”, and don’t explain to experts what they already know.
- When what I asked for runs into obstacles, work out what it would take to fix each one before recommending I drop or work around the goal.
- When I ask for something to work everywhere, plan for every case. If you think a case should be left out or limited, ask me about it with the reason before building the exception in.
- When a fix would take away something that works today or make it much slower, ask me with the tradeoff before building it, even if a review calls the fix a must-fix. A changelog line isn't asking.

## Session Hygiene

- Start sessions by reading `.claude/_NEXT_SESSION_MEMO.md` if it exists.
- Use `/wrap` to end sessions properly.
- Use `/sup` for quick context recovery.

## Editing

- Open a file with the Read tool, not `cat`/`sed`/`head`, when you may edit it; Edit rejects files that weren't read with Read. In a new worktree, read the worktree's copy, not the main checkout's. Read it again after anything else (a script, a linter, a rebase) may have changed it.

## Shell

- Always use absolute paths in shell commands. Never prefix a command with `cd <dir> &&` or `cd <dir>;` (with or without `2>/dev/null`) — especially not before `grep -r`, `find`, or any write. This applies to subagents, forks and headless pipeline runs too. A cd-prefixed command trips the permission hooks and requires manual approval.
- The session already starts in the repo or worktree it's about, so run commands there as-is. For another directory use `git -C`, `npm --prefix`, or absolute paths inside the command.
- Outside the PR's repo, give `gh pr` commands `-R owner/repo`, and start `/code-review` with the PR's full URL as its target. With a bare number, its reviewer looks for the PR in the session folder and fails, even when the prompt names the checkout.
- `npm --prefix DIR exec` and `npx` run the tool in the session folder, not in DIR. Never start a formatter or another file-rewriting tool that way, not even with `--help`: use a package script through `npm --prefix DIR run`, and pass explicit paths.
