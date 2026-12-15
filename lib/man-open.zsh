_nandakke_man_word_left_of_cursor() {
  emulate -L zsh
  local buf=$1 cursor=$2 end start ch
  end=$cursor
  while (( end >= 1 )); do
    ch=${buf[end]}
    [[ $ch == ' ' || $ch == $'\t' ]] || break
    (( end-- ))
  done
  (( end >= 1 )) || return 1
  ch=${buf[end]}
  _nandakke_lex_is_word_boundary "$ch" && return 1
  start=$end
  while (( start > 1 )); do
    ch=${buf[$((start-1))]}
    _nandakke_lex_is_word_boundary "$ch" && break
    (( start-- ))
  done
  local word=${buf[$start,$end]}
  reply=("$word" $(( ${#word} - 1 )))
}

nandakke_man_option_at_cursor() {
  emulate -L zsh
  local buf=$1 cursor=$2 word offset rest base ch
  if ! nandakke_lex_option_token_at_cursor "$buf" "$cursor"; then
    _nandakke_man_word_left_of_cursor "$buf" "$cursor" || return 1
    word=$reply[1]
    [[ $word == -* && $word != '-' ]] || return 1
    offset=$reply[2]
  else
    word=$reply[1]
    offset=$reply[2]
  fi
  if [[ $word == --* ]]; then
    base=${word%%=*}
    [[ $base == '--' ]] && return 1
    reply=("$base")
    return 0
  fi
  if [[ $word == -*=* ]]; then
    base=${word%%=*}
    if (( offset >= ${#base} )); then
      offset=1
    fi
    word=$base
  fi
  rest=${word#-}
  [[ -n $rest ]] || return 1
  if [[ $rest =~ '^[0-9]+$' ]]; then
    reply=("-${rest}")
    return 0
  fi
  if (( ${#word} == 2 )); then
    reply=("$word")
    return 0
  fi
  if (( offset >= 1 && offset < ${#word} )); then
    ch=${word[$(( offset + 1 ))]}
  else
    ch=${word[2]}
  fi
  [[ -n $ch && $ch != '-' ]] || return 1
  reply=("-${ch}")
}

nandakke_man_option_search_pattern() {
  emulate -L zsh
  local opt=$1 esc='' ch i
  [[ -n $opt ]] || return 1
  for (( i=1; i<=${#opt}; i++ )); do
    ch=${opt[i]}
    case $ch in
      '.'|'['|']'|'*'|'^'|'$'|'+'|'?'|'('|')'|'{'|'}'|'|'|'\') esc+="\\$ch" ;;
      *) esc+=$ch ;;
    esac
  done
  reply=("^[[:space:]]*${esc}([^[:alnum:]-]|\$)")
}

nandakke_man_search_pattern_matches() {
  emulate -L zsh
  local text=$1 pattern=$2 line indent best=-1
  [[ -n $pattern ]] || return 1
  local -a lines
  lines=("${(f)text}")
  for line in "${lines[@]}"; do
    [[ $line =~ $pattern ]] || continue
    indent=${line%%[![:space:]]*}
    (( best < 0 || ${#indent} < best )) && best=${#indent}
  done
  (( best >= 0 )) || return 1
  # 他のオプションの説明文中の言及より、字下げの浅い定義行に合わせる (curl の -L など)
  reply=("^[[:space:]]{${best}}${pattern#'^[[:space:]]*'}")
}

nandakke_man_open_page() {
  emulate -L zsh
  local name=$1 text=$2 pattern=${3:-} less
  if less=$(whence -p less 2>/dev/null) && [[ -n $less ]]; then
    nandakke_man_open_text "$text" "$pattern" "$less"
  else
    man "$name"
  fi
}

nandakke_man_open_text() {
  emulate -L zsh
  local text=$1 pattern=${2:-} less=${3:-}
  [[ -n $less ]] || less=$(whence -p less 2>/dev/null)
  if [[ -n $less ]]; then
    local -a args=(-R)
    if nandakke_man_search_pattern_matches "$text" "$pattern"; then
      args+=(-p "$reply[1]")
    fi
    print -r -- "$text" | "$less" "${args[@]}"
  elif [[ -n ${PAGER:-} ]] && whence -p -- ${PAGER%% *} >/dev/null 2>&1; then
    print -r -- "$text" | ${=PAGER}
  else
    print -r -- "$text"
  fi
}
