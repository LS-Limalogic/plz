# plz

Zsh plugin translating natural-language requests into shell commands via Claude. The core promise: a generated command never executes on its own — it only ever lands in the user's editable prompt buffer.

## Language

**Request**:
The natural-language text the user types for translation into a command.
_Avoid_: prompt (overloaded: shell prompt, LLM system prompt), question

**Generated Command**:
The shell command produced by the model for a Request. It may be edited or discarded by the user; it is not necessarily ever executed.
_Avoid_: result, output

**Insertion**:
The act of placing a Generated Command into the zsh line editor buffer, from any path (the `plz` function or the ZLE widget). Insertion never executes the command.
_Avoid_: pasting, autocompletion

**Dangerous Command**:
A Generated Command flagged by the danger heuristic as potentially destructive. The flag is a best-effort pattern match, not a guarantee.
_Avoid_: unsafe command, destructive command (implies certainty the heuristic doesn't have)

**Fix Target**:
The single command executed immediately before invoking `plz fix`, paired with its actual exit code. `plz fix` never searches deeper into history; if the previous entry is itself a `plz` invocation, there is no Fix Target and fix refuses to guess.
_Avoid_: last failed command (history search implies weaker guarantees)

**Widget**:
The ZLE hotkey path (`Ctrl-X p`): the entire buffer is the Request, always the fast model, no flags, no explain, no context. The deliberately minimal Insertion path — full control lives in the `plz` command. The Danger Gate invariant still applies.
_Avoid_: hotkey mode, inline mode

**Pipe Mode**:
Any path taken when stdin is a pipe. The piped input is read to EOF and sent with the user's text in one request; the reply is printed as plain text. Pipe Mode has two variants, Explain Mode and Answer Mode. Honors `-s` (smart model) and `-c` (context appended to the user's text, before the piped input). Produces no Generated Command, so nothing is inserted, gated, or logged.

**Explain Mode**:
The Pipe Mode variant that explains the piped input in a few short sentences. Selected when there is no text after `plz`, or when `-e` is given; with `-e`, any text is a focus question. In Pipe Mode, `-e` means "force Explain Mode".
_Avoid_: summary mode

**Answer Mode**:
The Pipe Mode variant that carries out the user's text as an instruction on the piped input (summarise, convert, extract, answer a question). Selected when there is text and no `-e`. Output is plain text of any length, with its own token limit (`PLZ_MAX_TOKENS_ANSWER`), so it can be redirected to a file.

**Usage Log**:
An append-only archive of pairs: the raw Request as typed (for fix: the Fix Target) and the Generated Command. Records generation, not execution — constructed API prompts and appended context never enter the log.
_Avoid_: history (collides with zsh history), audit log (it does not record API traffic)

**Danger Gate**:
The confirmation step required before Insertion of a Dangerous Command: the command is printed with a red warning and inserted only after explicit `y`. Non-dangerous commands skip the gate. Invariant: no Dangerous Command reaches the buffer without passing the gate, on every Insertion path.
_Avoid_: confirmation prompt
