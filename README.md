# plz

Natural language → zsh commands, powered by Claude. Type what you want, get a command in your prompt buffer — review it, edit it, hit Enter to run. Nothing executes automatically.

```
$ plz find files over 1GB modified last week
$ find . -type f -size +1G -mtime -7        ← lands in your prompt, ready to edit
```

## Features

- **Prompt buffer insertion** — generated commands land in your zsh line editor via `print -z`, never auto-executed
- **ZLE widget** (`Ctrl-X p`) — type a question directly at the prompt, hit the hotkey, it's replaced in-place by the command
- **`plz fix`** — repairs your last failed command using its exit code
- **Explain mode** — pipe anything in for a short explanation: `npm test 2>&1 | plz`, or focused: `docker logs app | plz -e why is this crashing`
- **Answer mode** — pipe input plus an instruction, get the result as plain text: `cat data.csv | plz convert to json > out.json`
- **`-e` explain** — one-line explanation printed before the command is inserted
- **`-c` context** — includes cwd, file listing, and git state in the request
- **`-s` smart model** — escalate to Opus for complex multi-stage pipelines
- **Danger flagging** — destructive-looking commands (`rm -rf`, `dd`, `mkfs`, …) get a red warning
- **Usage log** — every prompt/command pair appended to a TSV file (a grep-able personal snippet archive)

## Requirements

- zsh (macOS default)
- `curl` ≥ 7.76 and `jq` (`brew install jq`)
- An Anthropic API key in `CLAUDE_API_KEY` or `ANTHROPIC_API_KEY`

## Install

**Manual:**

```zsh
git clone https://github.com/LS-Limalogic/plz ~/.zsh/plz
echo 'source ~/.zsh/plz/plz.plugin.zsh' >> ~/.zshrc
```

**zinit:**

```zsh
zinit light LS-Limalogic/plz
```

**oh-my-zsh:**

```zsh
git clone https://github.com/LS-Limalogic/plz ${ZSH_CUSTOM:-~/.oh-my-zsh/custom}/plugins/plz
# then add plz to the plugins=(...) array in .zshrc
```

**antidote:**

```
LS-Limalogic/plz
```

> This must be a sourced plugin, not a standalone script — a subprocess cannot push text into its parent shell's prompt buffer or register ZLE widgets.

## Usage

```
plz [flags] <request>      generate a command → lands in your prompt buffer
plz [flags] fix            fix the last failed command (uses its exit code)
<cmd> | plz                explain mode: short explanation of piped input
<cmd> | plz -e [question]  explain mode, optionally focused on a question
<cmd> | plz <instruction>  answer mode: carry out the instruction on piped input
Ctrl-X p                   ZLE widget: convert the current line in-place
```

| Flag | Effect |
|------|--------|
| `-e` | show a one-line explanation before inserting the command; with piped input, force explain mode |
| `-c` | include context (cwd, files, git state) in the request |
| `-s` | use the smart model (Opus) for complex requests |
| `-h` | help |

Examples:

```zsh
plz kill whatever is using port 8080
plz -e -c compress this folder excluding node_modules
plz -s convert all mov files to mp4, keep audio, parallel with 4 jobs
kubectl describe pod api-7f9 | plz -e why is this pod pending
man rsync | col -b | plz list the flags that preserve metadata
plz fix                      # after a command just failed
```

## Configuration

Set before sourcing the plugin (all optional):

| Variable | Default | Meaning |
|----------|---------|---------|
| `PLZ_MODEL` | `claude-sonnet-5-5` | default (fast) model |
| `PLZ_MODEL_SMART` | `claude-opus-5-5` | model used with `-s` |
| `PLZ_MODEL_THINKING` | `between_tools` | `thinking.type` sent with `PLZ_MODEL` (`between_tools` = thinking off on Sonnet 5.5); empty = API default |
| `PLZ_MAX_TOKENS` | `1024` | response token cap |
| `PLZ_MAX_TOKENS_ANSWER` | `4096` | response token cap in answer mode |
| `PLZ_TIMEOUT` | `30` | curl timeout (seconds) |
| `PLZ_HISTORY_FILE` | `~/.local/share/plz/history.tsv` | usage log path |
| `PLZ_KEYBIND` | `^Xp` | ZLE widget hotkey; empty string disables |
| `PLZ_API_KEY` | `$CLAUDE_API_KEY` / `$ANTHROPIC_API_KEY` | API key |

## Usage log

Every generated command is appended as `timestamp<TAB>prompt<TAB>command`:

```zsh
tail ~/.local/share/plz/history.tsv
grep -i tar ~/.local/share/plz/history.tsv   # personal snippet archive
```

## Security notes

- Generated commands are **never executed automatically** — `print -z` puts them in your buffer for review
- Destructive-looking patterns trigger a red warning, but the warning is a heuristic, not a guarantee: **always read the command before Enter**
- Your prompt text (and with `-c`, your cwd/file names/git status) is sent to the Anthropic API
- The API key is passed as a curl header, which is briefly visible in `ps` output on multi-user systems

## License

MIT
