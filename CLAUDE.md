# Project Instructions

## Completion Alignment Procedure

How to update the `_CLAUDE_BUILTIN_COMMANDS`, `_CLAUDE_FLAGS`, and `_CLAUDE_SUBCOMMANDS` arrays, the per-subcommand trees, and the flag value completions when a new Claude Code version is released.

### Source of Truth

- [Claude Code changelog](https://raw.githubusercontent.com/anthropics/claude-code/refs/heads/main/CHANGELOG.md)
- TUI slash menu audit of the installed binary as a supplement; the changelog does not announce every command (the 12 commands added in the v2.1.211 alignment were found this way)
- [Commands reference](https://code.claude.com/docs/en/commands.md) and [CLI reference](https://code.claude.com/docs/en/cli-reference.md), which name aliases, removals, and flags that `--help` hides (`--metadata`), and the [feature-flag list](https://code.claude.com/docs/en/env-vars.md#features-that-need-feature-flag-fetching), which names the commands that stay off without a fetched flag
- `claude <subcommand> --help` for the per-subcommand trees and their flags, which the changelog rarely mentions; walk every subcommand that has sub-subcommands (`auth`, `auto-mode`, `daemon`, `mcp`, `plugin`, `plugin marketplace`, `plugin eval`, `project`, `self-hosted-agent-proxy`, `self-hosted-runner`). Some of them print the main help instead of their own when `claude` runs with no stdin attached, so run them from a script file and check that the first line names the subcommand
- [Tools reference](https://code.claude.com/docs/en/tools-reference.md) for `_CLAUDE_TOOL_NAMES`, plus the names in the binary that it leaves out. `claude -p --tools <names> --output-format stream-json --verbose` lists the ones a session registers in its init message; comparing two builds that way showed that `DesignSync` was gone in v2.1.354
- Baseline established at v2.1.92 by auditing the installed binary and cross-referencing with the changelog

### Update Steps

1. Read the changelog for the target version.
2. Identify additions and removals across slash commands (new, removed, and renamed commands; new bundled skills), CLI flags, CLI subcommands, sub-subcommands and their flags, and flag values (e.g., new `--permission-mode` values).
3. Update the affected lists in `claude-completion.bash` (`_CLAUDE_BUILTIN_COMMANDS`, `_CLAUDE_FLAGS`, `_CLAUDE_SUBCOMMANDS`, the per-subcommand arrays and the flag lists inside the `case "$cmd"` dispatch, and the `compgen -W` value lists):
   - Add new entries in alphabetical order.
   - Remove entries no longer present.
   - Update the version comments: count and version number.
4. Update `tests/completion.bats`: add tests for new entries and bump the count assertions.
5. Update `README.md` with the new counts and version.

### Verify

- `shellcheck claude-completion.bash` -- no warnings.
- `bats tests/` -- all tests pass. Run it again with `BASH_COMPLETION_LIB` pointed at an installed `bash_completion`, and a third time with `BASH_COMPLETION_DROP_DEPRECATED=1` alongside it, to cover the package path and the post-2.12 interface. CI runs all three.
- Command count matches the comment: `sed -n '/_CLAUDE_BUILTIN_COMMANDS=(/,/)/p' claude-completion.bash | grep -oE '/[a-z][-a-z]*' | wc -l`
- Source the script and confirm `complete -p claude` registers the function.

### Notes

- The lists cover what a default account can actually run, not just what `claude --help` prints. Include command aliases (`/tp` for `/teleport`, `/peers` for `/list-agents`, `rc` for `remote-control`) and hidden entries the product still documents in its own usage text (`claude daemon`, `claude self-hosted-agent-proxy`, `claude self-hosted-runner`). Leave out undocumented internal aliases (`claude sync`) and flags that only exist for subprocess plumbing (`--bg-pty-host`, `--preload`). Keep `claude project purge`, the old name of `claude purge`, because it still runs.
- Leave out commands a default account cannot invoke, and check this in the binary rather than assuming it. A statsig lookup that defaults off, or a hardcoded `return !1`, disqualifies the command. Gating on login state, org policy, platform, or terminal capability does not, because commands gated that way still run for some users. `/web-setup` reads an org policy that defaults to allowed, and `/setup-bedrock` is hidden only when `CLAUDE_CODE_USE_BEDROCK` is unset; both belong in the list. `/team-onboarding` reads the `allow_team_onboarding` org policy and blocks the command while the policy cache is empty, so since v2.1.280 the dummy-key probe refuses it and the `--bare` init message omits it. It still belongs in the list. A gate can also be lifted, so re-read the ones a release touches: `/radio` lost its statsig gate in v2.1.251.
- To read a gate's default, run the build with flag fetching off: start the TUI in an empty `HOME` with `CLAUDE_CODE_DISABLE_FEATURE_FLAGS=1`, type the full command name, and see whether the slash menu lists it. Every statsig lookup then returns its default. Repeat with a dummy claude.ai login, a dummy API key, and `CLAUDE_CODE_USE_BEDROCK=1`, because the menu also depends on the sign-in. `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1` turns flags off too, but hides the artifact commands (`/artifacts`, `/design`, `/slides`, `/whiteboard`) with them. Earlier audits ran `strings` on the binary and read `isEnabled` from the command's object literal. That works up to v2.1.337; v2.1.348 and later no longer carry readable source, only the string constants.
- These commands are off by default in v2.1.354, so they stay out: `/access`, `/big-bets`, `/claude-approvals`, `/cloud-plugins`, `/eval-builder`, `/import`, `/notifications`, `/project`, `/restart` with its `/update` alias, `/send-to-project`, `/skill-doctor`, `/tags`, and `/use-case`. An account inside a rollout sees some of them, so do not take the slash menu, the `-p` probe, or the init message of a real account as the default. `/loops`, `/limit-reset`, and `/buddy` stay out too: the menu listed none of them with flags on or off, and the commands reference says `/buddy` ends on January 3.
- `/ship` and `/steward` are off by default on the Anthropic API but on by default on third-party providers (checked with `CLAUDE_CODE_USE_BEDROCK=1` in v2.1.354), so they belong in the list with their `/ship:review` and `/ship:steward` aliases.
- `/desktop`, its `/app` alias, and the `--desktop` flag belong in the list. Their helper compiled to `return !1` through v2.1.327 and is now a platform check; on Linux it needs `DISPLAY` or `WAYLAND_DISPLAY` and no SSH session, so set `DISPLAY` when probing it.
- A bundled skill marked `userInvocable:!1` (`/artifact-design`, which v2.1.252 still advertised, and `/keybindings-help`) is dropped from the slash menu and the `-p` init message, but `findCommand` matches on name alone, so typing it still runs it. Keep such entries in the list.
- A `local` command can be probed without spending tokens: `ANTHROPIC_API_KEY=sk-ant-dummy claude --bare -p /name` prints `isn't available in this environment` for one whose gate or availability check fails (`/restart`), and the command's own output for one that runs (`/list-agents`). The CLI sends a name the registry does not hold (`/install`, `/version`) to the model as a prompt, so the request fails on the dummy key with `Invalid API key`. Builds from v2.1.323 through v2.1.354 answer that way; earlier ones printed `Unknown command`. Prompt-type skills reach for the API too, so that answer does not tell an unregistered name from a skill.
- User-installed skills (`~/.claude/skills/`) and custom commands (`~/.claude/commands/`) are not built-in; they are handled by dynamic discovery at tab-completion time, alongside their project-level counterparts.
- Commands and skills that a plugin (`~/.claude/plugins/`) brings in are out of scope for both lists. Which ones are active in a given directory follows from the install scope recorded in `installed_plugins.json` and from the `enabledPlugins` settings in effect there, and completion can read back neither dependably. Offering an entry the CLI would refuse costs more than omitting it, so leave those entries out.
- `/plugin-authoring` ships in the binary but comes from the built-in plugin `cc-plugin-plugin-authoring`, which the user can disable, so the plugin rule above keeps it out. Checked in v2.1.354.
- `/radio` and `/stickers` have needed the built-in plugin `cc-plugin-promos` ("Extras" in `/plugin`) since v2.1.333, but they stay in the list. The plugin is on by default, and with it off the CLI still recognizes both names and answers that Extras has to be turned on in `/plugin`. Checked in v2.1.354.
- `--resume` completion reads two formats out of the binary rather than out of the docs, so re-check both when a release changes how transcripts are stored. The working directory is turned into a project directory name by `path.replace(/[^a-zA-Z0-9]/g, "-")`, truncated to 200 characters with a base36 hash of the path appended past that. A title is resolved by lowercasing and trimming both sides and comparing in full against `customTitle ?? aiTitle`, over the sessions of the working directory and the git worktrees it resolves to; one match resumes outright, anything else opens the picker with the string as a search term. Only `customTitle` is offered: `aiTitle` is auto-generated, collides often, and would bury the titles a user chose.
- Background-session completion (`claude attach|logs|stop|kill|rm|respawn`) reads `~/.claude/jobs/<id>/state.json`, where `<id>` is 8 lowercase hex characters (other entries such as `pins.json` are not jobs), and ordering follows the `state.json` mtime. The name is the top-level `"name"` key of that pretty-printed file, indented two spaces; the key is optional. A job is running when its id is a key under `workers` in `~/.claude/daemon/roster.json`, indented four spaces, and a missing roster means nothing runs. The CLI resolves `<id|name>` by id prefix first, and a word that matches `^[a-f0-9]{1,8}$` once lowercased and trimmed is always an id; otherwise a job whose lowercased name equals or contains the text matches, and the CLI refuses when more than one job matches across all jobs, stopped ones included. A job that has not settled also matches when its task text (`intent`, `displayIntent`) contains the text; completion does not check task text, so such a collision can still refuse an offered name. Completion therefore offers a name only when it is not hex-like, not a substring of another job's name (identical names drop each other), and has no backslash. `attach` offers every id and the running jobs' names, `rm` offers every id, `logs` offers running ids and names only because it refuses stopped sessions by id and by name (checked in v2.1.290), and `stop`, `kill`, and `respawn` offer running ids only; `respawn`'s running-only rule is inferred from the help text of `--all`, not tested.
- `/agents` is intentionally excluded: its interactive wizard was removed in favor of `.claude/agents/` in v2.1.198, and its TUI menu entry is a tombstone marked "(removed)".
- `/extra-usage` is included even though it is hidden and describes itself as "Renamed to /usage-credits". Unlike the `/agents` tombstone it still carries a real `isEnabled` and `load`, and its gate reads `DISABLE_EXTRA_USAGE_COMMAND` and then login and plan state, which leaves the command runnable for some accounts.

## Model Update Procedure

How to update the `--model` and `--fallback-model` value completions when Anthropic releases a new model or retires an existing one.

### Source of Truth

- [Claude API models overview](https://platform.claude.com/docs/en/about-claude/models/overview) -- current models, API IDs, and aliases
- [Model status table](https://platform.claude.com/docs/en/about-claude/model-deprecations#model-status) -- lifecycle state (Active, Legacy, Deprecated, Retired), deprecation dates, and retirement dates

### Update Steps

1. Fetch both pages above.
2. Identify model changes:
   - New current-generation models (add API ID and alias).
   - Models whose status moved off Active in the model status table (drop them per step 4).
   - Aliases added or removed for existing snapshot IDs.
3. Update the `compgen -W` list for `--model` and `--fallback-model` in `claude-completion.bash`. Keep:
   - Claude Code aliases: `default`, `best`, `sonnet`, `opus`, `haiku`, `fable`, `sonnet[1m]`, `opus[1m]`, `fable[1m]`, `opusplan`.
   - All current model API IDs and their aliases, including limited-availability models such as the `claude-mythos-*` IDs. Claude Code has no `mythos` alias (v2.1.354 reports `--model mythos` as an unrecognized model), so only the full IDs go in.
   - Older models still actively used by Claude Code (e.g., `claude-opus-4-7` for `/fast` mode).
4. Drop entries by lifecycle state, checking every model ID already in the list, not just the ones the release touched:
   - Retired: remove immediately, because requests to these models fail.
   - Deprecated: remove once the retirement date falls within 6 months, to avoid steering users to expiring IDs.
   - Legacy: keep while Claude Code still accepts the model, and re-check on the next update.

### Verify

- `bats tests/completion.bats` -- all tests pass.
- `bash -c 'source claude-completion.bash; COMP_WORDS=(claude --model ""); COMP_CWORD=2; COMPREPLY=(); _claude_bash_completion; printf "%s\n" "${COMPREPLY[@]}"'` lists the expected model IDs.

## Release Tags

Name release tags `vX.Y.Z`, such as `v0.3.11`. Tags up to `0.3.10` predate the prefix and keep their bare names.
