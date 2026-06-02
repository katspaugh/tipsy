#!/usr/bin/env bats

setup() {
  TIPSY="$BATS_TEST_DIRNAME/../tipsy"
  export HOME="$BATS_TEST_TMPDIR/home"
  export XDG_STATE_HOME="$BATS_TEST_TMPDIR/state"
  export XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/config"
  export SHELL=/bin/sh
  unset TERM_PROGRAM
  mkdir -p "$HOME" "$XDG_CONFIG_HOME/tipsy"
  STATE="$XDG_STATE_HOME/tipsy"
}

# Write a config file that sets the LLM backend command.
set_llm() {
  printf 'TIPSY_LLM=%s\n' "$1" > "$XDG_CONFIG_HOME/tipsy/config"
}

# Poll for a file to appear (background generation).
wait_for_file() {
  local i
  for i in $(seq 1 50); do
    [ -e "$1" ] && return 0
    sleep 0.1
  done
  return 1
}

@test "unknown subcommand exits 2 with usage" {
  run "$TIPSY" bogus
  [ "$status" -eq 2 ]
  [[ "$output" == *"usage: tipsy"* ]]
}

@test "--help exits 0 with usage" {
  run "$TIPSY" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"usage: tipsy"* ]]
}

@test "hook fish prints a fish_greeting function" {
  run "$TIPSY" hook fish
  [ "$status" -eq 0 ]
  [[ "$output" == *"function fish_greeting"* ]]
  [[ "$output" == *"tipsy"* ]]
}

@test "hook zsh prints an interactive-only snippet" {
  run "$TIPSY" hook zsh
  [ "$status" -eq 0 ]
  [[ "$output" == *"command -v tipsy"* ]]
}

@test "hook bash prints an interactive-only snippet" {
  run "$TIPSY" hook bash
  [ "$status" -eq 0 ]
  [[ "$output" == *"command -v tipsy"* ]]
}

@test "hook with unknown shell exits 2" {
  run "$TIPSY" hook tcsh
  [ "$status" -eq 2 ]
}

@test "show with no tip prints first-run message and exits 0" {
  run "$TIPSY" show
  [ "$status" -eq 0 ]
  [[ "$output" == *"first tip is brewing"* ]]
}

@test "bare tipsy defaults to show" {
  run "$TIPSY"
  [ "$status" -eq 0 ]
  [[ "$output" == *"first tip is brewing"* ]]
}

@test "show with a cached tip prints it verbatim" {
  mkdir -p "$STATE"
  printf 'Use rg instead of grep.\n' > "$STATE/current-tip"
  run "$TIPSY" show
  [ "$status" -eq 0 ]
  [ "$output" = "Use rg instead of grep." ]
}

@test "generate writes current-tip from backend output" {
  set_llm "'printf %s \"Try fd instead of find.\"'"
  run "$TIPSY" generate
  [ "$status" -eq 0 ]
  [ -f "$STATE/current-tip" ]
  [ "$(cat "$STATE/current-tip")" = "Try fd instead of find." ]
}

@test "generate appends a dated, flattened entry to tips.log" {
  set_llm "'printf \"line one\\nline two\\n\"'"
  run "$TIPSY" generate
  [ "$status" -eq 0 ]
  run cat "$STATE/tips.log"
  [[ "$output" == "$(date +%Y-%m-%d)"$'\t'"line one line two"* ]]
  [ "${#lines[@]}" -eq 1 ]
}

@test "generate feeds past tips into the prompt" {
  mkdir -p "$STATE"
  printf '2026-06-01\tUse rg instead of grep.\n' > "$STATE/tips.log"
  set_llm "cat"
  run "$TIPSY" generate
  [ "$status" -eq 0 ]
  run cat "$STATE/current-tip"
  [[ "$output" == *"exactly ONE concise"* ]]
  [[ "$output" == *"Use rg instead of grep."* ]]
}

@test "generate releases the lock when done" {
  set_llm "'printf tip'"
  run "$TIPSY" generate
  [ "$status" -eq 0 ]
  [ ! -d "$STATE/lock" ]
}

@test "generate exits 0 silently when lock is held" {
  mkdir -p "$STATE/lock"
  set_llm "'printf tip'"
  run "$TIPSY" generate
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ ! -f "$STATE/current-tip" ]
  [ -d "$STATE/lock" ]
}

@test "generate reclaims a stale lock (older than 10 min)" {
  mkdir -p "$STATE/lock"
  touch -t 202001010000 "$STATE/lock"
  set_llm "'printf tip'"
  run "$TIPSY" generate
  [ "$status" -eq 0 ]
  [ "$(cat "$STATE/current-tip")" = "tip" ]
  [ ! -d "$STATE/lock" ]
}

@test "failed backend preserves the old tip and records the error" {
  mkdir -p "$STATE"
  printf 'old tip\n' > "$STATE/current-tip"
  set_llm "'echo boom >&2; exit 1'"
  run "$TIPSY" generate
  [ "$status" -eq 1 ]
  [ "$(cat "$STATE/current-tip")" = "old tip" ]
  grep -q boom "$STATE/error.log"
  [ ! -d "$STATE/lock" ]
}

@test "empty backend output is treated as failure" {
  mkdir -p "$STATE"
  printf 'old tip\n' > "$STATE/current-tip"
  set_llm "true"
  run "$TIPSY" generate
  [ "$status" -eq 1 ]
  [ "$(cat "$STATE/current-tip")" = "old tip" ]
}

@test "show still exits 0 and prints old tip when backend is broken" {
  mkdir -p "$STATE"
  printf 'old tip\n' > "$STATE/current-tip"
  touch -t 202001010000 "$STATE/current-tip"
  set_llm "'exit 1'"
  run "$TIPSY" show
  [ "$status" -eq 0 ]
  [ "$output" = "old tip" ]
}

@test "show on first run triggers background generation" {
  set_llm "'printf \"fresh tip\"'"
  run "$TIPSY" show
  [ "$status" -eq 0 ]
  wait_for_file "$STATE/current-tip"
  [ "$(cat "$STATE/current-tip")" = "fresh tip" ]
}

@test "show regenerates a stale tip in the background" {
  mkdir -p "$STATE"
  printf 'stale tip\n' > "$STATE/current-tip"
  touch -t 202001010000 "$STATE/current-tip"
  set_llm "'printf \"fresh tip\"'"
  run "$TIPSY" show
  [ "$status" -eq 0 ]
  [ "$output" = "stale tip" ]
  for _ in $(seq 1 50); do
    [ "$(cat "$STATE/current-tip")" = "fresh tip" ] && break
    sleep 0.1
  done
  [ "$(cat "$STATE/current-tip")" = "fresh tip" ]
}

@test "show does not regenerate a fresh tip" {
  set_llm "'printf tip'"
  run "$TIPSY" generate
  [ "$status" -eq 0 ]
  run "$TIPSY" show
  [ "$status" -eq 0 ]
  sleep 0.5
  run cat "$STATE/tips.log"
  [ "${#lines[@]}" -eq 1 ]
}

make_stub_path() {
  STUB="$BATS_TEST_TMPDIR/stubbin"
  mkdir -p "$STUB"
  cat > "$STUB/brew" <<'EOF'
#!/bin/sh
case "$*" in
  "list --formula") printf 'bat\nripgrep\n' ;;
  "list --cask") printf 'kitty\n' ;;
esac
EOF
  cat > "$STUB/sw_vers" <<'EOF'
#!/bin/sh
echo 99.9
EOF
  chmod +x "$STUB/brew" "$STUB/sw_vers"
  export PATH="$STUB:$PATH"
}

@test "prompt includes installed tools from brew and ~/.local/bin" {
  make_stub_path
  mkdir -p "$HOME/.local/bin"
  touch "$HOME/.local/bin/mytool"
  set_llm "cat"
  run "$TIPSY" generate
  [ "$status" -eq 0 ]
  run cat "$STATE/current-tip"
  [[ "$output" == *"## Installed tools"* ]]
  [[ "$output" == *"bat"* ]]
  [[ "$output" == *"kitty"* ]]
  [[ "$output" == *"mytool"* ]]
}

@test "prompt includes system info" {
  make_stub_path
  set_llm "cat"
  run "$TIPSY" generate
  run cat "$STATE/current-tip"
  [[ "$output" == *"## System"* ]]
  [[ "$output" == *"99.9"* ]]
  [[ "$output" == *"$(uname -sm)"* ]]
}

@test "prompt includes zsh aliases when SHELL is zsh" {
  export SHELL=/bin/zsh
  printf "alias gs='git status'\n" > "$HOME/.zshrc"
  printf 'gco() { git checkout "$@"; }\n' >> "$HOME/.zshrc"
  set_llm "cat"
  run "$TIPSY" generate
  run cat "$STATE/current-tip"
  [[ "$output" == *"## Existing aliases and functions"* ]]
  [[ "$output" == *"alias gs='git status'"* ]]
  [[ "$output" == *'gco() { git checkout "$@"; }'* ]]
}

@test "prompt includes fish aliases via fish -c" {
  STUB="$BATS_TEST_TMPDIR/stubbin"
  mkdir -p "$STUB"
  cat > "$STUB/fish" <<'EOF'
#!/bin/sh
[ "$1" = "-c" ] && [ "$2" = "alias; abbr --show" ] && printf 'alias cat bat\n'
EOF
  chmod +x "$STUB/fish"
  export PATH="$STUB:$PATH"
  export SHELL=/usr/local/bin/fish
  set_llm "cat"
  run "$TIPSY" generate
  run cat "$STATE/current-tip"
  [[ "$output" == *"## Existing aliases and functions"* ]]
  [[ "$output" == *"alias cat bat"* ]]
}

@test "generate survives missing context sources" {
  export PATH="/usr/bin:/bin"   # no brew, no fish
  export SHELL=/bin/tcsh        # unsupported shell
  set_llm "'printf tip'"
  run "$TIPSY" generate
  [ "$status" -eq 0 ]
  [ "$(cat "$STATE/current-tip")" = "tip" ]
}

@test "log prints past tips" {
  mkdir -p "$STATE"
  printf '2026-06-01\tUse rg.\n2026-06-02\tUse fd.\n' > "$STATE/tips.log"
  run "$TIPSY" log
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 2 ]
  [[ "${lines[1]}" == *"Use fd."* ]]
}

@test "log with no history says so" {
  run "$TIPSY" log
  [ "$status" -eq 0 ]
  [[ "$output" == *"no tips yet"* ]]
}
