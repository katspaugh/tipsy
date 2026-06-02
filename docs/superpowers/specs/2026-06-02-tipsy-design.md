# tipsy — LLM tip of the day for your shell

**Date:** 2026-06-02
**Status:** Approved

## Summary

`tipsy` is a dependency-free POSIX shell script that prints an
environment-aware, LLM-generated tip when an interactive shell starts.
The tip is served instantly from a local cache; generation happens in a
detached background job at most once a day. Tips are personalized to the
user's installed tools, shell aliases/functions, and OS — and never
repeat, thanks to a persistent log of past tips fed back into the prompt.

Example tip:

> Install `bat` from Homebrew. It's the same as `cat` but with syntax
> highlighting. Add an alias to your config: `alias cat='bat'`

Research confirmed no existing tool does this: AI shell assistants
(Butterfish, nsh, fish-ai, shell_gpt) are all reactive (you ask, they
answer); tip-of-the-day tools (fortune, MOTD) are static. tipsy fills
the gap: proactive + personalized.

## Goals

- Zero perceptible shell-startup cost (print = `cat` of a small file).
- One LLM call per day at most, run asynchronously.
- Tips reflect the actual environment: never suggest a tool that is
  already installed or an alias that already exists; never repeat a
  previously shown tip.
- No new runtime dependencies: POSIX sh + standard Unix tools; the LLM
  backend is whatever CLI the user already has (default: Claude Code).
- Shell startup must never break or block, no matter what fails.

## Non-goals

- Reading shell history (privacy decision — explicitly excluded).
- Interactive Q&A or command generation (other tools do this).
- Daemon/scheduler: no launchd/cron; refresh piggybacks on shell start.

## CLI surface

```
tipsy            # default = show: print cached tip; maybe start background refresh
tipsy generate   # gather context → call LLM → write new tip + append to log
tipsy hook SHELL # print the init snippet for fish | zsh | bash
tipsy log        # print past tips with dates
```

## Architecture

A single executable script `tipsy` (POSIX sh, shellcheck-clean), with
state in `~/.local/state/tipsy/` (respecting `$XDG_STATE_HOME`):

| File          | Purpose                                            |
|---------------|----------------------------------------------------|
| `current-tip` | The tip text shown on shell start                  |
| `tips.log`    | Append-only history: `ISO-date<TAB>tip` (one line per tip, newlines flattened) |
| `lock`        | Generation lock dir (`mkdir`-based, atomic)        |
| `error.log`   | stderr of the last failed generation               |

Optional config in `~/.config/tipsy/config` (respecting
`$XDG_CONFIG_HOME`), sourced as sh:

```sh
TIPSY_LLM="claude -p --model haiku"   # backend command; prompt passed on stdin
TIPSY_MAX_AGE_HOURS=20                # refresh threshold
```

### `show` flow (the shell-greeting entry point)

1. Print `current-tip` if it exists; on first run print a one-line
   "first tip is brewing…" notice instead.
2. If `current-tip` is missing or older than `TIPSY_MAX_AGE_HOURS`
   (default 20 — so a "daily" refresh drifts earlier rather than later)
   and the lock is not held, detach `tipsy generate` via `nohup … &`
   with all output redirected, so the shell never waits on it.
3. Always `exit 0`.

Age check uses the file's mtime (stat -f on BSD/macOS, stat -c
fallback for GNU).

### `generate` flow

1. Acquire lock with `mkdir lock`; if held, exit silently. A lock older
   than 10 minutes is considered stale and reclaimed.
2. Gather context (all best-effort; absence of any source is fine):
   - **Installed tools:** `brew list --formula`, `brew list --cask`,
     `ls ~/.local/bin`
   - **Shell config:** detect login shell from `$SHELL`;
     fish → `fish -c 'alias; abbr --show; functions -n'`;
     zsh/bash → grep `alias`/`function` lines from rc files
   - **System:** `uname -sm`, `sw_vers -productVersion` (macOS),
     `$TERM_PROGRAM`
   - **Past tips:** full `tips.log`
3. Build the prompt (see below) and pipe it to `$TIPSY_LLM`.
4. On success (non-empty output, exit 0): write atomically
   (`tmp` + `mv`) to `current-tip`, append a flattened copy with the
   date to `tips.log`.
5. On failure: leave `current-tip` untouched, write stderr to
   `error.log`.
6. Release lock (also on signal, via `trap`).

### Prompt

System-style instructions + context blocks. Key instructions:

- Produce exactly ONE concise, actionable tip for a power user of this
  environment: a tool worth installing, a flag/subcommand of an
  installed tool, an alias/function worth adding, or a workflow trick.
- 1–4 lines of plain text; at most one short command snippet.
- MUST NOT suggest installing anything in the installed-tools list,
  recreating any existing alias/function, or repeating any past tip.
- No preamble, no markdown headings — output is printed verbatim in a
  terminal.

### `hook` output

- `tipsy hook fish` → a `fish_greeting` function calling `tipsy`
- `tipsy hook zsh` / `bash` → an interactive-only `tipsy` call for
  `.zshrc` / `.bashrc`

## Error handling

Cardinal rule: never break or slow shell startup.

- `show` always exits 0 and does no network or LLM work itself.
- Backend missing/failing, no network, rate limits → old tip persists,
  error captured in `error.log`, nothing printed to the user's shell.
- Stale locks (>10 min) are reclaimed so one crashed run can't wedge
  generation forever.
- All context gathering is best-effort; missing sources are skipped.

## Testing

- `shellcheck` clean.
- `bats` suite with a fake backend (e.g.
  `TIPSY_LLM="printf 'fake tip'"`) and `HOME`/XDG vars pointed at a
  temp dir, covering: first-run bootstrap, cache hit (no regeneration
  within max age), regeneration after expiry, lock contention and
  stale-lock reclaim, failed backend preserves old tip, `tips.log`
  append and `log` output, `hook` output per shell, and `show` exiting
  0 in every failure mode.

## Repo layout

```
tipsy            # the script
README.md        # install + hook instructions
LICENSE          # MIT
tests/tipsy.bats
docs/superpowers/specs/   # this spec
```

Distribution: clone/curl the script onto PATH; a Homebrew tap can come
later.
