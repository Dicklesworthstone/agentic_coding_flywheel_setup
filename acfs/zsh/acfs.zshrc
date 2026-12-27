# shellcheck shell=bash disable=SC2034,SC1091
# ~/.acfs/zsh/acfs.zshrc
# ACFS canonical zsh config (managed). Safe, fast, minimal duplication.
#
# SC2034: ZSH_THEME, plugins, PROMPT, RPROMPT are used by zsh/omz (not bash)
# SC1091: Dynamic source paths can't be followed by shellcheck

# --- SSH stty guard (prevents weird remote terminal settings) ---
if [[ -n "$SSH_CONNECTION" ]]; then
  stty() {
    case "$1" in
      *:*:*) return 0 ;;  # ignore colon-separated terminal settings
      *) command stty "$@" ;;
    esac
  }
fi

# --- Terminal type fallback (Ghostty, Kitty, etc.) ---
# Fall back to xterm-256color if current $TERM is unknown to the system.
# This fixes "unknown terminal type" errors with modern terminals like Ghostty.
if [[ -n "$TERM" ]] && ! infocmp "$TERM" &>/dev/null; then
  export TERM="xterm-256color"
fi

# --- Paths (early) ---
# Keep PATH free of duplicates: every tmux pane, `exec zsh`, and
# `source ~/.zshrc` re-runs the prepends below, and without this the PATH
# grows by six entries each time.
typeset -U path PATH
# Each line below PREPENDS, so the LAST prepend ends up first in PATH.
export PATH="$HOME/.cargo/bin:$PATH"

# Go (support both apt-style and /usr/local/go)
export PATH="$HOME/go/bin:$PATH"
[[ -d /usr/local/go/bin ]] && export PATH="/usr/local/go/bin:$PATH"

# Bun
export BUN_INSTALL="$HOME/.bun"
[[ -d "$BUN_INSTALL/bin" ]] && export PATH="$BUN_INSTALL/bin:$PATH"
# _bun has a #compdef header, so let compinit autoload it from fpath (same
# pattern as _acfs below). Sourcing it here would run compinit early — before
# oh-my-zsh and the fpath additions below — so compinit would run twice per
# shell and the first pass would scan the wrong fpath.
[[ -s "$HOME/.bun/_bun" ]] && fpath=("$HOME/.bun" "${fpath[@]}")

# Ensure user-local binaries take precedence (e.g., native Claude install).
export PATH="$HOME/.local/bin:$PATH"

# User ~/bin takes highest precedence (for custom shims), so it must be the
# final prepend — anything earlier would be outranked by the lines above.
[[ -d "$HOME/bin" ]] && export PATH="$HOME/bin:$PATH"
if command -v zsh &>/dev/null; then
  export SHELL="$(command -v zsh)"
fi

# Atuin remains available through the guarded shim in ~/.local/bin. Do not
# source Atuin's env file here; it can put the real binary ahead of the shim.

# --- Oh My Zsh ---
export ZSH="$HOME/.oh-my-zsh"

# Each interactive pane can start its own gitstatus daemon. Keep its worker
# pool small on swarm hosts instead of scaling every pane to the CPU count.
# Set this before OMZ loads the theme, and preserve explicit user settings.
: "${GITSTATUS_NUM_THREADS:=2}"

# `-i` and a PTY do not imply that a shell will display a human prompt:
# agent wrappers commonly use `zsh -lic command`. Check -c by presence so
# even an empty command skips prompt startup. Keep paths and aliases below
# available; only prompt themes and their daemons are suppressed.
typeset -g _ACFS_PROMPT_ENABLED=false
if [[ -o interactive && -t 0 && -t 1 && ${+ZSH_EXECUTION_STRING} -eq 0
      && -z "${CODEX_REMOTE_PAYLOAD:-}" && -z "${SIFS_AGENT:-}"
      && -z "${AGENT_ENV:-}" && "${TERM_PROGRAM:-}" != vscode ]]; then
  _ACFS_PROMPT_ENABLED=true
fi

ZSH_THEME=""
if [[ "$_ACFS_PROMPT_ENABLED" == true ]]; then
  ZSH_THEME="powerlevel10k/powerlevel10k"
fi

# Disable p10k configuration wizard - we provide a pre-configured ~/.p10k.zsh
# This is a fallback in case the config file is missing for some reason
typeset -g POWERLEVEL9K_DISABLE_CONFIGURATION_WIZARD=true

# Oh My Zsh auto-update
# reminder, not auto: auto mode did a network fetch on the first shell of
# every day (slow/offline VPS shells blocked on it); `acfs update
# --shell-only` owns OMZ updates.
zstyle ':omz:update' mode reminder
zstyle ':omz:update' frequency 7

# Plugins
plugins=(
  git
  sudo
  colored-man-pages
  # command-not-found: REMOVED 2026-09-15. The plugin points
  # command_not_found_handler at /usr/lib/command-not-found, a python3 script
  # that searches the apt database. Measured cost of a single typo: 1.8 s on
  # trj, 1.0-2.3 s across the fleet, and it also overrode the fast handler
  # installed from ~/.zshenv. zsh's built-in "command not found" message is
  # instant; run `command-not-found <cmd>` by hand if you want the apt hint.
  docker
  docker-compose
  python
  pip
  tmux
  tmuxinator
  systemd
  rsync
  zsh-autosuggestions
  zsh-syntax-highlighting
)

# --- ACFS Tab Completion (zsh) ---
# fpath must gain the completions directory BEFORE oh-my-zsh runs compinit,
# or the #compdef header in _acfs is never registered and `acfs <TAB>`
# silently does nothing.
if [[ -f "${ACFS_HOME:-$HOME/.acfs}/completions/_acfs" ]]; then
  fpath=("${ACFS_HOME:-$HOME/.acfs}/completions" "${fpath[@]}")
fi

# Load OMZ if installed
if [[ -f "$ZSH/oh-my-zsh.sh" ]]; then
  source "$ZSH/oh-my-zsh.sh"
else
  # No oh-my-zsh (Arch/Omarchy installs skip it on purpose). OMZ normally
  # supplies compinit, history persistence and sane interactive options, so
  # provide the essentials ourselves. Nothing here overrides a value the
  # user's own ~/.zshrc (sourced before this loader on Arch) already set.
  autoload -Uz compinit && compinit
  : "${HISTFILE:=$HOME/.zsh_history}"
  (( HISTSIZE > 1000 )) || HISTSIZE=50000
  (( SAVEHIST > 1000 )) || SAVEHIST=50000
  setopt append_history share_history hist_ignore_dups hist_ignore_space \
         hist_reduce_blanks extended_history inc_append_history
  setopt auto_cd interactive_comments
  # Prompt: keep the user's starship (Omarchy's default) if present and not
  # already initialised; otherwise fall back to a compact informative prompt
  # rather than zsh's bare `%m%#`.
  if [[ "$_ACFS_PROMPT_ENABLED" == true ]]; then
    if command -v starship &>/dev/null; then
      (( ${+functions[starship_precmd]} )) || eval "$(starship init zsh)"
    elif [[ -z "${PROMPT:-}" || "$PROMPT" == '%m%# ' ]]; then
      PROMPT='%F{green}%n@%m%f %F{blue}%~%f %# '
    fi
  fi
  # mise (Omarchy's runtime manager) must be activated per shell to put its
  # shims on PATH; skip if the user's rc already did it.
  if command -v mise &>/dev/null; then
    (( ${+functions[mise]} )) || eval "$(mise activate zsh)"
  fi
fi

# --- Editor preference (respect an EDITOR the user already set) ---
if [[ -z "${EDITOR:-}" ]]; then
  if [[ -n "$SSH_CONNECTION" ]]; then
    export EDITOR='vim'
  else
    export EDITOR='nvim'
  fi
fi

# --- Modern CLI aliases (only if present) ---
if command -v lsd &>/dev/null; then
  alias ls='lsd --inode --long --all'
  alias ll='lsd -l'
  alias la='lsd -la'
  alias l='lsd'
  alias tree='lsd --tree'
elif command -v eza &>/dev/null; then
  alias ls='eza --icons'
  alias ll='eza -l --icons'
  alias la='eza -la --icons'
  alias l='eza --icons --classify'
  alias tree='eza --tree --icons'
else
  alias ll='ls -alF'
  alias la='ls -A'
  alias l='ls -CF'
fi

# Prefer bat over batcat (Debian/Ubuntu names it batcat)
if command -v bat &>/dev/null; then
  alias cat='bat'
elif command -v batcat &>/dev/null; then
  alias cat='batcat'
fi
# fd/fdfind as a standalone alias (NOT aliased over 'find' — fd has incompatible syntax)
if command -v fd &>/dev/null; then
  alias fdfind='fd'
elif command -v fdfind &>/dev/null; then
  alias fd='fdfind'
fi
# ripgrep as standalone aliases (NOT aliased over 'grep' — rg is not a drop-in
# replacement: e.g. grep's -E means ERE while rg's -E means --encoding, so
# `grep -E 'pat' file` breaks under an alias. Same principle as fd/find above.)
if command -v rg &>/dev/null; then
  alias rgrep='rg'
  alias search='rg'
fi
# dust is not flag-compatible with du (`du -sh .` printed dust's help), so it
# is not aliased over du; run `dust` directly.
command -v btop &>/dev/null && alias top='btop'
command -v nvim &>/dev/null && alias vim='nvim'
command -v lazygit &>/dev/null && alias lg='lazygit'
command -v lazydocker &>/dev/null && alias lzd='lazydocker'

# --- Git aliases ---
alias gs='git status'
alias gd='git diff'
alias gdc='git diff --cached'
alias gp='git push'
alias gpu='git pull'
alias gco='git checkout'
alias gcm='git commit -m'
alias gca='git commit -a -m'
alias gb='git branch'
alias glog='git log --oneline --graph --decorate'

# --- Docker aliases ---
alias dc='docker compose'
alias dps='docker ps'
alias dpsa='docker ps -a'
alias dimg='docker images'
alias dex='docker exec -it'

# --- Directory shortcuts ---
alias dev='cd ~/Development'
alias proj='cd /data/projects'
alias dots='cd ~/dotfiles'
alias p='cd /data/projects'

# --- Package manager convenience (distro-aware) ---
if command -v pacman &>/dev/null; then
  # Arch-family
  alias update='sudo pacman -Syu'
  # Named pacinst, not install: an `install` alias shadows /usr/bin/install,
  # which nearly every upstream README uses (`install -m 0755 tool ~/.local/bin/`).
  alias pacinst='sudo pacman -S'
else
  # Debian/Ubuntu
  alias update='sudo apt update && sudo apt upgrade -y && sudo apt autoremove -y'
  # Named aptinst, not install: an `install` alias shadows /usr/bin/install,
  # which nearly every upstream README uses (`install -m 0755 tool ~/.local/bin/`).
  alias aptinst='sudo apt install'
  # Named aptsearch (not `search`) so it can't shadow the ripgrep `search`
  # alias defined in the modern-CLI block above.
  alias aptsearch='apt search'
fi

# Update agent CLIs
alias uca='acfs update --agents-only --force'

# --- Custom functions ---
mkcd() { mkdir -p "$1" && cd "$1" || return; }

extract() {
  if [[ -f "$1" ]]; then
    case "$1" in
      *.tar.bz2) tar xjf "$1" ;;
      *.tar.gz)  tar xzf "$1" ;;
      *.bz2)     bunzip2 "$1" ;;
      *.rar)     unrar x "$1" ;;
      *.gz)      gunzip "$1" ;;
      *.tar)     tar xf "$1" ;;
      *.tbz2)    tar xjf "$1" ;;
      *.tgz)     tar xzf "$1" ;;
      *.zip)     unzip "$1" ;;
      *.Z)       uncompress "$1" ;;
      *.7z)      7z x "$1" ;;
      *)         echo "'$1' cannot be extracted" ;;
    esac
  else
    echo "'$1' is not a valid file"
  fi
}

# --- Safe "ls after cd" via chpwd hook (no overriding cd) ---
autoload -U add-zsh-hook
_acfs_ls_after_cd() {
  # only in interactive shells
  [[ -o interactive ]] || return
  if command -v lsd &>/dev/null; then
    lsd
  elif command -v eza &>/dev/null; then
    eza --icons
  else
    ls
  fi
}
add-zsh-hook chpwd _acfs_ls_after_cd

# --- Tool settings ---
export UV_LINK_MODE=copy

# Cargo env (if present)
[[ -f "$HOME/.cargo/env" ]] && source "$HOME/.cargo/env"

# nvm (Node Version Manager)
#
# Sourcing nvm.sh plainly runs nvm_auto -> nvm_version -> nvm_resolve_alias on
# every interactive shell. That walks the versions tree and costs 2-38s per
# shell (measured: trj 37,968ms, css 2,746ms, ts2 4,523ms), so every new pane
# and every command in a fresh shell pays it.
#
# nvm.sh is also the only thing that puts node on PATH, so it can't just be
# dropped. Resolve the node bin directly with zsh builtins, and load nvm.sh
# (and its completion) only when `nvm` itself is first run. Even with --no-use,
# parsing nvm.sh costs 108-146 ms per shell on a loaded host (trj, 2026-10-14),
# and every cat/ls/sort/tail exec there costs 10-35 ms.
# nvm 0.40+ installs under $XDG_CONFIG_HOME/nvm when that is set (common on
# Arch/Omarchy), and the user may have pointed NVM_DIR elsewhere; honour both.
export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
if [[ ! -s "$NVM_DIR/nvm.sh" && -s "${XDG_CONFIG_HOME:-$HOME/.config}/nvm/nvm.sh" ]]; then
    export NVM_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/nvm"
fi
if [[ -s "$NVM_DIR/nvm.sh" ]]; then
    if [[ -z "${NVM_BIN:-}" || ! -x "${NVM_BIN}/node" ]]; then
        # A pinned default alias is a concrete version (v26.0.0); symbolic ones
        # ("node", "lts/*") need nvm to resolve, so fall back to newest installed.
        _acfs_nvm_default=""
        [[ -r "$NVM_DIR/alias/default" ]] && _acfs_nvm_default="$(<"$NVM_DIR/alias/default")"
        if [[ "$_acfs_nvm_default" == v* && -x "$NVM_DIR/versions/node/$_acfs_nvm_default/bin/node" ]]; then
            _acfs_nvm_bin="$NVM_DIR/versions/node/$_acfs_nvm_default/bin"
        else
            # Newest installed version: numeric glob sort, descending (= sort -V | tail -n 1).
            # A prerelease (v27.0.0-alpha.1) counts only when no final release is installed.
            # The zsh glob qualifiers sit inside eval so the file stays bash-parseable.
            _acfs_nvm_newest_bin() {
                emulate -L zsh
                local -a bins
                # shellcheck disable=SC2016
                eval 'bins=("$NVM_DIR"/versions/node/v<->.<->.<->/bin(N-/nOn) "$NVM_DIR"/versions/node/v*/bin(N-/nOn))'
                _acfs_nvm_bin="${bins[1]:-}"
            }
            _acfs_nvm_newest_bin
            unset -f _acfs_nvm_newest_bin
        fi
        if [[ -n "${_acfs_nvm_bin:-}" && -x "$_acfs_nvm_bin/node" ]]; then
            case ":$PATH:" in
                *":$_acfs_nvm_bin:"*) ;;
                *) export PATH="$_acfs_nvm_bin:$PATH" ;;
            esac
            export NVM_BIN="$_acfs_nvm_bin"
        fi
        unset _acfs_nvm_default _acfs_nvm_bin
    fi
    if ! typeset -f nvm >/dev/null 2>&1; then
        nvm() {
            unset -f nvm
            source "$NVM_DIR/nvm.sh" --no-use
            [[ -s "$NVM_DIR/bash_completion" ]] && source "$NVM_DIR/bash_completion"
            nvm "$@"
        }
    fi
fi

# Zoxide (better cd)
command -v zoxide &>/dev/null && eval "$(zoxide init zsh)"

# direnv
command -v direnv &>/dev/null && eval "$(direnv hook zsh)"

# fzf integration (optional)
export DISABLE_FZF_KEY_BINDINGS=1
[[ -f "$HOME/.fzf.zsh" ]] && source "$HOME/.fzf.zsh"

# Atuin (shell history)
#
# Managed here -- not in ~/.zshrc -- so ACFS controls its hook ordering
# (after compinit and fzf, so atuin's ctrl-r wins) and can repair the
# configuration on update (#359). The upstream installer's unmanaged
# `eval "$(atuin init zsh)"` line in ~/.zshrc is commented out by
# acfs-update; this block is the one that counts.
#
# User overrides: set ACFS_NO_ATUIN_INIT=1 before this file is sourced to
# keep atuin uninitialized (e.g. to run your own `atuin init` with custom
# flags), or set ACFS_ATUIN_INIT_FLAGS to pass extra flags here.
if [[ -z "${ACFS_NO_ATUIN_INIT:-}" ]] && command -v atuin &>/dev/null; then
  # ${=...} word-splits deliberately so multiple flags work.
  eval "$(atuin init zsh ${=ACFS_ATUIN_INIT_FLAGS:-})"
fi

# --- Prompt config ---
if [[ "${TERM_PROGRAM:-}" == "vscode" ]]; then
  PROMPT='%n@%m:%~%# '
  RPROMPT=''
elif [[ "$_ACFS_PROMPT_ENABLED" == true ]]; then
  [[ -f "$HOME/.p10k.zsh" ]] && source "$HOME/.p10k.zsh"
fi

# --- Shell editing mode ---
bindkey -e

# --- ACFS env shim (optional) ---
[[ -f "$HOME/.local/bin/env" ]] && source "$HOME/.local/bin/env"

# --- ACFS CLI ---
# Provides `acfs <subcommand>` for post-install utilities
acfs() {
  local acfs_home="${ACFS_HOME:-$HOME/.acfs}"
  local acfs_bin="$HOME/.local/bin/acfs"
  local cmd="${1:-help}"
  shift 1 2>/dev/null || true

  case "$cmd" in
    newproj|new)
      if [[ -f "$acfs_home/scripts/lib/newproj.sh" ]]; then
        bash "$acfs_home/scripts/lib/newproj.sh" "$@"
      elif [[ -x "$acfs_bin" ]]; then
        "$acfs_bin" newproj "$@"
      else
        echo "Error: newproj.sh not found"
        echo "Re-run the ACFS installer to get the latest scripts"
        return 1
      fi
      ;;
    services|svc)
      if [[ -f "$acfs_home/scripts/lib/acfs-services.sh" ]]; then
        bash "$acfs_home/scripts/lib/acfs-services.sh" "$@"
      elif [[ -x "$acfs_bin" ]]; then
        "$acfs_bin" services "$@"
      else
        echo "Error: acfs-services.sh not found"
        echo "Re-run the ACFS installer to get the latest scripts"
        return 1
      fi
      ;;
    services-setup|setup)
      if [[ -f "$acfs_home/scripts/services-setup.sh" ]]; then
        bash "$acfs_home/scripts/services-setup.sh" "$@"
      elif [[ -x "$acfs_bin" ]]; then
        "$acfs_bin" services-setup "$@"
      else
        echo "Error: services-setup.sh not found"
        echo "Re-run the ACFS installer to get the latest scripts"
        return 1
      fi
      ;;
    doctor|check)
      if [[ -f "$acfs_home/scripts/lib/doctor.sh" ]]; then
        bash "$acfs_home/scripts/lib/doctor.sh" "$@"
      elif [[ -x "$acfs_bin" ]]; then
        "$acfs_bin" doctor "$@"
      else
        echo "Error: doctor.sh not found"
        echo "Re-run the ACFS installer to get the latest scripts"
        return 1
      fi
      ;;
    session|sessions)
      if [[ -f "$acfs_home/scripts/lib/doctor.sh" ]]; then
        bash "$acfs_home/scripts/lib/doctor.sh" session "$@"
      elif [[ -x "$acfs_bin" ]]; then
        "$acfs_bin" session "$@"
      else
        echo "Error: doctor.sh not found"
        echo "Re-run the ACFS installer to get the latest scripts"
        return 1
      fi
      ;;
    update)
      if [[ -f "$acfs_home/scripts/lib/update.sh" ]]; then
        bash "$acfs_home/scripts/lib/update.sh" "$@"
      elif [[ -x "$acfs_bin" ]]; then
        "$acfs_bin" update "$@"
      else
        echo "Error: update.sh not found"
        echo "Re-run the ACFS installer to get the latest scripts"
        return 1
      fi
      ;;
    status)
      if [[ -f "$acfs_home/scripts/lib/status.sh" ]]; then
        bash "$acfs_home/scripts/lib/status.sh" "$@"
      elif [[ -x "$acfs_bin" ]]; then
        "$acfs_bin" status "$@"
      else
        echo "Error: status.sh not found"
        echo "Re-run the ACFS installer to get the latest scripts"
        return 1
      fi
      ;;
    continue|progress)
      if [[ -f "$acfs_home/scripts/lib/continue.sh" ]]; then
        bash "$acfs_home/scripts/lib/continue.sh" "$@"
      elif [[ -x "$acfs_bin" ]]; then
        "$acfs_bin" continue "$@"
      else
        echo "Error: continue.sh not found"
        echo "Re-run the ACFS installer to get the latest scripts"
        return 1
      fi
      ;;
    info|i)
      if [[ -f "$acfs_home/scripts/lib/info.sh" ]]; then
        bash "$acfs_home/scripts/lib/info.sh" "$@"
      elif [[ -x "$acfs_bin" ]]; then
        "$acfs_bin" info "$@"
      else
        echo "Error: info.sh not found"
        echo "Re-run the ACFS installer to get the latest scripts"
        return 1
      fi
      ;;
    cheatsheet|cs)
      if [[ -f "$acfs_home/scripts/lib/cheatsheet.sh" ]]; then
        bash "$acfs_home/scripts/lib/cheatsheet.sh" "$@"
      elif [[ -x "$acfs_bin" ]]; then
        "$acfs_bin" cheatsheet "$@"
      else
        echo "Error: cheatsheet.sh not found"
        echo "Re-run the ACFS installer to get the latest scripts"
        return 1
      fi
      ;;
    dashboard|dash)
      if [[ -f "$acfs_home/scripts/lib/dashboard.sh" ]]; then
        bash "$acfs_home/scripts/lib/dashboard.sh" "$@"
      elif [[ -x "$acfs_bin" ]]; then
        "$acfs_bin" dashboard "$@"
      else
        echo "Error: dashboard.sh not found"
        echo "Re-run the ACFS installer to get the latest scripts"
        return 1
      fi
      ;;
    support-bundle|bundle)
      if [[ -f "$acfs_home/scripts/lib/support.sh" ]]; then
        bash "$acfs_home/scripts/lib/support.sh" "$@"
      elif [[ -x "$acfs_bin" ]]; then
        "$acfs_bin" support-bundle "$@"
      else
        echo "Error: support.sh not found"
        echo "Re-run the ACFS installer to get the latest scripts"
        return 1
      fi
      ;;
    provisioning-packet|provider-packet)
      if [[ -f "$acfs_home/scripts/lib/provisioning_packet.sh" ]]; then
        bash "$acfs_home/scripts/lib/provisioning_packet.sh" "$@"
      elif [[ -x "$acfs_bin" ]]; then
        "$acfs_bin" provisioning-packet "$@"
      else
        echo "Error: provisioning_packet.sh not found"
        echo "Re-run the ACFS installer to get the latest scripts"
        return 1
      fi
      ;;
    installer-cache)
      if [[ -f "$acfs_home/scripts/lib/offline_artifact_pack.sh" ]]; then
        bash "$acfs_home/scripts/lib/offline_artifact_pack.sh" "$@"
      elif [[ -x "$acfs_bin" ]]; then
        "$acfs_bin" installer-cache "$@"
      else
        echo "Error: offline_artifact_pack.sh not found"
        echo "Re-run the ACFS installer to get the latest scripts"
        return 1
      fi
      ;;
    landing-plane|land|closeout)
      if [[ -f "$acfs_home/scripts/lib/landing_plane.sh" ]]; then
        bash "$acfs_home/scripts/lib/landing_plane.sh" "$@"
      elif [[ -x "$acfs_bin" ]]; then
        "$acfs_bin" landing-plane "$@"
      else
        echo "Error: landing_plane.sh not found"
        echo "Re-run the ACFS installer to get the latest scripts"
        return 1
      fi
      ;;
    provenance|prov)
      if [[ -f "$acfs_home/scripts/lib/provenance.sh" ]]; then
        bash "$acfs_home/scripts/lib/provenance.sh" "$@"
      elif [[ -x "$acfs_bin" ]]; then
        "$acfs_bin" provenance "$@"
      else
        echo "Error: provenance.sh not found"
        echo "Re-run the ACFS installer to get the latest scripts"
        return 1
      fi
      ;;
    changelog|changes|log)
      if [[ -f "$acfs_home/scripts/lib/changelog.sh" ]]; then
        bash "$acfs_home/scripts/lib/changelog.sh" "$@"
      elif [[ -x "$acfs_bin" ]]; then
        "$acfs_bin" changelog "$@"
      else
        echo "Error: changelog.sh not found"
        echo "Re-run the ACFS installer to get the latest scripts"
        return 1
      fi
      ;;
    notifications|notify)
      if [[ -f "$acfs_home/scripts/lib/notifications.sh" ]]; then
        bash "$acfs_home/scripts/lib/notifications.sh" "$@"
      elif [[ -x "$acfs_bin" ]]; then
        "$acfs_bin" notifications "$@"
      else
        echo "Error: notifications.sh not found"
        echo "Re-run the ACFS installer to get the latest scripts"
        return 1
      fi
      ;;
    export-config|export)
      if [[ -f "$acfs_home/scripts/lib/export-config.sh" ]]; then
        bash "$acfs_home/scripts/lib/export-config.sh" "$@"
      elif [[ -x "$acfs_bin" ]]; then
        "$acfs_bin" export-config "$@"
      else
        echo "Error: export-config.sh not found"
        echo "Re-run the ACFS installer to get the latest scripts"
        return 1
      fi
      ;;
    version|-v|--version)
      if [[ -f "$acfs_home/VERSION" ]]; then
        cat "$acfs_home/VERSION"
      else
        echo "ACFS version unknown"
      fi
      ;;
    help|-h|--help)
      # The binary's help is the complete, canonical list (rescue, capacity,
      # swarm, hold, undo, ...); this static copy is only a fallback.
      if [[ -x "$acfs_bin" ]]; then
        "$acfs_bin" help
        return
      fi
      echo "ACFS - Agentic Coding Flywheel Setup"
      echo ""
      echo "Usage: acfs <command>"
      echo ""
      echo "Commands:"
      echo "  newproj         Create new project (git, br, AGENTS.md, Claude settings)"
      echo "                  Use 'acfs newproj -i' for interactive TUI wizard"
      echo "  info            Quick system overview (hostname, IP, uptime, progress)"
      echo "  cheatsheet      Command reference (aliases, shortcuts)"
      echo "  dashboard, dash <generate|serve> - Static HTML dashboard"
      echo "  continue        View installation progress (after Ubuntu upgrade)"
      echo "  services        Manage background daemons (start/stop/status/logs)"
      echo "  services-setup  Configure AI agents and cloud services"
      echo "  doctor          Check system health and tool status"
      echo "  status          Quick one-line health summary (fast, no network)"
      echo "  session         List/export/import agent sessions (cass)"
      echo "  support-bundle  Collect diagnostic data for troubleshooting"
      echo "  provisioning-packet Validate/render provider packet JSON"
      echo "  installer-cache Build a verified installer entrypoint cache"
      echo "  landing-plane   Closeout checklist for gates, Beads, Mail, and reservations"
      echo "  provenance      Installed-tool provenance ledger for diagnostics"
      echo "  changelog       Show recent changes (--all, --since 7d, --json)"
      echo "  export-config   Export config for backup/migration (--json, --minimal)"
      echo "  notifications   Manage push notifications via ntfy.sh"
      echo "  update          Update ACFS tools to latest versions"
      echo "  version         Show ACFS version"
      echo "  help            Show this help message"
      echo ""
      echo "Output formats (for info/doctor/cheatsheet):"
      echo "  --json          JSON output for scripting"
      echo "  --html          Self-contained HTML dashboard (info only)"
      echo "  --minimal       Just the essentials (info only)"
      ;;
    *)
      # Pass unknown commands to the binary (supports newproj and future commands)
      if [[ -x "$acfs_bin" ]]; then
        "$acfs_bin" "$cmd" "$@"
      else
        echo "Error: Unknown command '$cmd' and acfs binary not found at $acfs_bin"
        echo "Try 'acfs help' for available commands."
        return 1
      fi
      ;;
  esac
}

# --- Agent aliases (saved module selection and installation mode) ---
# Read on each launch so an existing tmux pane observes later policy changes.
# An ambient MODE from an older installer must never override saved policy.
_acfs_agent_installation_mode() {
  local provider_module="${1:-}" home_dir="${HOME%/}"
  local acfs_home="${ACFS_HOME:-$home_dir/.acfs}"
  local state_file="${ACFS_STATE_FILE:-}"
  local state_lib="$acfs_home/scripts/lib/state.sh"
  local install_mode="" policy_rc=0
  # Use the same account/runtime/system checkpoint precedence as new projects
  # and swarm panes. Run the Bash library in an isolated process so it neither
  # mutates this Zsh session nor loads installer progress hooks or BASH_ENV.
  install_mode="$(/usr/bin/env -i HOME="$home_dir" PATH=/usr/sbin:/usr/bin:/sbin:/bin \
      ACFS_HOME="$acfs_home" ACFS_SYSTEM_STATE_FILE="${ACFS_SYSTEM_STATE_FILE:-/var/lib/acfs/state.json}" \
      /bin/bash --noprofile --norc -p -c \
      '[[ "$2" == /* && "$2" != / && "$2" != *[[:cntrl:]]* ]] || exit 1
       case "$4" in agents.claude|agents.codex) ;; *) exit 1 ;; esac
       source "$1" --selection-only >/dev/null || exit 1
       state_file="$(state_get_launch_file "$2" "$3")" || exit 1
       default_state="$2/.acfs/state.json"
       if [[ "$state_file" == "$default_state" && ! -e "$state_file" && ! -L "$state_file" ]]; then
         printf "vibe\n"
         exit 0
       fi
       current_user="$(/usr/bin/id -un)" || exit 1
       if [[ "$state_file" == "$default_state" ]]; then
         state_load_module_selection "$state_file" "$2" "$current_user" allow-legacy-identity || exit 1
       else
         state_load_module_selection "$state_file" "$2" "$current_user" || exit 1
       fi
       state_validate_module_selection_catalog_file "$5" || exit 1
       state_module_is_selected "$4" || {
         selection_rc=$?
         [[ "$selection_rc" != 1 ]] || exit 3
         exit 1
       }
       case "$ACFS_STATE_INSTALL_MODE" in safe|vibe) ;; *) exit 1 ;; esac
       printf "%s\n" "$ACFS_STATE_INSTALL_MODE"' \
      acfs-agent-policy "$state_lib" "$home_dir" "$state_file" "$provider_module" \
      "$acfs_home/scripts/generated/manifest_index.sh" 2>/dev/null)" || policy_rc=$?
  if (( policy_rc == 3 )); then
    printf 'ACFS: %s is outside the saved module selection; refusing agent launch.\n' "$provider_module" >&2
    return 1
  elif (( policy_rc != 0 )) || [[ "$install_mode" != safe && "$install_mode" != vibe ]]; then
    printf 'ACFS: cannot validate the saved installation policy; refusing agent launch. Restore a valid checkpoint and ACFS runtime.\n' >&2
    return 1
  fi
  printf '%s\n' "$install_mode"
}

_acfs_launch_claude() {
  local install_mode=""
  local -a permission_args=()
  install_mode="$(_acfs_agent_installation_mode agents.claude)" || return $?
  [[ "$install_mode" != vibe ]] || permission_args=(--dangerously-skip-permissions)
  NODE_OPTIONS="--max-old-space-size=32768" "$HOME/.local/bin/claude" "${permission_args[@]}" --model claude-opus-5-6 "$@"
}
alias cc='_acfs_launch_claude'
# cod pins model + effort on the command line: the Codex CLI rewrites
# ~/.codex/config.toml from its own model picker, so a bare alias silently
# drifts to whatever effort was last selected. Flags beat config.toml.
_acfs_launch_codex() {
  local install_mode=""
  local -a permission_args=()
  install_mode="$(_acfs_agent_installation_mode agents.codex)" || return $?
  [[ "$install_mode" != vibe ]] || permission_args=(--dangerously-bypass-approvals-and-sandbox)
  command codex "${permission_args[@]}" --search -c model=gpt-6.3-astra -c model_reasoning_effort=persistent "$@"
}
alias cod='_acfs_launch_codex'

# agy/gmi: Antigravity CLI (Google), locked to ACFS policy.
alias agy='$HOME/.local/bin/agy-locked'
alias gmi='$HOME/.local/bin/agy-locked'

# --- Bun project helpers ---
alias bdev='bun run dev'
alias bl='bun run lint'
alias bt='bun run type-check'

# --- br (beads_rust) alias guard ---
# Older ACFS versions incorrectly aliased br='bun run dev'. Remove stale alias if br binary exists.
# whence -p finds the binary path, ignoring aliases/functions (zsh-specific)
if whence -p br &>/dev/null && alias br &>/dev/null; then
  unalias br 2>/dev/null
fi
# bd is the legacy Go beads binary name; alias it to br (beads_rust)
if whence -p br &>/dev/null; then
  alias bd='br'
fi

# MCP Agent Mail helper (leave the real `am` CLI available for service/macros)
amserve() {
  if ! command -v am &>/dev/null; then
    echo "am CLI not found — repair with: acfs update --stack-only"
    return 1
  fi

  # Detect MCP base path: Rust am uses /mcp/, Python mcp_agent_mail uses /api/
  local am_mcp_path="/mcp/"
  if ! am --version 2>/dev/null | grep -q '^am '; then
    am_mcp_path="/api/"
  fi

  am serve-http --host "${ACFS_AGENT_MAIL_HOST:-127.0.0.1}" --port "${ACFS_AGENT_MAIL_PORT:-8765}" --path "$am_mcp_path"
}

# --- ACFS tool aliases (new tools) ---
# RCH: offload cargo/gcc builds to remote workers
command -v rch &>/dev/null && alias rb='rch exec -- cargo build --release'
command -v rch &>/dev/null && alias rt='rch exec -- cargo test'
# FrankenSearch
command -v fsfs &>/dev/null && alias fs='fsfs search'
# Process Triage
command -v pt &>/dev/null && alias ptop='pt top'
# Storage Ballast Helper
command -v sbh &>/dev/null && alias sbs='sbh status'
# Cross-Agent Session Resumer
command -v casr &>/dev/null && alias resume='casr resume'
# Doodlestein Self-Releaser
command -v dsr &>/dev/null && alias dsrc='dsr check --all'
# Agent Settings Backup
command -v asb &>/dev/null && alias asbk='asb backup --all'
# Post-Compact Reminder (no alias needed, runs as a hook)
# Eidetic Engine (agent memory)
command -v ee &>/dev/null && alias eectx='ee pack'
# Franken Markdown (render md to HTML/PDF)
command -v fmd &>/dev/null && alias fmdpdf='fmd --to pdf'
# Pi Agent Rust (resume last session)
command -v pi &>/dev/null && alias pir='pi --continue'
# Power Failure Resumer (preview recovery plan)
command -v pfr &>/dev/null && alias pfrd='pfr --dry-run'
# Repo Updater
command -v ru &>/dev/null && alias rusync='ru sync'

# --- Keybindings (quality of life) ---
# Ctrl+Arrow for word movement
bindkey "^[[1;5C" forward-word
bindkey "^[[1;5D" backward-word

# Alt+Arrow for word movement
bindkey "^[[1;3C" forward-word
bindkey "^[[1;3D" backward-word
bindkey "^[^[[C" forward-word
bindkey "^[^[[D" backward-word

# Ctrl+Backspace and Ctrl+Delete. On the Linux console (and terminals set to
# send ^H for plain Backspace, e.g. PuTTY's Control-H mode) binding ^H to
# word-kill makes ordinary Backspace eat a whole word, so guard by TERM and
# provide Alt+Backspace as the always-available word-kill.
if [[ "$TERM" != linux ]]; then
  bindkey "^H" backward-kill-word
fi
bindkey "^[^?" backward-kill-word
bindkey "^[[3;5~" kill-word

# Home/End keys
bindkey "^[[H" beginning-of-line
bindkey "^[[F" end-of-line
bindkey "^[[1~" beginning-of-line
bindkey "^[[4~" end-of-line

# --- Beads Viewer (bv) protection ---
# Prevent gcloud's 'bv' (BigQuery Visualizer) from shadowing beads_viewer.
# This function ensures the correct bv is always invoked, regardless of PATH order.
# Must be defined AFTER .zshrc.local is sourced (where gcloud SDK may modify PATH).
bv() {
  local bv_bin=""
  # Check known locations in order of preference
  for candidate in "$HOME/.local/bin/bv" "$HOME/.bun/bin/bv" "$HOME/go/bin/bv" "$HOME/.cargo/bin/bv"; do
    if [[ -x "$candidate" ]]; then
      bv_bin="$candidate"
      break
    fi
  done
  # Fallback: search PATH but skip gcloud's bv
  if [[ -z "$bv_bin" ]]; then
    while IFS= read -r p; do
      if [[ "$p" != *"google-cloud-sdk"* ]]; then
        bv_bin="$p"
        break
      fi
    done < <(whence -ap bv 2>/dev/null)
  fi
  if [[ -n "$bv_bin" ]]; then
    "$bv_bin" "$@"
  else
    echo "Error: beads_viewer (bv) not found. Repair with:" >&2
    echo "  acfs update --stack-only" >&2
    return 1
  fi
}

# --- Local overrides ---
# Sourced LAST so ~/.zshrc.local can genuinely override anything above
# (e.g. `alias cc='claude'` without --dangerously-skip-permissions, or
# `bindkey -v`). It used to be sourced before the aliases and keybindings,
# which silently re-armed them on every new shell.
[[ -f "$HOME/.zshrc.local" ]] && source "$HOME/.zshrc.local"
