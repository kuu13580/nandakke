nandakke_lex_tokens() {
  emulate -L zsh
  reply=(${(Z+c+)${1}})
}

nandakke_lex_is_comment_token() {
  [[ $1 == '#'* ]]
}

nandakke_lex_last_is_comment() {
  emulate -L zsh
  local text=$1
  while [[ $text == *$'\n' ]]; do
    text=${text%$'\n'}
  done
  local -a tokens
  tokens=(${(Z+c+)text})
  (( ${#tokens} )) || return 1
  nandakke_lex_is_comment_token "${tokens[-1]}"
}

_nandakke_lex_is_separator() {
  case $1 in
    '|'|'|&'|'||'|'&&'|';'|'&'|'('|')'|'{'|'}') return 0 ;;
  esac
  return 1
}

_nandakke_lex_is_redirect() {
  [[ $1 =~ '^[0-9]*(<|>|&>)' ]]
}

_nandakke_lex_is_assignment() {
  [[ $1 =~ '^[A-Za-z_][A-Za-z0-9_]*=' ]]
}

_nandakke_lex_extract_record() {
  emulate -L zsh
  local -a raw=("$@")
  local i=1 n=${#raw} tok unq cmd sub=''
  (( n )) || return 1
  while (( i <= n )); do
    unq=${(Q)raw[i]}
    if _nandakke_lex_is_assignment "$unq"; then
      (( i++ ))
      continue
    fi
    if [[ $unq == '!' || $unq == 'time' ]]; then
      (( i++ ))
      continue
    fi
    break
  done
  (( i <= n )) || return 1
  cmd=${(Q)raw[i]}
  [[ -n $cmd ]] || return 1
  if (( ${NANDAKKE_SUBCOMMAND_COMMANDS[(Ie)$cmd]} )); then
    local j=$(( i + 1 ))
    while (( j <= n )); do
      unq=${(Q)raw[j]}
      if [[ $unq == '-' ]]; then
        (( j++ ))
        continue
      fi
      if [[ $unq == -* ]]; then
        if [[ $cmd == git && $unq == (-C|-c|--git-dir|--work-tree|--namespace|--super-prefix|--config-env|--exec-path) ]]; then
          (( j += 2 ))
        else
          (( j++ ))
        fi
        continue
      fi
      if [[ $unq =~ '^[A-Za-z0-9][A-Za-z0-9_-]*$' ]]; then
        sub=$unq
      fi
      break
    done
  fi
  if [[ -n $sub ]]; then
    reply=("$cmd"$'\t'"$sub")
  else
    reply=("$cmd")
  fi
  return 0
}

nandakke_lex_commands_from_tokens() {
  emulate -L zsh
  local -a tokens=("$@") clean=() records=()
  local tok skip_next=0
  for tok in "${tokens[@]}"; do
    if nandakke_lex_is_comment_token "$tok"; then
      continue
    fi
    if _nandakke_lex_is_separator "$tok"; then
      if (( ${#clean} )); then
        _nandakke_lex_extract_record "${clean[@]}" && records+=("${reply[@]}")
        clean=()
      fi
      skip_next=0
      continue
    fi
    if _nandakke_lex_is_redirect "$tok"; then
      skip_next=1
      continue
    fi
    if (( skip_next )); then
      skip_next=0
      continue
    fi
    clean+=("$tok")
  done
  if (( ${#clean} )); then
    _nandakke_lex_extract_record "${clean[@]}" && records+=("${reply[@]}")
  fi
  reply=("${records[@]}")
}

nandakke_lex_commands() {
  emulate -L zsh
  local -a tokens
  tokens=(${(Z+c+)${1}})
  nandakke_lex_commands_from_tokens "${tokens[@]}"
}

_nandakke_lex_is_word_boundary() {
  [[ $1 == [[:space:]] || $1 == '|' || $1 == '&' || $1 == ';' || $1 == '<' || $1 == '>' || $1 == '(' || $1 == ')' || $1 == '{' || $1 == '}' ]]
}

nandakke_lex_option_at_cursor() {
  emulate -L zsh
  local buf=$1 cursor=$2 len=${#1} pos start end ch word
  (( cursor >= 0 && cursor < len )) || return 1
  pos=$(( cursor + 1 ))
  ch=${buf[pos]}
  _nandakke_lex_is_word_boundary "$ch" && return 1
  start=$pos
  end=$pos
  while (( start > 1 )); do
    ch=${buf[$(( start - 1 ))]}
    _nandakke_lex_is_word_boundary "$ch" && break
    (( start-- ))
  done
  while (( end < len )); do
    ch=${buf[$(( end + 1 ))]}
    _nandakke_lex_is_word_boundary "$ch" && break
    (( end++ ))
  done
  word=${buf[$start,$end]}
  if [[ $word == -* && $word != '-' ]]; then
    reply=("$word")
    return 0
  fi
  return 1
}

nandakke_lex_strip_comment_lines() {
  emulate -L zsh
  local text=$1 out= line
  local -a lines
  lines=("${(f)text}")
  for line in "${lines[@]}"; do
    if [[ $line =~ '^[[:space:]]*#' ]]; then
      continue
    fi
    [[ -n $out ]] && out+=$'\n'
    out+=$line
  done
  reply=("$out")
}

nandakke_lex_trim_text() {
  emulate -L zsh
  local s=$1
  s=${s#"${s%%[![:space:]]*}"}
  s=${s%"${s##*[![:space:]]}"}
  reply=("$s")
}

nandakke_lex_split_comment() {
  emulate -L zsh
  local text=$1
  while [[ $text == *$'\n' ]]; do
    text=${text%$'\n'}
  done
  [[ -n $text ]] || return 1
  local line=${text##*$'\n'}
  local -a tokens
  tokens=(${(Z+c+)line})
  (( ${#tokens} )) || return 1
  local last=${tokens[-1]}
  nandakke_lex_is_comment_token "$last" || return 1
  local len=${#line} clen=${#last}
  local start=$(( len - clen + 1 ))
  (( start >= 1 )) || return 1
  [[ ${line[$start,$len]} == "$last" ]] || return 1
  local prefix=''
  if (( start > 1 )); then
    prefix=${line[1,$((start-1))]}
  fi
  reply=("$prefix" "$last")
  return 0
}
