#!/usr/bin/env zsh
# plz — natural language → zsh commands, powered by Claude.
# The generated command lands in your prompt buffer (via `print -z`):
# review it, edit it, hit Enter to run. Nothing executes automatically.

# ---------------------------------------------------------------------------
# Config — override any of these in .zshrc *before* sourcing this file
# ---------------------------------------------------------------------------
: ${PLZ_MODEL:=claude-sonnet-5-5}                # fast default model
: ${PLZ_MODEL_SMART:=claude-opus-5-5}            # escalation model (-s flag)
: ${PLZ_MODEL_THINKING=between_tools}            # thinking.type for PLZ_MODEL; empty = API default
: ${PLZ_MAX_TOKENS:=1024}
: ${PLZ_MAX_TOKENS_ANSWER:=4096}                 # answer mode: summaries/conversions run longer
: ${PLZ_TIMEOUT:=30}                             # curl timeout, seconds
: ${PLZ_HISTORY_FILE:=${XDG_DATA_HOME:-$HOME/.local/share}/plz/history.tsv}
: ${PLZ_KEYBIND:=^Xp}                            # ZLE widget hotkey; empty to disable
: ${PLZ_API_KEY:=${CLAUDE_API_KEY:-$ANTHROPIC_API_KEY}}

# ---------------------------------------------------------------------------
# System prompts
# ---------------------------------------------------------------------------
typeset -g _PLZ_SYS_CMD='You are a zsh command generator: convert the user'\''s natural language request into a single valid zsh command for macOS. Output only the raw command — no explanation, no markdown, no backticks.'
typeset -g _PLZ_SYS_JSON='You are a zsh command generator for macOS. Respond with strict JSON only, no markdown fences: {"cmd": "<single valid zsh command>", "why": "<one short sentence: what it does and any non-obvious flag>"}'
typeset -g _PLZ_SYS_EXPLAIN='You are a terse terminal assistant. Explain the provided input (error message, log, command output) concisely in a few short sentences. Plain text only, no markdown.'
typeset -g _PLZ_SYS_ANSWER='You are a terminal assistant. Carry out the user'\''s instruction on the provided input (command output, log, man page, file contents). Output only the result, at whatever length the instruction needs, with no preamble. Plain text only, no markdown: the output may be read in a terminal or redirected to a file.'

# ---------------------------------------------------------------------------
# Internals
# ---------------------------------------------------------------------------

# _plz_request <system_prompt> <user_message> <model> [thinking_type] [max_tokens]
# Prints the model's text response to stdout. Returns 1 on any failure.
_plz_request() {
    emulate -L zsh
    local sys="$1" msg="$2" model="$3" thinking="$4" max="${5:-$PLZ_MAX_TOKENS}"
    local payload response

    payload=$(jq -n \
        --arg sys "$sys" --arg msg "$msg" --arg model "$model" \
        --arg thinking "$thinking" --argjson max "$max" \
        '{model: $model, max_tokens: $max, system: $sys,
          messages: [{role: "user", content: $msg}]}
         + (if $thinking != "" then {thinking: {type: $thinking}} else {} end)') || return 1

    response=$(curl -s --fail-with-body --max-time "$PLZ_TIMEOUT" \
        https://api.anthropic.com/v1/messages \
        -H "x-api-key: $PLZ_API_KEY" \
        -H "anthropic-version: 2023-06-01" \
        -H "content-type: application/json" \
        --data "$payload") || {
        print -u2 "plz: API error: $(jq -r '.error.message // "unknown"' <<< "$response" 2>/dev/null)"
        return 1
    }

    # Extract text blocks (newer models may emit a thinking block first);
    # defensively strip markdown fences if the model ignores the prompt
    jq -r '[.content[]? | select(.type == "text") | .text] | join("")' <<< "$response" \
        | sed -e 's/^```[a-z]*$//' -e 's/^```$//' \
        | sed -e '/./,$!d'   # drop leading blank lines
}

# _plz_danger <command> — red warning if the command looks destructive
_plz_danger() {
    local c="$1"
    if [[ "$c" =~ '(^|[;&| ])rm [^|;&]*-[a-zA-Z]*[rf]|(^|[;&| ])sudo rm |(^|[;&| ])dd |mkfs|shred |> ?/dev/(r?disk|sd)|chmod (-R )?777|:\(\)[ ]*\{' ]]; then
        print -P "%F{red}%B⚠ plz: potentially destructive — review carefully%b%f" >&2
    fi
}

# _plz_log <prompt> <command> — append to TSV usage log
_plz_log() {
    local dir=${PLZ_HISTORY_FILE:h}
    [[ -d "$dir" ]] || mkdir -p "$dir"
    print -r -- "$(date +%Y-%m-%dT%H:%M:%S)"$'\t'"${1//$'\t'/ }"$'\t'"${2//$'\t'/ }" >> "$PLZ_HISTORY_FILE"
}

# _plz_context — cheap, high-value context about where you are
_plz_context() {
    local ctx="Context: cwd=$PWD"
    ctx+="; files: $(command ls -1 2>/dev/null | head -20 | tr '\n' ' ')"
    if command git rev-parse --is-inside-work-tree &>/dev/null; then
        ctx+="; git branch=$(command git branch --show-current 2>/dev/null)"
        ctx+="; git status: $(command git status --porcelain 2>/dev/null | head -10 | tr '\n' ' ')"
    fi
    print -r -- "$ctx"
}

_plz_usage() {
    cat <<'EOF'
plz — natural language → zsh commands (Claude-powered)

Usage:
  plz [flags] <request>      generate a command → lands in your prompt buffer
  plz [flags] fix            fix the last failed command (uses its exit code)
  <cmd> | plz                explain mode: short explanation of piped input
  <cmd> | plz -e [question]  explain mode, optionally focused on a question
  <cmd> | plz <instruction>  answer mode: carry out the instruction on piped input
  Ctrl-X p                   ZLE widget: convert the current line in-place

Flags:
  -e    show a one-line explanation before inserting the command
        (with piped input: force explain mode)
  -c    include context (cwd, files, git state) in the request
  -s    use the smart model (Opus) for complex requests
  -h    show this help

Config (env vars, set before sourcing): PLZ_MODEL, PLZ_MODEL_SMART,
  PLZ_MODEL_THINKING, PLZ_MAX_TOKENS, PLZ_MAX_TOKENS_ANSWER, PLZ_TIMEOUT, PLZ_HISTORY_FILE, PLZ_KEYBIND, PLZ_API_KEY
History log: $PLZ_HISTORY_FILE (timestamp<TAB>prompt<TAB>command)
EOF
}

# ---------------------------------------------------------------------------
# Main entry point
# ---------------------------------------------------------------------------
plz() {
    local __plz_last_status=$?    # MUST be first line: exit code of the previous command
    emulate -L zsh
    setopt local_options pipe_fail

    local -a o_explain o_context o_smart o_help
    zparseopts -D -E e=o_explain c=o_context s=o_smart h=o_help 2>/dev/null

    (( $#o_help )) && { _plz_usage; return 0 }

    if [[ -z "$PLZ_API_KEY" ]]; then
        print -u2 "plz: no API key — set CLAUDE_API_KEY or ANTHROPIC_API_KEY"
        return 1
    fi
    if ! command -v jq &>/dev/null; then
        print -u2 "plz: jq is required (brew install jq)"
        return 1
    fi

    local model=$PLZ_MODEL thinking=$PLZ_MODEL_THINKING
    (( $#o_smart )) && { model=$PLZ_MODEL_SMART; thinking= }

    # ---- pipe modes: stdin is a pipe, not a terminal ----------------------
    # Explain mode: no text, or -e. Answer mode: text without -e.
    if [[ ! -t 0 ]]; then
        local input ctx=""
        input=$(cat)
        (( $#o_context )) && ctx=$'\n\n'"$(_plz_context)"
        if (( $#o_explain )) || [[ -z "$*" ]]; then
            local focus="Explain this."
            [[ -n "$*" ]] && focus="Explain this, focusing on: $*"
            _plz_request "$_PLZ_SYS_EXPLAIN" "$focus$ctx"$'\n\n'"$input" "$model" "$thinking"
        else
            _plz_request "$_PLZ_SYS_ANSWER" "$*$ctx"$'\n\n'"$input" "$model" "$thinking" "$PLZ_MAX_TOKENS_ANSWER"
        fi
        return $?
    fi

    # ---- build the prompt -------------------------------------------------
    local prompt
    if [[ "$1" == "fix" ]]; then
        # Whether the current `plz fix` line is already in history depends on
        # history options (share_history etc.) — so instead of a fixed offset,
        # take the last few entries and pick the newest one that isn't plz itself
        local last_cmd
        last_cmd=$(fc -ln -3 2>/dev/null | grep -v '^[[:space:]]*plz\b' | tail -1 | sed 's/^[[:space:]]*//')
        if [[ -z "$last_cmd" ]]; then
            print -u2 "plz: no previous command found in history"
            return 1
        fi
        prompt="This zsh command failed with exit code ${__plz_last_status}: ${last_cmd}"$'\n'"Output the corrected command."
    else
        if [[ -z "$1" ]]; then
            _plz_usage
            return 1
        fi
        prompt="$*"
    fi

    (( $#o_context )) && prompt+=$'\n\n'"$(_plz_context)"

    # ---- request -----------------------------------------------------------
    local cmd why raw
    if (( $#o_explain )); then
        raw=$(_plz_request "$_PLZ_SYS_JSON" "$prompt" "$model" "$thinking") || return 1
        cmd=$(jq -r '.cmd // empty' <<< "$raw" 2>/dev/null)
        why=$(jq -r '.why // empty' <<< "$raw" 2>/dev/null)
        [[ -z "$cmd" ]] && cmd="$raw"    # fallback: model returned plain text
        [[ -n "$why" ]] && print -P "%F{cyan}${why}%f" >&2
    else
        cmd=$(_plz_request "$_PLZ_SYS_CMD" "$prompt" "$model" "$thinking") || return 1
    fi

    if [[ -z "$cmd" ]]; then
        print -u2 "plz: empty response from model"
        return 1
    fi

    _plz_danger "$cmd"
    _plz_log "$prompt" "$cmd"
    print -z -- "$cmd"    # → prompt buffer: review, edit, Enter to run
}

# ---------------------------------------------------------------------------
# ZLE widget: type a question at the prompt, hit Ctrl-X p, question is
# replaced in-place by the generated command
# ---------------------------------------------------------------------------
plz-widget() {
    emulate -L zsh
    local q="$BUFFER" cmd
    [[ -z "$q" ]] && return 0
    zle -M "plz: thinking…"
    cmd=$(_plz_request "$_PLZ_SYS_CMD" "$q" "$PLZ_MODEL" "$PLZ_MODEL_THINKING") || { zle -M "plz: request failed"; return 1 }
    if [[ -z "$cmd" ]]; then
        zle -M "plz: empty response"
        return 1
    fi
    _plz_log "$q" "$cmd"
    BUFFER="$cmd"
    CURSOR=$#BUFFER
    zle -M ""
    zle -R
}
if [[ -o interactive ]] && zle -N plz-widget 2>/dev/null; then
    [[ -n "$PLZ_KEYBIND" ]] && bindkey "$PLZ_KEYBIND" plz-widget
fi
