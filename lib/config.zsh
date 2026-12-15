zmodload -F zsh/files b:zf_mkdir b:zf_rm 2>/dev/null

if (( ! ${+NANDAKKE_CACHE_DIR} )); then
  typeset -g NANDAKKE_CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/nandakke"
fi
if (( ! ${+NANDAKKE_MAX_MAN_CHARS} )); then
  typeset -gi NANDAKKE_MAX_MAN_CHARS=400000
fi
if (( ! ${+NANDAKKE_PACKAGED_DIRS} )); then
  typeset -ga NANDAKKE_PACKAGED_DIRS=(/bin /usr/bin /sbin /usr/sbin)
fi
if (( ! ${+NANDAKKE_SUBCOMMAND_COMMANDS} )); then
  typeset -ga NANDAKKE_SUBCOMMAND_COMMANDS=(
    git docker podman systemctl journalctl kubectl helm cargo npm yarn pnpm gh rustup
  )
fi
zmodload zsh/datetime 2>/dev/null
if (( ! ${+NANDAKKE_ENTER_SUPPRESS_SECONDS} )); then
  typeset -g NANDAKKE_ENTER_SUPPRESS_SECONDS=0.3
fi
