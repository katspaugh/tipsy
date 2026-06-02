# tipsy 🍸

An LLM-generated, environment-aware tip of the day for your shell.

Every morning, the first shell you open shows you one tip tuned to *your*
machine: a tool worth installing, a flag you didn't know on a tool you
already use, an alias worth adding. tipsy knows what you have installed,
what you've aliased, and every tip it has shown you before — so it never
suggests `alias cat='bat'` twice.

Tips print instantly from cache; generation happens in a detached
background job at most once a day. Shell startup is never blocked,
even if the LLM is down.

## Install

Put `tipsy` on your PATH:

    curl -fsSL https://raw.githubusercontent.com/katspaugh/tipsy/main/tipsy \
      -o ~/.local/bin/tipsy && chmod +x ~/.local/bin/tipsy

Requires an LLM CLI — by default [Claude Code](https://claude.com/claude-code)
(`claude`), configurable to anything that reads a prompt on stdin.

## Hook it into your shell

    tipsy hook fish >> ~/.config/fish/config.fish
    tipsy hook zsh  >> ~/.zshrc
    tipsy hook bash >> ~/.bashrc

## Configuration

`~/.config/tipsy/config` (sourced as sh):

    TIPSY_LLM="claude -p --model haiku"   # any command: prompt on stdin, tip on stdout
    TIPSY_MAX_AGE_HOURS=20                # how often to refresh

## Commands

    tipsy            # print the cached tip; refresh in background if stale
    tipsy generate   # generate a new tip right now
    tipsy log        # everything it has ever told you
    tipsy hook SHELL # print the init snippet (fish, zsh, bash)

State lives in `~/.local/state/tipsy/`. No shell history is ever read —
only your installed tools, aliases, and past tips are sent to the LLM
backend you configure.

## Test

    brew install bats-core shellcheck
    bats tests/tipsy.bats && shellcheck tipsy
