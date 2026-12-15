nandakke_claude_args() {
  emulate -L zsh
  local request_prompt=$1 system_prompt=${2:-$NANDAKKE_SYSTEM_PROMPT}
  reply=(
    -p
    --model "${NANDAKKE_MODEL:-haiku}"
    --output-format json
    --setting-sources ""
    --tools ""
    --strict-mcp-config
    --no-session-persistence
    --system-prompt "$system_prompt"
    "$request_prompt"
  )
}

nandakke_claude_exec() {
  local bin=${NANDAKKE_CLAUDE_BIN:-claude}
  "$bin" "$@"
}

nandakke_claude_call() {
  emulate -L zsh
  local request_prompt=$1 material=$2 system_prompt=${3:-}
  local -a args
  nandakke_claude_args "$request_prompt" "$system_prompt"
  args=("${reply[@]}")
  printf '%s' "$material" | nandakke_claude_exec "${args[@]}"
}

_nandakke_json_ltrim() {
  local s=$1 lead=${1%%[![:space:]]*}
  reply=("${s#$lead}")
}

_nandakke_json_extract_string() {
  emulate -L zsh
  local json=$1 key=$2 rest raw='' ch i len
  local marker="\"${key}\":"
  rest=${json#*"$marker"}
  [[ $rest == "$json" ]] && return 1
  _nandakke_json_ltrim "$rest"
  rest=$reply[1]
  [[ ${rest[1]} == '"' ]] || return 1
  len=${#rest}
  i=2
  while (( i <= len )); do
    ch=${rest[i]}
    if [[ $ch == '"' ]]; then
      break
    fi
    if [[ $ch == '\' ]]; then
      (( i + 1 <= len )) || return 1
      raw+=${rest[i,i+1]}
      (( i += 2 ))
      continue
    fi
    raw+=$ch
    (( i++ ))
  done
  (( i <= len )) || return 1
  reply=("$raw")
}

_nandakke_json_unescape() {
  emulate -L zsh
  local raw=$1 out='' ch next hex i=1 len=${#1}
  while (( i <= len )); do
    ch=${raw[i]}
    if [[ $ch == '\' ]]; then
      (( i++ ))
      (( i <= len )) || break
      next=${raw[i]}
      case $next in
        '"') out+='"' ;;
        '\') out+='\' ;;
        '/') out+='/' ;;
        n) out+=$'\n' ;;
        r) out+=$'\r' ;;
        t) out+=$'\t' ;;
        b) out+=$'\b' ;;
        f) out+=$'\f' ;;
        u)
          hex=${raw[$((i+1)),$((i+4))]}
          if [[ $hex =~ '^[0-9A-Fa-f]{4}$' ]]; then
            out+=$(printf "\\u$hex")
            (( i += 4 ))
          else
            out+=$next
          fi
          ;;
        *) out+=$next ;;
      esac
    else
      out+=$ch
    fi
    (( i++ ))
  done
  reply=("$out")
}

_nandakke_json_extract_object() {
  emulate -L zsh
  local json=$1 key=$2 rest ch i len depth=0 in_str=0 esc=0 start
  local marker="\"${key}\":"
  rest=${json#*"$marker"}
  [[ $rest == "$json" ]] && return 1
  _nandakke_json_ltrim "$rest"
  rest=$reply[1]
  len=${#rest}
  for (( i=1; i<=len; i++ )); do
    [[ ${rest[i]} == '{' ]] && { start=$i; break }
  done
  (( start )) || return 1
  for (( i=start; i<=len; i++ )); do
    ch=${rest[i]}
    if (( in_str )); then
      if (( esc )); then
        esc=0
      elif [[ $ch == '\' ]]; then
        esc=1
      elif [[ $ch == '"' ]]; then
        in_str=0
      fi
      continue
    fi
    case $ch in
      '"') in_str=1 ;;
      '{') (( depth++ )) ;;
      '}')
        (( depth-- ))
        if (( depth == 0 )); then
          reply=("${rest[$start,$i]}")
          return 0
        fi
        ;;
    esac
  done
  return 1
}

_nandakke_json_number() {
  emulate -L zsh
  local obj=$1 key=$2 needle ch i j len depth=0 in_str=0 esc=0 num
  needle="\"${key}\":"
  len=${#obj}
  for (( i=1; i<=len; i++ )); do
    ch=${obj[i]}
    if (( in_str )); then
      if (( esc )); then
        esc=0
      elif [[ $ch == '\' ]]; then
        esc=1
      elif [[ $ch == '"' ]]; then
        in_str=0
      fi
      continue
    fi
    if [[ $ch == '"' ]]; then
      if (( depth == 1 )) && [[ ${obj[i,i+${#needle}-1]} == "$needle" ]]; then
        j=$(( i + ${#needle} ))
        while (( j <= len )) && [[ ${obj[j]} == [[:space:]] ]]; do
          (( j++ ))
        done
        num=${obj[j,len]%%[^0-9]*}
        [[ -n $num ]] || num=0
        reply=("$num")
        return 0
      fi
      in_str=1
      continue
    fi
    case $ch in
      '{') (( depth++ )) ;;
      '}') (( depth-- )) ;;
    esac
  done
  reply=(0)
  return 0
}

typeset -g NANDAKKE_CLAUDE_RESULT
typeset -g NANDAKKE_CLAUDE_ERROR
typeset -gi NANDAKKE_CLAUDE_TOKENS NANDAKKE_CLAUDE_INPUT_TOKENS NANDAKKE_CLAUDE_OUTPUT_TOKENS

nandakke_claude_parse_json() {
  emulate -L zsh
  local json=$1 raw usage
  local -i input=0 cache_create=0 cache_read=0 output=0 total=0
  NANDAKKE_CLAUDE_RESULT=''
  NANDAKKE_CLAUDE_ERROR=''
  NANDAKKE_CLAUDE_TOKENS=0
  NANDAKKE_CLAUDE_INPUT_TOKENS=0
  NANDAKKE_CLAUDE_OUTPUT_TOKENS=0
  [[ -n $json ]] || return 1
  if _nandakke_json_extract_string "$json" result; then
    raw=$reply[1]
    _nandakke_json_unescape "$raw"
    NANDAKKE_CLAUDE_RESULT=$reply[1]
  fi
  if [[ $json =~ '"is_error"[[:space:]]*:[[:space:]]*true' ]]; then
    NANDAKKE_CLAUDE_ERROR=${NANDAKKE_CLAUDE_RESULT:-'claude がエラーを返しました'}
    return 1
  fi
  [[ -n $NANDAKKE_CLAUDE_RESULT ]] || return 1
  if _nandakke_json_extract_object "$json" usage; then
    usage=$reply[1]
    _nandakke_json_number "$usage" input_tokens; input=$reply[1]
    _nandakke_json_number "$usage" cache_creation_input_tokens; cache_create=$reply[1]
    _nandakke_json_number "$usage" cache_read_input_tokens; cache_read=$reply[1]
    _nandakke_json_number "$usage" output_tokens; output=$reply[1]
  fi
  total=$(( input + cache_create + cache_read + output ))
  NANDAKKE_CLAUDE_INPUT_TOKENS=$(( input + cache_create + cache_read ))
  NANDAKKE_CLAUDE_OUTPUT_TOKENS=$output
  NANDAKKE_CLAUDE_TOKENS=$total
  return 0
}
