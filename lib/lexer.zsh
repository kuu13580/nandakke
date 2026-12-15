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

_nandakke_lex_find_literal() {
  emulate -L zsh
  local rest=$1 needle=$2 before
  [[ -n $needle && $rest == *"$needle"* ]] || {
    reply=(0)
    return 1
  }
  before=${rest%%"$needle"*}
  reply=( $(( ${#before} + 1 )) )
}

_nandakke_lex_find_continued() {
  emulate -L zsh
  local rest=$1 tok=$2 n=${#rest} m=${#tok} i=1 j k ch
  while (( i <= n )); do
    if [[ ${rest[i]} == ${tok[1]} ]]; then
      j=$(( i + 1 ))
      k=2
      while (( k <= m )); do
        while (( j <= n )) && [[ ${rest[j]} == '\' && ${rest[j+1]} == $'\n' ]]; do
          (( j += 2 ))
        done
        [[ $j -le $n && ${rest[j]} == ${tok[k]} ]] || break
        (( j++, k++ ))
      done
      if (( k > m )); then
        reply=($i $(( j - 1 )))
        return 0
      fi
    fi
    (( i++ ))
  done
  reply=(0 0)
  return 1
}

_nandakke_lex_token_span() {
  emulate -L zsh
  local buf=$1 pos=$2 tok=$3 rest idx nl_idx end_idx
  rest=${buf[$pos,-1]}
  if [[ $tok == ';' ]]; then
    _nandakke_lex_find_literal "$rest" ';'
    idx=$reply[1]
    _nandakke_lex_find_literal "$rest" $'\n'
    nl_idx=$reply[1]
    if (( nl_idx > 0 && (idx == 0 || nl_idx < idx) )); then
      idx=$nl_idx
    fi
    end_idx=$idx
  else
    _nandakke_lex_find_literal "$rest" "$tok"
    idx=$reply[1]
    if (( idx > 0 )); then
      end_idx=$(( idx + ${#tok} - 1 ))
    elif _nandakke_lex_find_continued "$rest" "$tok"; then
      idx=$reply[1]
      end_idx=$reply[2]
    fi
  fi
  if (( idx == 0 )); then
    reply=("$pos" "$(( pos - 1 ))" "$pos")
    return 1
  fi
  local start=$(( pos + idx - 1 ))
  local end=$(( pos + end_idx - 1 ))
  reply=("$start" "$end" "$(( end + 1 ))")
}

nandakke_lex_command_at_cursor() {
  emulate -L zsh
  local buf=$1 cursor=$2 cpos
  (( cursor >= 0 )) || return 1
  local -a tokens ends
  tokens=(${(Z+c+)buf})
  (( ${#tokens} )) || return 1
  local pos=1 i n tok
  local -a span
  for (( i=1; i<=${#tokens}; i++ )); do
    _nandakke_lex_token_span "$buf" "$pos" "${tokens[i]}"
    span=("${reply[@]}")
    ends+=("${span[2]}")
    pos=${span[3]}
  done
  n=${#tokens}
  local -a seg_first seg_last seg_end
  local in_seg=0 first=0 last=0
  for (( i=1; i<=n; i++ )); do
    if _nandakke_lex_is_separator "${tokens[i]}"; then
      if (( in_seg )); then
        seg_first+=($first)
        seg_last+=($last)
        seg_end+=("${ends[last]}")
        in_seg=0
      fi
    else
      if (( ! in_seg )); then
        first=$i
        in_seg=1
      fi
      last=$i
    fi
  done
  if (( in_seg )); then
    seg_first+=($first)
    seg_last+=($last)
    seg_end+=("${ends[last]}")
  fi
  (( ${#seg_first} )) || return 1
  cpos=$(( cursor + 1 ))
  local chosen=0 s
  for (( s=1; s<=${#seg_first}; s++ )); do
    if (( cpos <= seg_end[s] )); then
      chosen=$s
      break
    fi
  done
  (( chosen )) || chosen=${#seg_first}
  local -a seg_tokens expanded records
  seg_tokens=("${(@)tokens[${seg_first[chosen]},${seg_last[chosen]}]}")
  nandakke_alias_expand_tokens "${seg_tokens[@]}"
  expanded=("${reply[@]}")
  nandakke_lex_commands_from_tokens "${expanded[@]}"
  records=("${reply[@]}")
  (( ${#records} )) || return 1
  reply=("${records[1]}")
}

_nandakke_lex_is_word_boundary() {
  [[ $1 == [[:space:]] || $1 == '|' || $1 == '&' || $1 == ';' || $1 == '<' || $1 == '>' || $1 == '(' || $1 == ')' || $1 == '{' || $1 == '}' ]]
}

_nandakke_lex_word_at_cursor() {
  emulate -L zsh
  local buf=$1 cursor=$2 len=${#1} pos start end ch word offset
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
  offset=$(( cursor - (start - 1) ))
  reply=("$word" "$offset")
  return 0
}

nandakke_lex_option_at_cursor() {
  emulate -L zsh
  local buf=$1 cursor=$2
  nandakke_lex_option_token_at_cursor "$buf" "$cursor" || return 1
  reply=("$reply[1]")
}

nandakke_lex_option_token_at_cursor() {
  emulate -L zsh
  local buf=$1 cursor=$2 word offset
  _nandakke_lex_word_at_cursor "$buf" "$cursor" || return 1
  word=$reply[1]
  offset=$reply[2]
  if [[ $word == -* && $word != '-' ]]; then
    reply=("$word" "$offset")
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
