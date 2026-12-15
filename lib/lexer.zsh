nandakke_lex_is_comment_token() {
  [[ $1 == '#'* ]]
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

_nandakke_lex_is_reserved_word() {
  case $1 in
    '!'|'{'|'}'|do|done|then|elif|else|fi|if|while|until|for|select|case|esac|in) return 0 ;;
  esac
  return 1
}

_nandakke_lex_is_header_keyword() {
  case $1 in
    for|select|case) return 0 ;;
  esac
  return 1
}

_nandakke_lex_is_wrapper() {
  case $1 in
    sudo|doas|env|nohup|time|nice|command|exec|xargs|timeout) return 0 ;;
  esac
  return 1
}

_nandakke_lex_command_prefix_kind() {
  emulate -L zsh
  if _nandakke_lex_is_assignment "$1"; then
    reply=(assignment)
  elif _nandakke_lex_is_wrapper "$1"; then
    reply=(wrapper)
  elif _nandakke_lex_is_header_keyword "$1"; then
    reply=(header)
  elif _nandakke_lex_is_reserved_word "$1"; then
    reply=(reserved)
  else
    reply=(command)
  fi
}

# ラッパーに続く、中のコマンドより前の引数 (オプションとその値) の数を返す
_nandakke_lex_wrapper_args() {
  emulate -L zsh
  local w=$1
  shift
  local -a t=("$@")
  local -i n=${#t} i=1
  local unq
  case $w in
    sudo|doas)
      while (( i <= n )); do
        unq=${(Q)t[i]}
        if [[ $unq == '--' ]]; then
          (( i++ ))
          break
        fi
        [[ $unq == -* ]] || break
        case $unq in
          -u|-g|-C|-D|-h|-p|-r|-t|-T|-U|-c|-e|-i|-s|-V|-R|-E) (( i += 2 )) ;;
          *) (( i++ )) ;;
        esac
      done
      ;;
    env)
      while (( i <= n )); do
        unq=${(Q)t[i]}
        if [[ $unq == '--' ]]; then
          (( i++ ))
          break
        fi
        if [[ $unq == *=* && $unq =~ '^[A-Za-z_][A-Za-z0-9_]*=' ]]; then
          (( i++ ))
          continue
        fi
        [[ $unq == -* ]] || break
        case $unq in
          -u|-C|-S|--unset|--chdir|--split-string) (( i += 2 )) ;;
          *) (( i++ )) ;;
        esac
      done
      ;;
    nice)
      while (( i <= n )); do
        unq=${(Q)t[i]}
        if [[ $unq == '--' ]]; then
          (( i++ ))
          break
        fi
        [[ $unq == -* ]] || break
        case $unq in
          -n|--adjustment) (( i += 2 )) ;;
          *) (( i++ )) ;;
        esac
      done
      ;;
    timeout)
      while (( i <= n )); do
        unq=${(Q)t[i]}
        if [[ $unq == '--' ]]; then
          (( i++ ))
          break
        fi
        [[ $unq == -* ]] || break
        case $unq in
          -s|--signal|-k|--kill-after) (( i += 2 )) ;;
          *) (( i++ )) ;;
        esac
      done
      (( i <= n )) && (( i++ ))
      ;;
    xargs)
      while (( i <= n )); do
        unq=${(Q)t[i]}
        if [[ $unq == '--' ]]; then
          (( i++ ))
          break
        fi
        [[ $unq == -* ]] || break
        case $unq in
          -I|-L|-n|-P|-s|-d|-E|-a|-R|-J|-S|-U) (( i += 2 )) ;;
          *) (( i++ )) ;;
        esac
      done
      ;;
    exec)
      while (( i <= n )); do
        unq=${(Q)t[i]}
        if [[ $unq == '--' ]]; then
          (( i++ ))
          break
        fi
        [[ $unq == -* ]] || break
        case $unq in
          -a) (( i += 2 )) ;;
          *) (( i++ )) ;;
        esac
      done
      ;;
    command|time|nohup)
      while (( i <= n )); do
        unq=${(Q)t[i]}
        if [[ $unq == '--' ]]; then
          (( i++ ))
          break
        fi
        [[ $unq == -* ]] || break
        (( i++ ))
      done
      ;;
  esac
  (( i > n + 1 )) && i=$(( n + 1 ))
  reply=($(( i - 1 )))
}

_nandakke_lex_extract_record() {
  emulate -L zsh
  local -a raw=("$@")
  local i=1 n=${#raw} tok unq cmd sub='' kind
  (( n )) || return 1
  while (( i <= n )); do
    unq=${(Q)raw[i]}
    _nandakke_lex_command_prefix_kind "$unq"
    kind=$reply[1]
    case $kind in
      assignment|reserved)
        (( i++ ))
        continue
        ;;
      header)
        return 1
        ;;
      wrapper)
        if (( i < n )); then
          _nandakke_lex_wrapper_args "$unq" "${(@)raw[$((i+1)),$n]}"
          i=$(( i + 1 + reply[1] ))
        else
          (( i++ ))
        fi
        continue
        ;;
    esac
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
    if _nandakke_lex_find_continued "$rest" "$tok"; then
      idx=$reply[1]
      end_idx=$reply[2]
    else
      idx=0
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

typeset -ga _nandakke_lex_span_tokens _nandakke_lex_span_starts _nandakke_lex_span_ends

nandakke_lex_split_spans() {
  emulate -L zsh
  local text=$1 pos=1 i n
  local -a tokens
  tokens=(${(Z+c+)text})
  _nandakke_lex_span_tokens=("${tokens[@]}")
  _nandakke_lex_span_starts=()
  _nandakke_lex_span_ends=()
  n=${#tokens}
  for (( i=1; i<=n; i++ )); do
    _nandakke_lex_token_span "$text" "$pos" "${tokens[i]}"
    _nandakke_lex_span_starts+=("$reply[1]")
    _nandakke_lex_span_ends+=("$reply[2]")
    pos=$reply[3]
  done
}

# 引数: text, トークン数, tokens, starts, ends, newtok (各 n 個)
nandakke_lex_join_spans() {
  emulate -L zsh
  local text=$1
  local -i n=$2
  local out='' cursor=1
  local -i i
  if (( n == 0 )); then
    reply=("$text")
    return 0
  fi
  local -a all=("${@[3,-1]}")
  local -a tokens=("${(@)all[1,$n]}")
  local -a starts=("${(@)all[$((n+1)),$((2*n))]}")
  local -a ends=("${(@)all[$((2*n+1)),$((3*n))]}")
  local -a newtok=("${(@)all[$((3*n+1)),$((4*n))]}")
  for (( i=1; i<=n; i++ )); do
    if (( starts[i] > cursor )); then
      out+=${text[$cursor,$(( starts[i] - 1 ))]}
    fi
    if [[ ${newtok[i]} == "${tokens[i]}" ]]; then
      out+=${text[$starts[i],$ends[i]]}
    else
      out+=${newtok[i]}
    fi
    cursor=$(( ends[i] + 1 ))
  done
  if (( cursor <= ${#text} )); then
    out+=${text[$cursor,-1]}
  fi
  reply=("$out")
}

nandakke_lex_command_at_cursor() {
  emulate -L zsh
  local buf=$1 cursor=$2 cpos
  (( cursor >= 0 )) || return 1
  nandakke_lex_split_spans "$buf"
  local -a tokens=("${_nandakke_lex_span_tokens[@]}")
  local -a starts=("${_nandakke_lex_span_starts[@]}")
  local -a ends=("${_nandakke_lex_span_ends[@]}")
  (( ${#tokens} )) || return 1
  local i n tok
  n=${#tokens}
  local -a seg_first seg_last seg_start seg_end
  local in_seg=0 first=0 last=0
  for (( i=1; i<=n; i++ )); do
    if _nandakke_lex_is_separator "${tokens[i]}"; then
      if (( in_seg )); then
        seg_first+=($first)
        seg_last+=($last)
        seg_start+=("${starts[first]}")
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
    seg_start+=("${starts[first]}")
    seg_end+=("${ends[last]}")
  fi
  (( ${#seg_first} )) || return 1
  cpos=$(( cursor + 1 ))
  local p=$cursor ch left_is_sep=0 chosen=0 s
  while (( p >= 1 )); do
    ch=${buf[p]}
    [[ $ch == ' ' || $ch == $'\t' ]] || break
    (( p-- ))
  done
  if (( p >= 1 )); then
    ch=${buf[p]}
    if [[ $ch == $'\n' ]]; then
      if (( p == 1 )) || [[ ${buf[$((p-1))]} != '\' ]]; then
        left_is_sep=1
      fi
    elif _nandakke_lex_is_separator "$ch"; then
      left_is_sep=1
    fi
  fi
  if (( left_is_sep )); then
    for (( s=1; s<=${#seg_first}; s++ )); do
      if (( seg_start[s] > cursor )); then
        chosen=$s
        break
      fi
    done
    (( chosen )) || chosen=${#seg_first}
  else
    for (( s=1; s<=${#seg_first}; s++ )); do
      if (( seg_start[s] <= cursor )); then
        chosen=$s
      else
        break
      fi
    done
    (( chosen )) || chosen=1
  fi
  local -a expanded records
  local segment_text=${buf[${seg_start[chosen]},${seg_end[chosen]}]}
  nandakke_alias_expand_buffer "$segment_text"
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
