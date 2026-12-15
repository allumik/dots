# Aliases and functions shared by bash and zsh; sourced from both rc files.

alias cp='cp -i'          # confirm before overwriting something
alias df='df -h'          # human-readable sizes
alias free='free -m'      # show sizes in MB
alias more='less'
alias ls='ls --color=auto'
alias la='ls -A'
alias ll='eza -alF'
alias tux='tmux new-session -A -s main'
alias of='xdg-open "$(fzf --preview "bat {}")"'
alias es='$EDITOR "$(fzf --preview "bat {}")"'

# Pull, re-pin and reconfigure deskmeat from this repo's guix/ tree.
update-guix() {
  local dir=${1:-$HOME/Projects/dots/guix}
  guix pull -C "$dir/channels.scm" &&
    guix describe -f channels > "$dir/channels-lock.scm" &&
    sudo guix time-machine -C "$dir/channels-lock.scm" -- \
      system reconfigure -L "$dir/modules" "$dir/deskmeat.scm"
}

# tmux position: window/windows|session/sessions, e.g. 1/3|1/2.
# window: active window's ordinal among this session's windows.
# session: $TMUX's third comma-field is our session-id number;
# list-sessions is name-sorted so NR is a stable ordinal.
_tmux_pos() {
  local w=$(tmux list-windows -F "#{window_active}" 2>/dev/null \
    | awk '$0==1{i=NR} END{print i"/"NR}')
  local s=$(tmux list-sessions -F "#{session_id}" 2>/dev/null \
    | awk -v c="${TMUX##*,}" 'substr($0,2)==c{i=NR} END{print i"/"NR}')
  printf '%s|%s' "$w" "$s"
}
