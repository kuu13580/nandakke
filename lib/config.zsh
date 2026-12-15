zmodload -F zsh/files b:zf_mkdir b:zf_rm 2>/dev/null

if (( ! ${+NANDAKKE_CACHE_DIR} )); then
  typeset -g NANDAKKE_CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/nandakke"
fi
if (( ! ${+NANDAKKE_MAX_MAN_CHARS} )); then
  typeset -gi NANDAKKE_MAX_MAN_CHARS=500000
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
if (( ! ${+NANDAKKE_TIMEOUT} )); then
  typeset -gi NANDAKKE_TIMEOUT=60
fi
if (( ! ${+NANDAKKE_STYLE} )); then
  typeset -g NANDAKKE_STYLE=stack
fi
if (( ! ${+NANDAKKE_META} )); then
  typeset -g NANDAKKE_META=badge
fi
if (( ! ${+NANDAKKE_PROGRESS} )); then
  typeset -g NANDAKKE_PROGRESS=spinner
fi
if (( ! ${+NANDAKKE_COLOR} )); then
  typeset -g NANDAKKE_COLOR=auto
fi
zmodload zsh/zselect 2>/dev/null

_nandakke_make_tempfile() {
  emulate -L zsh
  local dir=${TMPDIR:-/tmp} file='' attempt
  if (( ${+commands[mktemp]} )); then
    file=$(mktemp "$dir/nandakke.XXXXXXXXXX" 2>/dev/null) || file=''
  fi
  if [[ -z $file ]]; then
    for attempt in {1..100}; do
      file="$dir/nandakke.$$.${RANDOM}${RANDOM}"
      if ( umask 077; setopt noclobber; : > "$file" ) 2>/dev/null; then
        break
      fi
      file=''
    done
  fi
  [[ -n $file ]] || return 1
  reply=("$file")
}
