nandakke_strip_control_chars() {
  emulate -L zsh
  local s=$1 out='' ch c i=1 len=${#1}
  while (( i <= len )); do
    ch=${s[i]}
    if [[ $ch == $'\e' ]]; then
      (( i++ ))
      if (( i <= len )) && [[ ${s[i]} == '[' ]]; then
        (( i++ ))
        while (( i <= len )); do
          c=${s[i]}
          (( i++ ))
          [[ $c == [@-~] ]] && break
        done
      fi
      continue
    fi
    case $ch in
      $'\n') out+=$'\n' ;;
      $'\t') out+=' ' ;;
      [[:cntrl:]]) ;;
      *) out+=$ch ;;
    esac
    (( i++ ))
  done
  reply=("$out")
}

nandakke_trim_blank_edges() {
  emulate -L zsh
  local s=$1
  while [[ $s == $'\n'* ]]; do
    s=${s#$'\n'}
  done
  while [[ $s == *$'\n' ]]; do
    s=${s%$'\n'}
  done
  reply=("$s")
}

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
  local msg=$1 clean line log_file
  nandakke_strip_control_chars "$msg"
  clean=$reply[1]
  nandakke_trim_blank_edges "$clean"
  clean=$reply[1]
  line=${clean%%$'\n'*}
  nandakke_log_error "$clean"
  nandakke_error_log_path
  log_file=$reply[1]
  reply=("nandakke: $line")
  [[ -f $log_file ]] && reply+=("ログ: $log_file")
  _nandakke_error_message=$line
}

nandakke_render_lines() {
  emulate -L zsh
  local explanation=$1
  nandakke_strip_control_chars "$explanation"
  nandakke_trim_blank_edges "$reply[1]"
  reply=("$reply[1]")
  if (( ${#NANDAKKE_MAN_SOURCES} )); then
    reply+=("出所: ${(j: / :)NANDAKKE_MAN_SOURCES}")
  fi
  reply+=("トークン数: ${NANDAKKE_CLAUDE_TOKENS} (入力 ${NANDAKKE_CLAUDE_INPUT_TOKENS} / 出力 ${NANDAKKE_CLAUDE_OUTPUT_TOKENS})")
  if (( ${NANDAKKE_MASK_COUNT:-0} > 0 )); then
    reply+=("伏せて送った値: ${NANDAKKE_MASK_COUNT} 件")
  fi
}
