#!/usr/bin/env bats

# Helper: simulate bash completion at a given cursor position.
# Usage: _simulate_completion "word0" "word1" ... -- cword_index
# Sets COMP_WORDS, COMP_CWORD, calls the completion function, and
# leaves COMPREPLY populated for assertions.
# The separator is the last `--`, so a word that is itself `--` can be passed.
_simulate_completion() {
  local args=("$@")
  local words=()
  local sep=-1 i
  for ((i = 0; i < ${#args[@]}; i++)); do
    [[ "${args[i]}" == "--" ]] && sep="$i"
  done
  [[ "$sep" -ge 0 ]] || return 1
  for ((i = 0; i < sep; i++)); do
    words+=("${args[i]}")
  done

  COMP_WORDS=("${words[@]}")
  COMP_CWORD="${args[sep + 1]}"
  _set_comp_line
  COMPREPLY=()
  _claude_bash_completion
}

# Helper: simulate completion from a literal command line, with the cursor at
# its end. Splits the line into COMP_WORDS the way bash does, so that a word
# carrying a colon or an equals sign arrives in the fragments a real shell
# would hand over, with a run of the two kept as one fragment.
# Usage: _simulate_line "claude -r dev:cleanbot:"
_simulate_line() {
  local line="$1" field head run
  local -a fields
  read -r -a fields <<< "$line"
  COMP_WORDS=()
  for field in "${fields[@]}"; do
    while [[ "$field" == *[:=]* ]]; do
      head="${field%%[:=]*}"
      [[ -n "$head" ]] && COMP_WORDS+=("$head")
      field="${field#"$head"}"
      run="${field%%[^:=]*}"
      COMP_WORDS+=("$run")
      field="${field#"$run"}"
    done
    [[ -n "$field" ]] && COMP_WORDS+=("$field")
  done
  [[ "$line" == *" " ]] && COMP_WORDS+=("")
  COMP_CWORD=$((${#COMP_WORDS[@]} - 1))
  COMP_LINE="$line"
  COMP_POINT="${#line}"
  COMPREPLY=()
  _claude_bash_completion
}

# Helper: stub out compopt, which bash-completion's filedir calls and which
# fails outside a live completion such as the simulated ones here.
_stub_compopt() {
  compopt() { :; }
}

# Helper: derive COMP_LINE and COMP_POINT from COMP_WORDS and COMP_CWORD,
# the way bash hands them to a completion function. The package parser reads
# the line rather than the words, so the fallback and the bash-completion
# paths only agree once both are set.
_set_comp_line() {
  COMP_LINE="${COMP_WORDS[*]}"
  local consumed="${COMP_WORDS[*]:0:COMP_CWORD+1}"
  COMP_POINT="${#consumed}"
}

# BASH_COMPLETION_LIB points at an installed bash_completion to exercise the
# package path; leaving it unset covers the fallback path instead. Setting
# BASH_COMPLETION_DROP_DEPRECATED drops the pre-2.12 aliases that a compat
# file restores, which is the only way to reach the current interface on a
# distribution that ships that file.
setup() {
  if [[ -n "${BASH_COMPLETION_LIB:-}" ]]; then
    # shellcheck disable=SC1090
    source "$BASH_COMPLETION_LIB"
    if [[ -n "${BASH_COMPLETION_DROP_DEPRECATED:-}" ]]; then
      unset -f _init_completion _filedir
    fi
  fi
  source "$BATS_TEST_DIRNAME/../claude-completion.bash"
}

# --- colon-separated words ---

@test "a flag is still recognized past a colon in its value" {
  _simulate_line "claude --permission-mode a:"
  [[ "${#COMPREPLY[@]}" -eq 0 ]]
  _simulate_line "claude --permission-mode "
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" plan "* ]]
}

@test "a colon in the value does not split the word being matched" {
  _simulate_line "claude --tools Web"
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" WebFetch "* ]]
  [[ "$joined" == *" WebSearch "* ]]
}

@test "candidates are trimmed to what bash will replace" {
  _simulate_line "claude --permission-mode "
  local before=" ${COMPREPLY[*]} "
  [[ "$before" == *" acceptEdits "* ]]
  COMP_WORDBREAKS=":"
  COMPREPLY=(a:b:c a:b:d)
  _claude_ltrim_colon "a:b:"
  [[ "${COMPREPLY[0]}" == "c" ]]
  [[ "${COMPREPLY[1]}" == "d" ]]
}

@test "candidates are left alone when nothing was typed before a colon" {
  COMP_WORDBREAKS=":"
  COMPREPLY=(alpha beta)
  _claude_ltrim_colon "al"
  [[ "${COMPREPLY[0]}" == "alpha" ]]
  [[ "${COMPREPLY[1]}" == "beta" ]]
}

# --- flag value completions ---

@test "--model completes with model values" {
  _simulate_completion "claude" "--model" "" -- 2
  [[ "${#COMPREPLY[@]}" -gt 0 ]]
  local joined="${COMPREPLY[*]}"
  [[ "$joined" == *"sonnet"* ]]
  [[ "$joined" == *"opus"* ]]
  [[ "$joined" == *"haiku"* ]]
  [[ "$joined" == *"default"* ]]
}

@test "--model completes with claude-fable-5-2 and its 1M variant" {
  _simulate_completion "claude" "--model" "" -- 2
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" claude-fable-5-2 "* ]]
  [[ "$joined" == *" claude-fable-5-2[1m] "* ]]
}

@test "--model completes with claude-fable-5-1 and its 1M variant" {
  _simulate_completion "claude" "--model" "" -- 2
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" claude-fable-5-1 "* ]]
  [[ "$joined" == *" claude-fable-5-1[1m] "* ]]
}

@test "--model completes with claude-fable-5" {
  _simulate_completion "claude" "--model" "" -- 2
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" claude-fable-5 "* ]]
}

@test "--model completes with the claude-mythos IDs and their 1M variants, with no mythos alias" {
  _simulate_completion "claude" "--model" "claude-mythos" -- 2
  [[ "${#COMPREPLY[@]}" -eq 6 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" claude-mythos-5-2 "* ]]
  [[ "$joined" == *" claude-mythos-5-2[1m] "* ]]
  [[ "$joined" == *" claude-mythos-5-1 "* ]]
  [[ "$joined" == *" claude-mythos-5-1[1m] "* ]]
  [[ "$joined" == *" claude-mythos-5 "* ]]
  [[ "$joined" == *" claude-mythos-5[1m] "* ]]
  _simulate_completion "claude" "--model" "myth" -- 2
  [[ "${#COMPREPLY[@]}" -eq 0 ]]
}

@test "--model completes with claude-sonnet-5" {
  _simulate_completion "claude" "--model" "" -- 2
  local joined="${COMPREPLY[*]}"
  [[ "$joined" == *"claude-sonnet-5"* ]]
}

@test "--model completes with claude-opus-5 and its 1M variant" {
  _simulate_completion "claude" "--model" "" -- 2
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" claude-opus-5 "* ]]
  [[ "$joined" == *" claude-opus-5[1m] "* ]]
}

@test "--model completes with claude-opus-5-5 and its 1M variant" {
  _simulate_completion "claude" "--model" "" -- 2
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" claude-opus-5-5 "* ]]
  [[ "$joined" == *" claude-opus-5-5[1m] "* ]]
}

@test "--model completes with claude-sonnet-5-5 and its 1M variant" {
  _simulate_completion "claude" "--model" "" -- 2
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" claude-sonnet-5-5 "* ]]
  [[ "$joined" == *" claude-sonnet-5-5[1m] "* ]]
}

@test "--model completes with claude-opus-5-6 and its 1M variant" {
  _simulate_completion "claude" "--model" "claude-opus-5-6" -- 2
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" claude-opus-5-6 "* ]]
  [[ "$joined" == *" claude-opus-5-6[1m] "* ]]
}

@test "--model completes with claude-sonnet-5-6 and its 1M variant" {
  _simulate_completion "claude" "--model" "claude-sonnet-5-6" -- 2
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" claude-sonnet-5-6 "* ]]
  [[ "$joined" == *" claude-sonnet-5-6[1m] "* ]]
}

@test "--model completes with claude-haiku-5-5 and its 1M variant" {
  _simulate_completion "claude" "--model" "" -- 2
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" claude-haiku-5-5 "* ]]
  [[ "$joined" == *" claude-haiku-5-5[1m] "* ]]
}

@test "--model completes with fable aliases" {
  _simulate_completion "claude" "--model" "" -- 2
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" fable "* ]]
  [[ "$joined" == *" fable[1m] "* ]]
  [[ "$joined" == *" claude-fable-5[1m] "* ]]
}

@test "--fallback-model completes with model values" {
  _simulate_completion "claude" "--fallback-model" "" -- 2
  [[ "${#COMPREPLY[@]}" -gt 0 ]]
  local joined="${COMPREPLY[*]}"
  [[ "$joined" == *"sonnet"* ]]
}

@test "--advisor completes with model values" {
  _simulate_completion "claude" "--advisor" "" -- 2
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" opus "* ]]
  [[ "$joined" == *" fable "* ]]
}

@test "/model completes with model values" {
  _simulate_completion "claude" "/model" "" -- 2
  [[ "${#COMPREPLY[@]}" -gt 0 ]]
  local joined="${COMPREPLY[*]}"
  [[ "$joined" == *"sonnet"* ]]
  [[ "$joined" == *"opus"* ]]
  [[ "$joined" == *"haiku"* ]]
  [[ "$joined" == *"default"* ]]
}

@test "--output-format completes with format values" {
  _simulate_completion "claude" "--output-format" "" -- 2
  [[ "${#COMPREPLY[@]}" -eq 3 ]]
  local joined="${COMPREPLY[*]}"
  [[ "$joined" == *"text"* ]]
  [[ "$joined" == *"json"* ]]
  [[ "$joined" == *"stream-json"* ]]
}

@test "--input-format completes with format values" {
  _simulate_completion "claude" "--input-format" "" -- 2
  [[ "${#COMPREPLY[@]}" -eq 2 ]]
  local joined="${COMPREPLY[*]}"
  [[ "$joined" == *"text"* ]]
  [[ "$joined" == *"stream-json"* ]]
}

@test "--permission-mode completes with mode values" {
  _simulate_completion "claude" "--permission-mode" "" -- 2
  [[ "${#COMPREPLY[@]}" -eq 7 ]]
  local joined="${COMPREPLY[*]}"
  [[ "$joined" == *"default"* ]]
  [[ "$joined" == *"auto"* ]]
  [[ "$joined" == *"manual"* ]]
  [[ "$joined" == *"plan"* ]]
}

@test "--effort completes with effort levels" {
  _simulate_completion "claude" "--effort" "" -- 2
  [[ "${#COMPREPLY[@]}" -eq 5 ]]
  local joined="${COMPREPLY[*]}"
  [[ "$joined" == *"low"* ]]
  [[ "$joined" == *"medium"* ]]
  [[ "$joined" == *"high"* ]]
  [[ "$joined" == *"xhigh"* ]]
  [[ "$joined" == *"max"* ]]
}

@test "/code-review completes with effort levels and ultra" {
  _simulate_completion "claude" "/code-review" "" -- 2
  [[ "${#COMPREPLY[@]}" -eq 6 ]]
  local joined="${COMPREPLY[*]}"
  [[ "$joined" == *"low"* ]]
  [[ "$joined" == *"medium"* ]]
  [[ "$joined" == *"high"* ]]
  [[ "$joined" == *"xhigh"* ]]
  [[ "$joined" == *"max"* ]]
  [[ "$joined" == *"ultra"* ]]
}

@test "/code-review with --c completes to --comment" {
  _simulate_completion "claude" "/code-review" "--c" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--comment" ]]
}

@test "/code-review after effort with --c completes to --comment" {
  _simulate_completion "claude" "/code-review" "high" "--c" -- 3
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--comment" ]]
}

@test "/code-review with --f completes to --fix" {
  _simulate_completion "claude" "/code-review" "--f" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--fix" ]]
}

@test "/code-review with -- completes all of its flags" {
  _simulate_completion "claude" "/code-review" "--" -- 2
  [[ "${#COMPREPLY[@]}" -eq 8 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" --comment "* ]]
  [[ "$joined" == *" --fix "* ]]
  [[ "$joined" == *" --include-nits "* ]]
  [[ "$joined" == *" --include-pre-existing "* ]]
  [[ "$joined" == *" --max-findings "* ]]
  [[ "$joined" == *" --no-post "* ]]
  [[ "$joined" == *" --post "* ]]
  [[ "$joined" == *" --stack "* ]]
}

@test "/code-review with --m completes to --max-findings" {
  _simulate_completion "claude" "/code-review" "--m" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--max-findings" ]]
}

@test "/code-review with --p completes to --post" {
  _simulate_completion "claude" "/code-review" "--p" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--post" ]]
}

@test "/code-review --max-findings completes with all and default" {
  _simulate_completion "claude" "/code-review" "--max-findings" "" -- 3
  [[ "${#COMPREPLY[@]}" -eq 2 ]]
  [[ "${COMPREPLY[*]}" == "all default" ]]
}

@test "/code-review flags still complete after --max-findings all" {
  _simulate_completion "claude" "/code-review" "--max-findings" "all" "--f" -- 4
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--fix" ]]
}

@test "--max-findings is not offered outside /code-review" {
  _simulate_completion "claude" "--m" -- 1
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" != *" --max-findings "* ]]
}

@test "--desktop is in flags" {
  local joined=" ${_CLAUDE_FLAGS[*]} "
  [[ "$joined" == *" --desktop "* ]]
}

@test "/plugin completes with subcommands" {
  _simulate_completion "claude" "/plugin" "" -- 2
  [[ "${#COMPREPLY[@]}" -eq 6 ]]
  local joined="${COMPREPLY[*]}"
  [[ "$joined" == *"install"* ]]
  [[ "$joined" == *"uninstall"* ]]
  [[ "$joined" == *"enable"* ]]
  [[ "$joined" == *"disable"* ]]
  [[ "$joined" == *"list"* ]]
  [[ "$joined" == *"marketplace"* ]]
}

@test "/plugin with inst completes to install only" {
  _simulate_completion "claude" "/plugin" "inst" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "install" ]]
}

@test "/plugin marketplace completes with sub-subcommands" {
  _simulate_completion "claude" "/plugin" "marketplace" "" -- 3
  [[ "${#COMPREPLY[@]}" -eq 4 ]]
  local joined="${COMPREPLY[*]}"
  [[ "$joined" == *"add"* ]]
  [[ "$joined" == *"remove"* ]]
  [[ "$joined" == *"list"* ]]
  [[ "$joined" == *"update"* ]]
}

@test "/plugin subcommand completion does not include slash commands" {
  _simulate_completion "claude" "/plugin" "" -- 2
  local joined="${COMPREPLY[*]}"
  [[ "$joined" != *"/help"* ]]
}

@test "marketplace sub-subcommands only complete within /plugin context" {
  _simulate_completion "claude" "/code-review" "marketplace" "" -- 3
  local joined="${COMPREPLY[*]}"
  [[ "$joined" != *"add"* ]]
  [[ "$joined" != *"update"* ]]
}

@test "flag completion outside /code-review does not include --comment" {
  _simulate_completion "claude" "--c" -- 1
  local joined="${COMPREPLY[*]}"
  [[ "$joined" != *"--comment"* ]]
  [[ "$joined" == *"--chrome"* ]]
  [[ "$joined" == *"--continue"* ]]
}

@test "--setting-sources completes with source values" {
  _simulate_completion "claude" "--setting-sources" "" -- 2
  [[ "${#COMPREPLY[@]}" -eq 3 ]]
  local joined="${COMPREPLY[*]}"
  [[ "$joined" == *"user"* ]]
  [[ "$joined" == *"project"* ]]
  [[ "$joined" == *"local"* ]]
}

@test "--model filters by partial input" {
  _simulate_completion "claude" "--model" "son" -- 2
  [[ "${#COMPREPLY[@]}" -ge 1 ]]
  local joined="${COMPREPLY[*]}"
  [[ "$joined" == *"sonnet"* ]]
  # Should not contain non-matching values
  [[ "$joined" != *"opus"* ]]
}

@test "flag value completion returns 0 and does not fall through" {
  _simulate_completion "claude" "--effort" "" -- 2
  # Should have completions (not fall through to slash commands)
  [[ "${#COMPREPLY[@]}" -gt 0 ]]
  # Should not contain slash commands
  local joined="${COMPREPLY[*]}"
  [[ "$joined" != *"/help"* ]]
}

# --- flag completions ---

@test "cur starting with -- completes flags" {
  _simulate_completion "claude" "--mo" -- 1
  [[ "${#COMPREPLY[@]}" -ge 1 ]]
  local joined="${COMPREPLY[*]}"
  [[ "$joined" == *"--model"* ]]
}

@test "cur starting with - completes short flags" {
  _simulate_completion "claude" "-" -- 1
  [[ "${#COMPREPLY[@]}" -gt 0 ]]
  local joined="${COMPREPLY[*]}"
  [[ "$joined" == *"-h"* ]]
  [[ "$joined" == *"-v"* ]]
  [[ "$joined" == *"-p"* ]]
}

@test "flag completion does not include slash commands" {
  _simulate_completion "claude" "--" -- 1
  local joined="${COMPREPLY[*]}"
  [[ "$joined" != *"/help"* ]]
}

@test "_CLAUDE_BUILTIN_COMMANDS includes /rate-limit-options" {
  local joined=" ${_CLAUDE_BUILTIN_COMMANDS[*]} "
  [[ "$joined" == *" /rate-limit-options "* ]]
}

@test "_CLAUDE_BUILTIN_COMMANDS array has 142 entries" {
  [[ "${#_CLAUDE_BUILTIN_COMMANDS[@]}" -eq 142 ]]
}

@test "/artifact-diagramming is in builtin commands" {
  local joined="${_CLAUDE_BUILTIN_COMMANDS[*]}"
  [[ "$joined" == *"/artifact-diagramming"* ]]
}

@test "/proactive is in builtin commands" {
  local joined="${_CLAUDE_BUILTIN_COMMANDS[*]}"
  [[ "$joined" == *"/proactive"* ]]
}

@test "/team-onboarding is in builtin commands" {
  local joined="${_CLAUDE_BUILTIN_COMMANDS[*]}"
  [[ "$joined" == *"/team-onboarding"* ]]
}

@test "/ultraplan is no longer in builtin commands" {
  local joined=" ${_CLAUDE_BUILTIN_COMMANDS[*]} "
  [[ "$joined" != *" /ultraplan "* ]]
}

@test "/output-style is in builtin commands" {
  local joined=" ${_CLAUDE_BUILTIN_COMMANDS[*]} "
  [[ "$joined" == *" /output-style "* ]]
}

@test "/skill-doctor is not in builtin commands" {
  local joined=" ${_CLAUDE_BUILTIN_COMMANDS[*]} "
  [[ "$joined" != *" /skill-doctor "* ]]
}

@test "/extra-usage is in builtin commands" {
  local joined=" ${_CLAUDE_BUILTIN_COMMANDS[*]} "
  [[ "$joined" == *" /extra-usage "* ]]
}

@test "/recap is in builtin commands" {
  local joined="${_CLAUDE_BUILTIN_COMMANDS[*]}"
  [[ "$joined" == *"/recap"* ]]
}

@test "/undo is in builtin commands" {
  local joined="${_CLAUDE_BUILTIN_COMMANDS[*]}"
  [[ "$joined" == *"/undo"* ]]
}

@test "/focus is in builtin commands" {
  local joined="${_CLAUDE_BUILTIN_COMMANDS[*]}"
  [[ "$joined" == *"/focus"* ]]
}

@test "/tui is in builtin commands" {
  local joined="${_CLAUDE_BUILTIN_COMMANDS[*]}"
  [[ "$joined" == *"/tui"* ]]
}

@test "/fewer-permission-prompts is in builtin commands" {
  local joined="${_CLAUDE_BUILTIN_COMMANDS[*]}"
  [[ "$joined" == *"/fewer-permission-prompts"* ]]
}

@test "/reload-skills is in builtin commands" {
  local joined="${_CLAUDE_BUILTIN_COMMANDS[*]}"
  [[ "$joined" == *"/reload-skills"* ]]
}

@test "/simplify is in builtin commands" {
  local joined="${_CLAUDE_BUILTIN_COMMANDS[*]}"
  [[ "$joined" == *"/simplify"* ]]
}

@test "/cd is in builtin commands" {
  local joined="${_CLAUDE_BUILTIN_COMMANDS[*]}"
  [[ "$joined" == *"/cd"* ]]
}

@test "/background is in builtin commands" {
  local joined="${_CLAUDE_BUILTIN_COMMANDS[*]}"
  [[ "$joined" == *"/background"* ]]
}

@test "/bg is in builtin commands" {
  local joined="${_CLAUDE_BUILTIN_COMMANDS[*]}"
  [[ "$joined" == *"/bg"* ]]
}

@test "/dataviz is in builtin commands" {
  local joined="${_CLAUDE_BUILTIN_COMMANDS[*]}"
  [[ "$joined" == *"/dataviz"* ]]
}

@test "/checkup is in builtin commands" {
  local joined="${_CLAUDE_BUILTIN_COMMANDS[*]}"
  [[ "$joined" == *"/checkup"* ]]
}

@test "/run is in builtin commands" {
  local joined=" ${_CLAUDE_BUILTIN_COMMANDS[*]} "
  [[ "$joined" == *" /run "* ]]
}

@test "/run-skill-generator is in builtin commands" {
  local joined="${_CLAUDE_BUILTIN_COMMANDS[*]}"
  [[ "$joined" == *"/run-skill-generator"* ]]
}

@test "/artifacts is in builtin commands" {
  local joined=" ${_CLAUDE_BUILTIN_COMMANDS[*]} "
  [[ "$joined" == *" /artifacts "* ]]
}

@test "/auto-mode-setup is in builtin commands" {
  local joined=" ${_CLAUDE_BUILTIN_COMMANDS[*]} "
  [[ "$joined" == *" /auto-mode-setup "* ]]
}

@test "commands gated off by default are not in builtin commands" {
  local joined=" ${_CLAUDE_BUILTIN_COMMANDS[*]} "
  [[ "$joined" != *" /access "* ]]
  [[ "$joined" != *" /big-bets "* ]]
  [[ "$joined" != *" /claude-approvals "* ]]
  [[ "$joined" != *" /cloud-plugins "* ]]
  [[ "$joined" != *" /eval-builder "* ]]
  [[ "$joined" != *" /notifications "* ]]
  [[ "$joined" != *" /project "* ]]
  [[ "$joined" != *" /restart "* ]]
  [[ "$joined" != *" /send-to-project "* ]]
  [[ "$joined" != *" /tags "* ]]
  [[ "$joined" != *" /update "* ]]
  [[ "$joined" != *" /use-case "* ]]
}

@test "/autocompact is in builtin commands" {
  local joined="${_CLAUDE_BUILTIN_COMMANDS[*]}"
  [[ "$joined" == *"/autocompact"* ]]
}

@test "/design-sync is in builtin commands" {
  local joined="${_CLAUDE_BUILTIN_COMMANDS[*]}"
  [[ "$joined" == *"/design-sync"* ]]
}

@test "commands behind a disabled feature flag are not in builtin commands" {
  local joined=" ${_CLAUDE_BUILTIN_COMMANDS[*]} "
  [[ "$joined" != *" /import "* ]]
}

@test "/desktop and its /app alias are in builtin commands" {
  local joined=" ${_CLAUDE_BUILTIN_COMMANDS[*]} "
  [[ "$joined" == *" /desktop "* ]]
  [[ "$joined" == *" /app "* ]]
}

@test "/changelog and its /release-notes alias are in builtin commands" {
  local joined=" ${_CLAUDE_BUILTIN_COMMANDS[*]} "
  [[ "$joined" == *" /changelog "* ]]
  [[ "$joined" == *" /release-notes "* ]]
}

@test "/slides and /whiteboard are in builtin commands" {
  local joined=" ${_CLAUDE_BUILTIN_COMMANDS[*]} "
  [[ "$joined" == *" /slides "* ]]
  [[ "$joined" == *" /whiteboard "* ]]
}

@test "/ship and /steward complete along with their aliases" {
  _simulate_completion "claude" "/ship" -- 1
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" /ship "* ]]
  [[ "$joined" == *" /ship:review "* ]]
  [[ "$joined" == *" /ship:steward "* ]]
  _simulate_completion "claude" "/stew" -- 1
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "/steward" ]]
}

@test "a command alias completes past its colon" {
  _simulate_line "claude /ship:r"
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "review" ]]
}

@test "/design-login is no longer in builtin commands" {
  local joined=" ${_CLAUDE_BUILTIN_COMMANDS[*]} "
  [[ "$joined" != *" /design-login "* ]]
}

@test "/radio is in builtin commands" {
  local joined=" ${_CLAUDE_BUILTIN_COMMANDS[*]} "
  [[ "$joined" == *" /radio "* ]]
}

@test "/list-agents and its /peers alias are in builtin commands" {
  local joined=" ${_CLAUDE_BUILTIN_COMMANDS[*]} "
  [[ "$joined" == *" /list-agents "* ]]
  [[ "$joined" == *" /peers "* ]]
}

@test "commands gated by account or provider are in builtin commands" {
  local joined=" ${_CLAUDE_BUILTIN_COMMANDS[*]} "
  [[ "$joined" == *" /setup-bedrock "* ]]
  [[ "$joined" == *" /setup-vertex "* ]]
  [[ "$joined" == *" /web-setup "* ]]
}

@test "/workflow-authoring is in builtin commands" {
  local joined=" ${_CLAUDE_BUILTIN_COMMANDS[*]} "
  [[ "$joined" == *" /workflow-authoring "* ]]
}

@test "/teleport is in builtin commands" {
  local joined="${_CLAUDE_BUILTIN_COMMANDS[*]}"
  [[ "$joined" == *"/teleport"* ]]
}

@test "/deep-research is in builtin commands" {
  local joined="${_CLAUDE_BUILTIN_COMMANDS[*]}"
  [[ "$joined" == *"/deep-research"* ]]
}

@test "/subtask is in builtin commands" {
  local joined="${_CLAUDE_BUILTIN_COMMANDS[*]}"
  [[ "$joined" == *"/subtask"* ]]
}

@test "hidden slash command aliases are in builtin commands" {
  local joined=" ${_CLAUDE_BUILTIN_COMMANDS[*]} "
  [[ "$joined" == *" /name "* ]]
  [[ "$joined" == *" /routines "* ]]
  [[ "$joined" == *" /share "* ]]
  [[ "$joined" == *" /tp "* ]]
}

@test "/agents is no longer in builtin commands" {
  local joined=" ${_CLAUDE_BUILTIN_COMMANDS[*]} "
  [[ "$joined" != *" /agents "* ]]
}

@test "/remember is no longer in builtin commands" {
  local joined=" ${_CLAUDE_BUILTIN_COMMANDS[*]} "
  [[ "$joined" != *" /remember "* ]]
}

@test "/stuck is no longer in builtin commands" {
  local joined=" ${_CLAUDE_BUILTIN_COMMANDS[*]} "
  [[ "$joined" != *" /stuck "* ]]
}

@test "--safe-mode is in flags" {
  local joined="${_CLAUDE_FLAGS[*]}"
  [[ "$joined" == *"--safe-mode"* ]]
}

@test "--bg and --background are in flags" {
  local joined="${_CLAUDE_FLAGS[*]}"
  [[ "$joined" == *"--bg"* ]]
  [[ "$joined" == *"--background"* ]]
}

@test "--ax-screen-reader is in flags" {
  local joined="${_CLAUDE_FLAGS[*]}"
  [[ "$joined" == *"--ax-screen-reader"* ]]
}

@test "--plugin-url is in flags" {
  local joined="${_CLAUDE_FLAGS[*]}"
  [[ "$joined" == *"--plugin-url"* ]]
}

@test "--restricted is in flags" {
  local joined=" ${_CLAUDE_FLAGS[*]} "
  [[ "$joined" == *" --restricted "* ]]
}

@test "--forward-subagent-text is in flags" {
  local joined="${_CLAUDE_FLAGS[*]}"
  [[ "$joined" == *"--forward-subagent-text"* ]]
}

@test "--remote-control is in flags" {
  local joined=" ${_CLAUDE_FLAGS[*]} "
  [[ "$joined" == *" --remote-control "* ]]
}

@test "--mcp-debug is no longer in flags" {
  local joined=" ${_CLAUDE_FLAGS[*]} "
  [[ "$joined" != *" --mcp-debug "* ]]
}

@test "--prompt-suggestions completes with choice values" {
  _simulate_completion "claude" "--prompt-suggestions" "" -- 2
  [[ "${#COMPREPLY[@]}" -gt 0 ]]
  local joined="${COMPREPLY[*]}"
  [[ "$joined" == *"true"* ]]
  [[ "$joined" == *"false"* ]]
}

@test "--system-prompt-snapshot is in flags" {
  local joined=" ${_CLAUDE_FLAGS[*]} "
  [[ "$joined" == *" --system-prompt-snapshot "* ]]
}

@test "--system-prompt-snapshot completes with on and off" {
  _simulate_completion "claude" "--system-prompt-snapshot" "" -- 2
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" on "* ]]
  [[ "$joined" == *" off "* ]]
}

@test "subcommand is found past --system-prompt-snapshot and its value" {
  _simulate_completion "claude" "--system-prompt-snapshot" "on" "mc" -- 3
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "mcp" ]]
}

@test "--teleport is in flags" {
  local joined=" ${_CLAUDE_FLAGS[*]} "
  [[ "$joined" == *" --teleport "* ]]
}

@test "cloud session and context flags are in flags" {
  local joined=" ${_CLAUDE_FLAGS[*]} "
  [[ "$joined" == *" --autocompact "* ]]
  [[ "$joined" == *" --cloud "* ]]
  [[ "$joined" == *" --environment "* ]]
}

@test "--permission-prompts and --permission-prompt-tool are in flags" {
  local joined=" ${_CLAUDE_FLAGS[*]} "
  [[ "$joined" == *" --permission-prompts "* ]]
  [[ "$joined" == *" --permission-prompt-tool "* ]]
}

@test "--permission-prompts completes with target values" {
  _simulate_completion "claude" "--permission-prompts" "" -- 2
  [[ "${#COMPREPLY[@]}" -eq 2 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" host "* ]]
  [[ "$joined" == *" none "* ]]
}

@test "--append-subagent-system-prompt-file is in flags" {
  local joined=" ${_CLAUDE_FLAGS[*]} "
  [[ "$joined" == *" --append-subagent-system-prompt-file "* ]]
}

@test "--autocompact completes with window size values" {
  _simulate_completion "claude" "--autocompact" "" -- 2
  [[ "${#COMPREPLY[@]}" -eq 5 ]]
  local joined="${COMPREPLY[*]}"
  [[ "$joined" == *"auto"* ]]
  [[ "$joined" == *"100k"* ]]
  [[ "$joined" == *"1m"* ]]
}

@test "_CLAUDE_FLAGS includes --client-data-url" {
  local joined=" ${_CLAUDE_FLAGS[*]} "
  [[ "$joined" == *" --client-data-url "* ]]
}

@test "_CLAUDE_FLAGS includes --advisor" {
  local joined=" ${_CLAUDE_FLAGS[*]} "
  [[ "$joined" == *" --advisor "* ]]
}

@test "--allow-account-switch and --metadata are in flags" {
  local joined=" ${_CLAUDE_FLAGS[*]} "
  [[ "$joined" == *" --allow-account-switch "* ]]
  [[ "$joined" == *" --metadata "* ]]
}

@test "subcommand is found past --metadata and its value" {
  _simulate_line "claude --metadata size=large mc"
  [[ "${COMPREPLY[*]}" == "mcp" ]]
  _simulate_line "claude --metadata=size=large mc"
  [[ "${COMPREPLY[*]}" == "mcp" ]]
}

@test "subcommand is found past a flag joined to its value by an equals sign" {
  _simulate_line "claude --model=opus mc"
  [[ "${COMPREPLY[*]}" == "mcp" ]]
  _simulate_line "claude --model=opus mcp add-j"
  [[ "${COMPREPLY[*]}" == "add-json" ]]
}

@test "a value completes right after the equals sign" {
  _simulate_line "claude --effort="
  [[ "${COMPREPLY[*]}" == "${_CLAUDE_EFFORT_LEVELS[*]}" ]]
  _simulate_line "claude --tools="
  [[ "${#COMPREPLY[@]}" -eq "${#_CLAUDE_TOOL_NAMES[@]}" ]]
}

@test "a value completes from what is typed after the equals sign" {
  _simulate_line "claude --effort=lo"
  [[ "${COMPREPLY[*]}" == "low" ]]
  _simulate_line "claude mcp add --scope=us"
  [[ "${COMPREPLY[*]}" == "user" ]]
}

@test "subcommands are not offered as a value after an equals sign" {
  _simulate_line "claude --model=d"
  [[ "${COMPREPLY[*]}" == "default" ]]
  _simulate_line "claude --name="
  [[ "${#COMPREPLY[@]}" -eq 0 ]]
  _simulate_line "claude --metadata size=l"
  [[ "${#COMPREPLY[@]}" -eq 0 ]]
  _simulate_line "claude self-hosted-runner --api-url="
  [[ "${#COMPREPLY[@]}" -eq 0 ]]
}

@test "a flag can follow an equals sign that leaves the value empty" {
  _simulate_line "claude --tools= --mo"
  [[ "${COMPREPLY[*]}" == "--model" ]]
  _simulate_line "claude --tools= --model opus mc"
  [[ "${COMPREPLY[*]}" == "mcp" ]]
}

@test "a subcommand can follow an equals sign that leaves the value empty" {
  _simulate_line "claude --name= mc"
  [[ "${COMPREPLY[*]}" == "mcp" ]]
  _simulate_line "claude --name= mcp add-j"
  [[ "${COMPREPLY[*]}" == "add-json" ]]
  _simulate_line "claude --model= "
  [[ "${COMPREPLY[*]}" == "${_CLAUDE_SUBCOMMANDS[*]}" ]]
}

@test "a subcommand is found past a value that starts or ends with an equals sign or a colon" {
  _simulate_line "claude --name== mc"
  [[ "${COMPREPLY[*]}" == "mcp" ]]
  _simulate_line "claude --name==demo mc"
  [[ "${COMPREPLY[*]}" == "mcp" ]]
  _simulate_line "claude --name=demo== mc"
  [[ "${COMPREPLY[*]}" == "mcp" ]]
  _simulate_line "claude --name=:demo mc"
  [[ "${COMPREPLY[*]}" == "mcp" ]]
  _simulate_line "claude --name=: mcp add-j"
  [[ "${COMPREPLY[*]}" == "add-json" ]]
}

@test "a variadic flag takes one value after an equals sign" {
  _simulate_line "claude --tools=Bash mc"
  [[ "${COMPREPLY[*]}" == "mcp" ]]
  _simulate_line "claude --tools=ToolS"
  [[ "${COMPREPLY[*]}" == "ToolSearch" ]]
}

@test "_CLAUDE_FLAGS array has 85 entries" {
  [[ "${#_CLAUDE_FLAGS[@]}" -eq 85 ]]
}

# --- subcommand completions ---

@test "subcommand completes at position 1" {
  _simulate_completion "claude" "up" -- 1
  [[ "${#COMPREPLY[@]}" -ge 1 ]]
  local joined="${COMPREPLY[*]}"
  [[ "$joined" == *"update"* ]]
  [[ "$joined" == *"upgrade"* ]]
}

@test "subcommand completion includes all subcommands with empty input" {
  _simulate_completion "claude" "" -- 1
  # Should contain subcommands (among possibly other completions)
  local joined="${COMPREPLY[*]}"
  [[ "$joined" == *"doctor"* ]]
  [[ "$joined" == *"mcp"* ]]
  [[ "$joined" == *"auth"* ]]
}

@test "subcommand completion only at position 1" {
  # At position 2, subcommands should not appear
  _simulate_completion "claude" "--model" "doc" -- 2
  local joined="${COMPREPLY[*]}"
  [[ "$joined" != *"doctor"* ]]
}

@test "kill and purge are in subcommands" {
  local joined=" ${_CLAUDE_SUBCOMMANDS[*]} "
  [[ "$joined" == *" kill "* ]]
  [[ "$joined" == *" purge "* ]]
}

@test "claude purge completes with --dry-run" {
  _simulate_completion "claude" "purge" "--d" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--dry-run" ]]
}

@test "claude kill completes with --help" {
  _simulate_completion "claude" "kill" "--h" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--help" ]]
}

@test "claude plugin completes with configure and test" {
  _simulate_completion "claude" "plugin" "" -- 2
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" configure "* ]]
  [[ "$joined" == *" test "* ]]
}

@test "claude plugin completes with restore-set-aside" {
  _simulate_completion "claude" "plugin" "res" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "restore-set-aside" ]]
}

@test "claude plugin restore-set-aside completes with --discard" {
  _simulate_completion "claude" "plugin" "restore-set-aside" "--d" -- 3
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--discard" ]]
}

@test "claude plugin configure completes with --values-stdin" {
  _simulate_completion "claude" "plugin" "configure" "--v" -- 3
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--values-stdin" ]]
}

@test "claude plugin list completes with --data-size" {
  _simulate_completion "claude" "plugin" "list" "--d" -- 3
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--data-size" ]]
}

@test "claude plugin marketplace add completes with --json" {
  _simulate_completion "claude" "plugin" "marketplace" "add" "--j" -- 4
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--json" ]]
}

@test "claude remote-control completes with --debug" {
  _simulate_completion "claude" "remote-control" "--deb" -- 2
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" --debug "* ]]
}

@test "gateway, project, and ultrareview are in subcommands" {
  local joined="${_CLAUDE_SUBCOMMANDS[*]}"
  [[ "$joined" == *"gateway"* ]]
  [[ "$joined" == *"project"* ]]
  [[ "$joined" == *"ultrareview"* ]]
}

@test "background session subcommands are in subcommands" {
  local joined=" ${_CLAUDE_SUBCOMMANDS[*]} "
  [[ "$joined" == *" attach "* ]]
  [[ "$joined" == *" logs "* ]]
  [[ "$joined" == *" respawn "* ]]
  [[ "$joined" == *" rm "* ]]
  [[ "$joined" == *" stop "* ]]
}

@test "daemon and remote control subcommands are in subcommands" {
  local joined=" ${_CLAUDE_SUBCOMMANDS[*]} "
  [[ "$joined" == *" daemon "* ]]
  [[ "$joined" == *" rc "* ]]
  [[ "$joined" == *" remote-control "* ]]
}

@test "import and self-hosted-runner are in subcommands" {
  local joined=" ${_CLAUDE_SUBCOMMANDS[*]} "
  [[ "$joined" == *" import "* ]]
  [[ "$joined" == *" self-hosted-runner "* ]]
}

@test "accept-program and self-hosted-agent-proxy are in subcommands" {
  local joined=" ${_CLAUDE_SUBCOMMANDS[*]} "
  [[ "$joined" == *" accept-program "* ]]
  [[ "$joined" == *" self-hosted-agent-proxy "* ]]
}

@test "claude accept-program completes with its own flags" {
  _simulate_completion "claude" "accept-program" "--" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--help" ]]
}

@test "claude gateway --check completes with check names" {
  _simulate_completion "claude" "gateway" "--ch" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--check" ]]
  _simulate_completion "claude" "gateway" "--check" "" -- 3
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "config" ]]
}

@test "claude mcp add completes with --web" {
  _simulate_completion "claude" "mcp" "add" "--w" -- 3
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--web" ]]
}

@test "claude self-hosted-agent-proxy completes with its sub-subcommands" {
  _simulate_completion "claude" "self-hosted-agent-proxy" "" -- 2
  [[ "${#COMPREPLY[@]}" -eq 4 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" doctor "* ]]
  [[ "$joined" == *" download "* ]]
  [[ "$joined" == *" run "* ]]
  [[ "$joined" == *" status "* ]]
}

@test "claude self-hosted-agent-proxy completes with its own flags" {
  _simulate_completion "claude" "self-hosted-agent-proxy" "run" "--" -- 3
  [[ "${#COMPREPLY[@]}" -eq 3 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" --api-url "* ]]
  [[ "$joined" == *" --key-file "* ]]
  [[ "$joined" == *" --help "* ]]
  _simulate_completion "claude" "self-hosted-agent-proxy" "run" "" -- 3
  [[ "${#COMPREPLY[@]}" -eq 0 ]]
}

@test "claude self-hosted-agent-proxy --key-file completes with paths" {
  touch "$BATS_TEST_TMPDIR/agent-proxy-key"
  _stub_compopt
  _simulate_completion "claude" "self-hosted-agent-proxy" "run" "--key-file" "$BATS_TEST_TMPDIR/agent" -- 4
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "$BATS_TEST_TMPDIR/agent-proxy-key" ]]
}

@test "_CLAUDE_SUBCOMMANDS array has 28 entries" {
  [[ "${#_CLAUDE_SUBCOMMANDS[@]}" -eq 28 ]]
}

@test "slash command completion still works at position 1" {
  _simulate_completion "claude" "/hel" -- 1
  [[ "${#COMPREPLY[@]}" -ge 1 ]]
  local joined="${COMPREPLY[*]}"
  [[ "$joined" == *"/help"* ]]
}

@test "flag completion still works at position 1" {
  _simulate_completion "claude" "--mod" -- 1
  [[ "${#COMPREPLY[@]}" -ge 1 ]]
  local joined="${COMPREPLY[*]}"
  [[ "$joined" == *"--model"* ]]
}

# --- CLI subcommand trees ---

@test "claude mcp completes with its sub-subcommands" {
  _simulate_completion "claude" "mcp" "" -- 2
  [[ "${#COMPREPLY[@]}" -eq 10 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" add "* ]]
  [[ "$joined" == *" add-from-claude-desktop "* ]]
  [[ "$joined" == *" reset-project-choices "* ]]
}

@test "claude mcp add completes with its own flags" {
  _simulate_completion "claude" "mcp" "add" "--tr" -- 3
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--transport" ]]
}

@test "claude mcp add --transport completes with transport values" {
  _simulate_completion "claude" "mcp" "add" "--transport" "" -- 4
  [[ "${#COMPREPLY[@]}" -eq 3 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" stdio "* ]]
  [[ "$joined" == *" sse "* ]]
  [[ "$joined" == *" http "* ]]
}

@test "claude mcp add --scope completes with scope values" {
  _simulate_completion "claude" "mcp" "add" "--scope" "" -- 4
  [[ "${#COMPREPLY[@]}" -eq 3 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" local "* ]]
  [[ "$joined" == *" user "* ]]
  [[ "$joined" == *" project "* ]]
}

@test "claude plugin completes with the CLI sub-subcommands, not the slash ones" {
  _simulate_completion "claude" "plugin" "" -- 2
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" validate "* ]]
  [[ "$joined" == *" tag "* ]]
  [[ "$joined" == *" autoremove "* ]]
}

@test "claude plugin marketplace completes with its sub-subcommands" {
  _simulate_completion "claude" "plugin" "marketplace" "" -- 3
  [[ "${#COMPREPLY[@]}" -eq 5 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" add "* ]]
  [[ "$joined" == *" rm "* ]]
}

@test "claude plugin update completes with its own flags" {
  _simulate_completion "claude" "plugin" "update" "-" -- 3
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" -y "* ]]
  [[ "$joined" == *" --yes "* ]]
}

@test "claude plugin update --scope reaches the managed scope, enable does not" {
  _simulate_completion "claude" "plugin" "update" "--scope" "" -- 4
  [[ "${#COMPREPLY[@]}" -eq 4 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" managed "* ]]
  _simulate_completion "claude" "plugin" "enable" "--scope" "" -- 4
  [[ "${#COMPREPLY[@]}" -eq 3 ]]
  joined=" ${COMPREPLY[*]} "
  [[ "$joined" != *" managed "* ]]
}

@test "claude plugin install completes with its own flags" {
  _simulate_completion "claude" "plugin" "install" "--acc" -- 3
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--accept-command" ]]
  _simulate_completion "claude" "plugin" "install" "--j" -- 3
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--json" ]]
  _simulate_completion "claude" "plugin" "install" "--mar" -- 3
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--marketplace" ]]
  _simulate_completion "claude" "plugin" "install" "--reg" -- 3
  [[ "${#COMPREPLY[@]}" -eq 0 ]]
}

@test "claude plugin validate completes with --json" {
  _simulate_completion "claude" "plugin" "validate" "--j" -- 3
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--json" ]]
}

@test "claude plugin validate completes with --profile" {
  _simulate_completion "claude" "plugin" "validate" "--p" -- 3
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--profile" ]]
}

@test "claude plugin validate --profile completes with the catalog profile" {
  _simulate_completion "claude" "plugin" "validate" "--profile" "" -- 4
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "directory" ]]
}

@test "claude plugin marketplace add completes with --claudeai" {
  _simulate_completion "claude" "plugin" "marketplace" "add" "--cl" -- 4
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--claudeai" ]]
}

@test "claude plugin eval init completes with its own flags" {
  _simulate_completion "claude" "plugin" "eval" "init" "--ba" -- 4
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--bare" ]]
}

@test "claude plugin eval completes with its own flags" {
  _simulate_completion "claude" "plugin" "eval" "--ev" -- 3
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--eval-dir" ]]
  _simulate_completion "claude" "plugin" "eval" "--moc" -- 3
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--mocks" ]]
}

@test "claude plugin eval completes with its reporting and trust flags" {
  _simulate_completion "claude" "plugin" "eval" "--allow-r" -- 3
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--allow-real-servers" ]]
  _simulate_completion "claude" "plugin" "eval" "--conc" -- 3
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--concurrency" ]]
  _simulate_completion "claude" "plugin" "eval" "--trust" -- 3
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--trust-plugin" ]]
}

@test "claude plugin eval completes with --disallow-tools" {
  _simulate_completion "claude" "plugin" "eval" "--dis" -- 3
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--disallow-tools" ]]
}

@test "claude plugin eval --disallow-tools completes with tool names" {
  _simulate_completion "claude" "plugin" "eval" "--disallow-tools" "Agent" "TaskS" -- 5
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "TaskStop" ]]
}

@test "claude plugin eval init is found past a --disallow-tools value" {
  _simulate_completion "claude" "plugin" "eval" "--disallow-tools" "Agent" "--json" "init" "--ba" -- 7
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--bare" ]]
}

@test "claude plugin eval --mocks completes with mock modes" {
  _simulate_completion "claude" "plugin" "eval" "--mocks" "" -- 4
  [[ "${#COMPREPLY[@]}" -eq 2 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" record "* ]]
  [[ "$joined" == *" off "* ]]
}

@test "claude auth completes with its sub-subcommands" {
  _simulate_completion "claude" "auth" "" -- 2
  [[ "${#COMPREPLY[@]}" -eq 3 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" login "* ]]
  [[ "$joined" == *" status "* ]]
}

@test "claude auth login completes with its own flags" {
  _simulate_completion "claude" "auth" "login" "--c" -- 3
  [[ "${#COMPREPLY[@]}" -eq 2 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" --claudeai "* ]]
  [[ "$joined" == *" --console "* ]]
}

@test "claude auto-mode completes with its sub-subcommands" {
  _simulate_completion "claude" "auto-mode" "" -- 2
  [[ "${#COMPREPLY[@]}" -eq 4 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" critique "* ]]
  [[ "$joined" == *" defaults "* ]]
}

@test "claude daemon completes with its sub-subcommands" {
  _simulate_completion "claude" "daemon" "" -- 2
  [[ "${#COMPREPLY[@]}" -eq 5 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" uninstall "* ]]
}

@test "claude project purge completes with its own flags" {
  _simulate_completion "claude" "project" "purge" "--d" -- 3
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--dry-run" ]]
}

@test "claude import completes with agent sources" {
  _simulate_completion "claude" "import" "" -- 2
  [[ "${#COMPREPLY[@]}" -eq 3 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" codex "* ]]
  [[ "$joined" == *" cursor "* ]]
  [[ "$joined" == *" gemini "* ]]
}

@test "claude install completes with version targets" {
  _simulate_completion "claude" "install" "" -- 2
  [[ "${#COMPREPLY[@]}" -eq 2 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" stable "* ]]
  [[ "$joined" == *" latest "* ]]
}

@test "claude remote-control completes with its own flags" {
  _simulate_completion "claude" "remote-control" "--s" -- 2
  [[ "${#COMPREPLY[@]}" -eq 3 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" --session-id "* ]]
  [[ "$joined" == *" --settings "* ]]
  [[ "$joined" == *" --spawn "* ]]
}

@test "claude rc completes with the Chrome toggle flags" {
  _simulate_completion "claude" "rc" "--c" -- 2
  [[ "${#COMPREPLY[@]}" -eq 4 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" --chrome "* ]]
  [[ "$joined" == *" --capacity "* ]]
  [[ "$joined" == *" --continue "* ]]
  [[ "$joined" == *" --create-session-in-dir "* ]]
}

@test "claude rc completes with the negated Chrome flag" {
  _simulate_completion "claude" "rc" "--no-" -- 2
  [[ "${#COMPREPLY[@]}" -eq 2 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" --no-chrome "* ]]
  [[ "$joined" == *" --no-create-session-in-dir "* ]]
}

@test "claude rc --spawn completes with spawn modes" {
  _simulate_completion "claude" "rc" "--spawn" "" -- 3
  [[ "${#COMPREPLY[@]}" -eq 3 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" same-dir "* ]]
  [[ "$joined" == *" worktree "* ]]
  [[ "$joined" == *" session "* ]]
}

@test "claude agents completes with its own flags" {
  _simulate_completion "claude" "agents" "--res" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--restricted" ]]
}

@test "claude self-hosted-runner completes with its own flags" {
  _simulate_completion "claude" "self-hosted-runner" "--proxy-" -- 2
  [[ "${#COMPREPLY[@]}" -eq 2 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" --proxy-authorization-command "* ]]
  [[ "$joined" == *" --proxy-authorization-file "* ]]
  _simulate_completion "claude" "self-hosted-runner" "--defer" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--defer-shutdown-max-min" ]]
  _simulate_completion "claude" "self-hosted-runner" "--cl" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--client-label" ]]
}

@test "claude self-hosted-runner completes with its hold, proxy, and checkout flags" {
  _simulate_completion "claude" "self-hosted-runner" "--hold" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--hold-idle-file" ]]
  _simulate_completion "claude" "self-hosted-runner" "--max-h" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--max-hold-min" ]]
  _simulate_completion "claude" "self-hosted-runner" "--agent" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--agent-proxy-url" ]]
  _simulate_completion "claude" "self-hosted-runner" "--check" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--checkout-hook-timeout-min" ]]
  _simulate_completion "claude" "self-hosted-runner" "--diff" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--diff-finds-nested-repository" ]]
  _simulate_completion "claude" "self-hosted-runner" "--serv" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--server-auto-mode-lists" ]]
}

@test "claude self-hosted-runner completes with its nested-model and gh flags" {
  _simulate_completion "claude" "self-hosted-runner" "--nested" -- 2
  [[ "${#COMPREPLY[@]}" -eq 3 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" --nested-model-access "* ]]
  [[ "$joined" == *" --nested-model-allow "* ]]
  [[ "$joined" == *" --nested-model-call-budget "* ]]
  _simulate_completion "claude" "self-hosted-runner" "--use-anthropic-gh" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--use-anthropic-gh" ]]
}

@test "claude self-hosted-runner --server-auto-mode-lists completes with list modes" {
  _simulate_completion "claude" "self-hosted-runner" "--server-auto-mode-lists" "" -- 3
  [[ "${#COMPREPLY[@]}" -eq 3 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" all "* ]]
  [[ "$joined" == *" no-allow "* ]]
  [[ "$joined" == *" none "* ]]
}

@test "claude self-hosted-runner --confine-repo-settings completes with guard modes" {
  _simulate_completion "claude" "self-hosted-runner" "--confine-repo-settings" "" -- 3
  [[ "${#COMPREPLY[@]}" -eq 3 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" warn "* ]]
  [[ "$joined" == *" enforce "* ]]
  [[ "$joined" == *" off "* ]]
}

@test "claude self-hosted-runner --hold-idle-file completes with paths" {
  touch "$BATS_TEST_TMPDIR/hold-marker"
  _stub_compopt
  _simulate_completion "claude" "self-hosted-runner" "--hold-idle-file" "$BATS_TEST_TMPDIR/hold-m" -- 3
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "$BATS_TEST_TMPDIR/hold-marker" ]]
}

@test "claude self-hosted-runner completes with its sub-subcommands" {
  _simulate_completion "claude" "self-hosted-runner" "" -- 2
  [[ "${#COMPREPLY[@]}" -eq 4 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" decode-token "* ]]
  [[ "$joined" == *" doctor "* ]]
  [[ "$joined" == *" orchestrator "* ]]
  [[ "$joined" == *" setup "* ]]
}

@test "claude self-hosted-runner orchestrator completes with its own flags" {
  _simulate_completion "claude" "self-hosted-runner" "orchestrator" "--hook-" -- 3
  [[ "${#COMPREPLY[@]}" -eq 3 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" --hook-concurrency "* ]]
  [[ "$joined" == *" --hook-label "* ]]
  [[ "$joined" == *" --hook-timeout "* ]]
  _simulate_completion "claude" "self-hosted-runner" "orchestrator" "--shut" -- 3
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--shutdown-drain-sec" ]]
  _simulate_completion "claude" "self-hosted-runner" "orchestrator" "--agent" -- 3
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--agent-proxy-url" ]]
}

@test "claude self-hosted-runner --host-config-snapshot completes with snapshot modes" {
  _simulate_completion "claude" "self-hosted-runner" "--host-config-snapshot" "" -- 3
  [[ "${#COMPREPLY[@]}" -eq 2 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" disk "* ]]
  [[ "$joined" == *" memory "* ]]
}

@test "claude self-hosted-runner completes with its folder, token, and log flags" {
  _simulate_completion "claude" "self-hosted-runner" "--" -- 2
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" --hide-token-from-sandbox "* ]]
  [[ "$joined" == *" --log-file-no-follow "* ]]
  [[ "$joined" == *" --no-agent-proxy-session-tokens "* ]]
  [[ "$joined" == *" --repository-folder "* ]]
  [[ "$joined" == *" --start-dir "* ]]
}

@test "--health-host completes with its one accepted address" {
  _simulate_completion "claude" "self-hosted-runner" "--health-host" "" -- 3
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "127.0.0.1" ]]
}

@test "claude self-hosted-runner and its orchestrator offer --health-host" {
  _simulate_completion "claude" "self-hosted-runner" "--health-h" -- 2
  [[ "${COMPREPLY[*]}" == "--health-host" ]]
  _simulate_completion "claude" "self-hosted-runner" "orchestrator" "--health-h" -- 3
  [[ "${COMPREPLY[*]}" == "--health-host" ]]
}

@test "claude self-hosted-runner orchestrator completes with --no-agent-proxy-session-tokens" {
  _simulate_completion "claude" "self-hosted-runner" "orchestrator" "--no-" -- 3
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--no-agent-proxy-session-tokens" ]]
}

@test "claude self-hosted-runner decode-token completes with its own flags" {
  _simulate_completion "claude" "self-hosted-runner" "decode-token" "--" -- 3
  [[ "${#COMPREPLY[@]}" -eq 5 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" --api-url "* ]]
  [[ "$joined" == *" --header "* ]]
  [[ "$joined" == *" --no-check-expiry "* ]]
  [[ "$joined" == *" --no-verify "* ]]
}

@test "deprecated self-hosted-runner flag aliases are left out" {
  _simulate_completion "claude" "self-hosted-runner" "--pool-" -- 2
  [[ "${#COMPREPLY[@]}" -eq 0 ]]
  _simulate_completion "claude" "self-hosted-runner" "--drain-wait-bg" -- 2
  [[ "${#COMPREPLY[@]}" -eq 0 ]]
}

@test "claude ultrareview completes with --trust-workspace" {
  _simulate_completion "claude" "ultrareview" "--tr" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--trust-workspace" ]]
}

@test "subcommand flags replace the global flag list" {
  _simulate_completion "claude" "ultrareview" "--ti" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--timeout" ]]
}

@test "claude rm completes with its own flags" {
  _simulate_completion "claude" "rm" "--" -- 2
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" --discard-unpushed "* ]]
  [[ "$joined" == *" --force-remove-worktree "* ]]
  _simulate_completion "claude" "stop" "--d" -- 2
  [[ "${#COMPREPLY[@]}" -eq 0 ]]
}

@test "subcommands still complete after a global flag and its value" {
  _simulate_completion "claude" "--model" "opus" "mc" -- 3
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "mcp" ]]
}

@test "subcommands still complete after a valueless global flag" {
  _simulate_completion "claude" "--verbose" "doc" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "doctor" ]]
}

@test "a slash command suppresses subcommand completion" {
  _simulate_completion "claude" "/help" "" -- 2
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" != *" doctor "* ]]
  [[ "$joined" != *" mcp "* ]]
}

# --- tool name values ---

@test "--tools completes with built-in tool names" {
  _simulate_completion "claude" "--tools" "" -- 2
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" Bash "* ]]
  [[ "$joined" == *" Read "* ]]
  [[ "$joined" == *" Skill "* ]]
  [[ "$joined" == *" default "* ]]
}

@test "ToolSearch and the Artifact tools complete with --tools" {
  _simulate_completion "claude" "--tools" "ToolS" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "ToolSearch" ]]
  _simulate_completion "claude" "--tools" "Artifact" -- 2
  [[ "${#COMPREPLY[@]}" -eq 4 ]]
}

@test "OfferChromeSetup completes with --tools" {
  _simulate_completion "claude" "--tools" "Off" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "OfferChromeSetup" ]]
}

@test "PublishPlugin completes with --tools" {
  _simulate_completion "claude" "--tools" "Pub" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "PublishPlugin" ]]
}

@test "SendToProject, ReadWidgetContext, and WrapUp complete with --tools" {
  _simulate_completion "claude" "--tools" "SendToP" -- 2
  [[ "${#COMPREPLY[@]}" -eq 2 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" SendToProject "* ]]
  [[ "$joined" == *" SendToProjectContext "* ]]
  _simulate_completion "claude" "--tools" "ReadW" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "ReadWidgetContext" ]]
  _simulate_completion "claude" "--tools" "Wra" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "WrapUp" ]]
}

@test "GetGoal, PauseGoal, and SetGoal complete with --tools" {
  _simulate_completion "claude" "--tools" "GetG" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "GetGoal" ]]
  _simulate_completion "claude" "--tools" "PauseG" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "PauseGoal" ]]
  _simulate_completion "claude" "--tools" "SetG" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "SetGoal" ]]
}

@test "MCP, cloud session, and sharing tools are in tool names" {
  local joined=" ${_CLAUDE_TOOL_NAMES[*]} "
  [[ "$joined" == *" CodeHost "* ]]
  [[ "$joined" == *" McpEvents "* ]]
  [[ "$joined" == *" McpTaskCheck "* ]]
  [[ "$joined" == *" ReadCloudSession "* ]]
  [[ "$joined" == *" SavePlugin "* ]]
  [[ "$joined" == *" ShareOnboardingGuide "* ]]
}

@test "tools the build no longer defines are not in tool names" {
  local joined=" ${_CLAUDE_TOOL_NAMES[*]} "
  [[ "$joined" != *" ConnectGitHub "* ]]
  [[ "$joined" != *" DesignSync "* ]]
  [[ "$joined" != *" Snip "* ]]
  [[ "$joined" != *" SubscribePR "* ]]
  [[ "$joined" != *" Tmux "* ]]
  [[ "$joined" != *" TaskOutput "* ]]
  [[ "$joined" != *" BashOutput "* ]]
}

@test "--allowedTools and --disallowed-tools complete with tool names" {
  _simulate_completion "claude" "--allowedTools" "Web" -- 2
  [[ "${#COMPREPLY[@]}" -eq 3 ]]
  _simulate_completion "claude" "--disallowed-tools" "Web" -- 2
  [[ "${#COMPREPLY[@]}" -eq 3 ]]
}

@test "variadic flags keep completing past their first value" {
  _simulate_completion "claude" "--tools" "Bash" "Rea" -- 3
  [[ "${#COMPREPLY[@]}" -eq 6 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" Read "* ]]
  [[ "$joined" == *" ReadMcpResourceTool "* ]]
}

@test "an optional-value flag followed by a dash completes flags" {
  _simulate_completion "claude" "--resume" "--mod" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "--model" ]]
}

# --- session ID values ---

# Build a fake ~/.claude/projects tree: two project directories, one session
# each, plus a non-transcript file that must not be offered.
_make_sessions() {
  HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME/.claude/projects/-home-user-alpha" \
    "$HOME/.claude/projects/-home-user-beta"
  touch -t 202601010000 "$HOME/.claude/projects/-home-user-alpha/aaaa1111-old.jsonl"
  touch -t 202602010000 "$HOME/.claude/projects/-home-user-beta/aaaa2222-new.jsonl"
  touch "$HOME/.claude/projects/-home-user-beta/notes.txt"
}

@test "--resume completes with session ids from every project directory" {
  _make_sessions
  _simulate_completion "claude" "--resume" "" -- 2
  [[ "${#COMPREPLY[@]}" -eq 2 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" aaaa1111-old "* ]]
  [[ "$joined" == *" aaaa2222-new "* ]]
  [[ "$joined" != *" notes "* ]]
}

@test "-r completes session ids newest first" {
  _make_sessions
  _simulate_completion "claude" "-r" "aaaa" -- 2
  [[ "${#COMPREPLY[@]}" -eq 2 ]]
  [[ "${COMPREPLY[0]}" == "aaaa2222-new" ]]
  [[ "${COMPREPLY[1]}" == "aaaa1111-old" ]]
}

@test "--resume completes nothing when no session has been recorded" {
  HOME="$BATS_TEST_TMPDIR/empty-home"
  mkdir -p "$HOME"
  _simulate_completion "claude" "--resume" "" -- 2
  [[ "${#COMPREPLY[@]}" -eq 0 ]]
}

# --- background sessions ---

# Write one job under the fake ~/.claude/jobs, pretty-printed as Claude Code
# does, with a nested object that carries a name of its own.
# Args: id, mtime for touch -t, name (empty for none).
_write_job() {
  local mtime="$2" name="$3" dir="$HOME/.claude/jobs/$1"
  mkdir -p "$dir"
  {
    printf '{\n  "state": "working",\n  "intent": "x",\n'
    [[ -z "$name" ]] || printf '  "name": "%s",\n  "nameSource": "user",\n' "$name"
    printf '  "nested": {\n    "name": "nested-name"\n  },\n  "daemonShort": "d650b624"\n}\n'
  } > "$dir/state.json"
  touch -t "$mtime" "$dir/state.json"
}

# Write the fake daemon roster, pretty-printed, with the given ids as workers.
_write_roster() {
  local id sep=""
  {
    printf '{\n  "proto": 1,\n  "workers": {\n'
    for id in "$@"; do
      printf '%s    "%s": {\n      "pid": 1\n    }' "$sep" "$id"
      sep=$',\n'
    done
    printf '\n  }\n}\n'
  } > "$HOME/.claude/daemon/roster.json"
}

_running_ids="c9d0e1f2 a7b8c9d0 0a1b2c3d f6a7b8c9 e5f6a7b8 d4e5f6a7 b2c3d4e5 a1b2c3d4"
_all_ids="c9d0e1f2 b8c9d0e1 a7b8c9d0 0a1b2c3d f6a7b8c9 e5f6a7b8 d4e5f6a7 c3d4e5f6 b2c3d4e5 a1b2c3d4"

# Jobs, oldest first: names that survive the filters (a1b2c3d4, b2c3d4e5),
# a stopped job (c3d4e5f6), a hex-like name (d4e5f6a7), names contained in
# another job's name, one of them in a stopped job's (e5f6a7b8, f6a7b8c9,
# 0a1b2c3d), identical names across a running and a stopped job (a7b8c9d0,
# b8c9d0e1), and a job without a name (c9d0e1f2).
_make_jobs() {
  HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME/.claude/jobs" "$HOME/.claude/daemon"
  _write_job a1b2c3d4 202601010000 "deploy-web"
  _write_job b2c3d4e5 202602010000 "dev:demo fix"
  _write_job c3d4e5f6 202603010000 "Stopped Job"
  _write_job d4e5f6a7 202604010000 "DeadBeef"
  _write_job e5f6a7b8 202605010000 "web"
  _write_job f6a7b8c9 202606010000 "DEPLOY"
  _write_job 0a1b2c3d 202607010000 "stopped"
  _write_job a7b8c9d0 202608010000 "twin"
  _write_job b8c9d0e1 202609010000 "TWIN"
  _write_job c9d0e1f2 202610010000 ""
  # shellcheck disable=SC2086
  _write_roster $_running_ids
  echo '{}' > "$HOME/.claude/jobs/pins.json"
  mkdir -p "$HOME/.claude/jobs/not-a-job"
  cp "$HOME/.claude/jobs/a1b2c3d4/state.json" "$HOME/.claude/jobs/not-a-job/state.json"
}

@test "attach offers running names, then every job id newest first" {
  _make_jobs
  _simulate_completion "claude" "attach" "" -- 2
  [[ "${COMPREPLY[*]}" == "dev:demo\\ fix deploy-web $_all_ids" ]]
}

@test "logs offers running names and running ids only" {
  _make_jobs
  _simulate_completion "claude" "logs" "" -- 2
  [[ "${COMPREPLY[*]}" == "dev:demo\\ fix deploy-web $_running_ids" ]]
}

@test "stop and kill offer running ids only" {
  _make_jobs
  local sub
  for sub in stop kill; do
    _simulate_completion "claude" "$sub" "" -- 2
    [[ "${COMPREPLY[*]}" == "$_running_ids" ]]
  done
}

@test "rm offers every job id and no names" {
  _make_jobs
  _simulate_completion "claude" "rm" "" -- 2
  [[ "${COMPREPLY[*]}" == "$_all_ids" ]]
}

@test "respawn offers running ids only" {
  _make_jobs
  _simulate_completion "claude" "respawn" "" -- 2
  [[ "${COMPREPLY[*]}" == "$_running_ids" ]]
}

@test "a name that reads as an id, or sits inside another name, is not offered" {
  _make_jobs
  _simulate_completion "claude" "attach" "" -- 2
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" != *" DeadBeef "* ]]
  [[ "$joined" != *" web "* ]]
  [[ "$joined" != *" DEPLOY "* ]]
  [[ "$joined" != *" stopped "* ]]
  [[ "$joined" != *" twin "* && "$joined" != *" TWIN "* ]]
  [[ "$joined" != *"nested-name"* ]]
  [[ "$joined" != *"Stopped"* ]]
}

@test "a name with a backslash is not offered" {
  _make_jobs
  _write_job 1a2b3c4d 202611010000 'say \"hi\"'
  # shellcheck disable=SC2086
  _write_roster $_running_ids 1a2b3c4d
  _simulate_completion "claude" "logs" "" -- 2
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" 1a2b3c4d "* ]]
  [[ "$joined" != *"say"* ]]
}

@test "a job name carrying a space and colons completes escaped and trimmed" {
  _make_jobs
  _simulate_line "claude attach dev:demo"
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "demo\\ fix" ]]
  _simulate_line "claude attach dev:"
  [[ "${COMPREPLY[0]}" == "demo\\ fix" ]]
}

@test "job completion narrows on the typed prefix" {
  _make_jobs
  _simulate_completion "claude" "stop" "a" -- 2
  [[ "${COMPREPLY[*]}" == "a7b8c9d0 a1b2c3d4" ]]
}

@test "job completion yields nothing and no error without a jobs directory" {
  HOME="$BATS_TEST_TMPDIR/empty-home"
  mkdir -p "$HOME"
  local sub
  for sub in attach logs stop kill rm respawn; do
    run _simulate_completion "claude" "$sub" "" -- 2
    [[ "$status" -eq 0 && -z "$output" ]]
    _simulate_completion "claude" "$sub" "" -- 2
    [[ "${#COMPREPLY[@]}" -eq 0 ]]
  done
}

@test "job ids are offered when the roster is missing, with nothing running" {
  _make_jobs
  rm "$HOME/.claude/daemon/roster.json"
  _simulate_completion "claude" "attach" "" -- 2
  [[ "${COMPREPLY[*]}" == "$_all_ids" ]]
  _simulate_completion "claude" "stop" "" -- 2
  [[ "${#COMPREPLY[@]}" -eq 0 ]]
}

@test "a job without a state file is skipped without error" {
  _make_jobs
  mkdir "$HOME/.claude/jobs/12345678"
  run _simulate_completion "claude" "rm" "" -- 2
  [[ "$status" -eq 0 && -z "$output" ]]
  _simulate_completion "claude" "rm" "" -- 2
  [[ "${COMPREPLY[*]}" == "$_all_ids" ]]
}

@test "job subcommands still complete their flags on a dash" {
  _make_jobs
  _simulate_completion "claude" "attach" "-" -- 2
  [[ "${COMPREPLY[*]}" == "-h --help" ]]
  _simulate_completion "claude" "rm" "--" -- 2
  [[ "${COMPREPLY[*]}" == "--discard-unpushed --force-remove-worktree --help" ]]
  _simulate_completion "claude" "respawn" "--a" -- 2
  [[ "${COMPREPLY[*]}" == "--all" ]]
}

@test "job subcommands offer nothing after the first positional" {
  _make_jobs
  local sub
  for sub in attach logs stop kill rm respawn; do
    _simulate_completion "claude" "$sub" "a1b2c3d4" "" -- 3
    [[ "${#COMPREPLY[@]}" -eq 0 ]]
  done
}

@test "rm offers nothing after a flag that takes a value" {
  _make_jobs
  _simulate_completion "claude" "rm" "--discard-unpushed" "" -- 3
  [[ "${#COMPREPLY[@]}" -eq 0 ]]
  _simulate_completion "claude" "rm" "--force-remove-worktree" "" -- 3
  [[ "${#COMPREPLY[@]}" -eq 0 ]]
}

# --- session titles ---

# Build a project directory for the working directory, with one titled session
# per case: a plain title, one carrying colons, one carrying a space, one that
# would run a command if it were ever expanded, and one renamed mid-session.
# A second project directory holds a title that belongs to another directory.
_make_titles() {
  local dir
  _project_dir "$BATS_TEST_TMPDIR" || return 1
  dir="$REPLY"
  mkdir -p "$dir" "$HOME/.claude/projects/-home-user-elsewhere"
  _write_title "$dir/aaaa1111-plain.jsonl" 202601010000 "planned-work"
  _write_title "$dir/aaaa2222-colons.jsonl" 202602010000 "dev:demo:#7788"
  _write_title "$dir/aaaa3333-space.jsonl" 202603010000 "fix login bug"
  _write_title "$dir/aaaa4444-expand.jsonl" 202604010000 "\$(touch $BATS_TEST_TMPDIR/pwned)"
  _write_title "$dir/aaaa5555-renamed.jsonl" 202605010000 "old-name" "renamed-later"
  _write_title "$HOME/.claude/projects/-home-user-elsewhere/aaaa6666-other.jsonl" \
    202606010000 "other-project"
}

# Point HOME at the test tree, move to a directory, and report in REPLY the
# project directory Claude Code would record it under. Claude Code asks the
# kernel for the working directory, so the name follows the physical path that
# cd -P resolves to; where the temporary directory sits behind a symlink, as it
# does on macOS, the logical path names another directory entirely.
# Args: directory to work from.
_project_dir() {
  HOME="$BATS_TEST_TMPDIR/home"
  cd -P "$1" || return 1
  REPLY="$HOME/.claude/projects/${PWD//[^a-zA-Z0-9]/-}"
}

# Write a transcript carrying one custom-title record per title given, so that
# more than one stands for a session renamed while it ran.
# Args: path, timestamp, then every title.
_write_title() {
  local path="$1" stamp="$2" title
  shift 2
  : > "$path"
  for title in "$@"; do
    printf '{"type":"custom-title","customTitle":"%s","sessionId":"x"}\n' "$title" >> "$path"
  done
  touch -t "$stamp" "$path"
}

@test "--resume completes with session titles ahead of session ids" {
  _make_titles
  _simulate_completion "claude" "--resume" "" -- 2
  [[ "${COMPREPLY[0]}" == "renamed-later" ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" planned-work "* ]]
  [[ "$joined" == *" aaaa1111-plain "* ]]
}

@test "--resume offers the live title of a renamed session" {
  _make_titles
  _simulate_completion "claude" "--resume" "" -- 2
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" renamed-later "* ]]
  [[ "$joined" != *" old-name "* ]]
}

@test "--resume leaves out titles from another project directory" {
  _make_titles
  _simulate_completion "claude" "--resume" "other" -- 2
  [[ "${#COMPREPLY[@]}" -eq 0 ]]
}

@test "--resume keeps offering ids from another project directory" {
  _make_titles
  _simulate_completion "claude" "--resume" "aaaa6666" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "aaaa6666-other" ]]
}

@test "--resume escapes a title the shell would otherwise split" {
  _make_titles
  _simulate_completion "claude" "--resume" "fix" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == 'fix\ login\ bug' ]]
}

@test "--resume does not expand a title on the way to the reply" {
  _make_titles
  _simulate_completion "claude" "--resume" "" -- 2
  [[ ! -e "$BATS_TEST_TMPDIR/pwned" ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *'touch'* ]]
}

@test "-r completes a title past the colons bash splits it at" {
  _make_titles
  _simulate_line "claude -r dev:demo:"
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "#7788" ]]
}

@test "-r completes a title from the fragment after the first colon" {
  _make_titles
  _simulate_line "claude -r dev:"
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "demo:#7788" ]]
}

@test "--resume finds titles from a directory reached through a symlink" {
  _make_titles
  ln -s "$BATS_TEST_TMPDIR" "$BATS_TEST_TMPDIR/../link-to-tmpdir"
  cd "$BATS_TEST_TMPDIR/../link-to-tmpdir" || return 1
  _simulate_completion "claude" "--resume" "planned" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "planned-work" ]]
}

@test "--resume finds titles for a path too long to name a directory after" {
  local deep="$BATS_TEST_TMPDIR" encoded dir
  while [[ "${#deep}" -le 200 ]]; do
    deep="$deep/aaaaaaaaaaaaaaaaaaaa"
  done
  mkdir -p "$deep"
  _project_dir "$deep" || return 1
  encoded="${REPLY##*/}"
  dir="$HOME/.claude/projects/${encoded:0:200}-1a2b3c"
  mkdir -p "$dir"
  _write_title "$dir/aaaa7777-deep.jsonl" 202601010000 "deep-path-title"
  _simulate_completion "claude" "--resume" "deep" -- 2
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "deep-path-title" ]]
}

@test "--resume completes ids where the working directory has no sessions" {
  _make_sessions
  cd "$BATS_TEST_TMPDIR" || return 1
  _simulate_completion "claude" "--resume" "" -- 2
  [[ "${#COMPREPLY[@]}" -eq 2 ]]
  local joined=" ${COMPREPLY[*]} "
  [[ "$joined" == *" aaaa2222-new "* ]]
}

# --- complete registration ---

@test "complete registration includes -o default" {
  local reg
  reg=$(complete -p claude 2>/dev/null)
  [[ "$reg" == *"-o default"* ]]
}

# --- opening quotes ---

@test "slash commands complete inside an opening single quote" {
  _simulate_completion "claude" "'/hel" -- 1
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "/help" ]]
}

@test "slash commands complete inside an opening double quote" {
  _simulate_completion "claude" '"/hel' -- 1
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "/help" ]]
}

@test "an opening quote is dropped only ahead of a slash command" {
  _simulate_completion "claude" "'--mod" -- 1
  [[ "${#COMPREPLY[@]}" -eq 0 ]]
}

# --- surrounding tools ---

@test "slash command completion survives git failing" {
  local stub="$BATS_TEST_TMPDIR/stub"
  mkdir -p "$stub"
  printf '#!/bin/sh\nexit 128\n' > "$stub/git"
  chmod +x "$stub/git"
  PATH="$stub:$PATH" _simulate_completion "claude" "/hel" -- 1
  [[ "${#COMPREPLY[@]}" -eq 1 ]]
  [[ "${COMPREPLY[0]}" == "/help" ]]
}

# --- sourcing ---

@test "sourcing the script defines no claude function" {
  run bash -c 'source claude-completion.bash; type -t claude'
  [[ "$output" != "function" ]]
}

@test "sourcing the script twice is silent" {
  run bash -c 'source claude-completion.bash; source claude-completion.bash'
  [[ "$status" -eq 0 ]]
  [[ -z "$output" ]]
}
