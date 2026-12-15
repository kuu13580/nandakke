nandakke_error_log_path() {
  emulate -L zsh
  local dir=${NANDAKKE_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/nandakke}
  reply=("$dir/last-error.log")
}

nandakke_log_error() {
  emulate -L zsh
  local msg=$1 dir log_file
  nandakke_error_log_path
  log_file=$reply[1]
  dir=${log_file:h}
  if (( ${+builtins[zf_mkdir]} )); then
    zf_mkdir -p -- "$dir" 2>/dev/null || return 1
  else
    mkdir -p -- "$dir" 2>/dev/null || return 1
  fi
  print -r -- "$msg" >| "$log_file" 2>/dev/null || return 1
  _nandakke_log_path=$log_file
}

nandakke_report_error() {
  emulate -L zsh
  local msg=$1 clean line log_file style=${NANDAKKE_STYLE:-stack}
  nandakke_strip_control_chars "$msg"
  clean=$reply[1]
  nandakke_trim_blank_edges "$clean"
  clean=$reply[1]
  line=${clean%%$'\n'*}
  nandakke_log_error "$clean"
  nandakke_error_log_path
  log_file=$reply[1]
  if [[ $style == plain ]]; then
    reply=("nandakke: $line")
    [[ -f $log_file ]] && reply+=("ログ: $log_file")
    _nandakke_error_message=$line
    return 0
  fi
  local errline="✗ ${line}" logline='' timeout=0
  [[ ${NANDAKKE_ERROR_TIMEOUT:-0} == 1 || $line == *タイムアウト* ]] && timeout=1
  NANDAKKE_ERROR_TIMEOUT=0
  if _nandakke_color_enabled; then
    errline=$'\e[31m'"${errline}"$'\e[0m'
  fi
  reply=("$errline")
  [[ -f $log_file ]] && logline="  ログ ${log_file}"
  if (( timeout )); then
    if [[ -n $logline ]]; then
      logline+="  ·  待ち時間は NANDAKKE_TIMEOUT で変えられます"
    else
      logline="  ·  待ち時間は NANDAKKE_TIMEOUT で変えられます"
    fi
  fi
  if [[ -n $logline ]]; then
    if _nandakke_color_enabled; then
      logline=$'\e[90m'"${logline}"$'\e[0m'
    fi
    reply+=("$logline")
  fi
  _nandakke_error_message=$line
}
