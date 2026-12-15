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
  local limit=${NANDAKKE_TIMEOUT:-60}
  if (( ${+commands[timeout]} )) && [[ $limit == <-> ]] && (( limit > 0 )); then
    # --foreground が無いと timeout が別のプロセスグループに移り、Ctrl+C が claude に届かない
    timeout --foreground "$limit" "$bin" "$@"
  else
    "$bin" "$@"
  fi
}

nandakke_claude_call() {
  emulate -L zsh
  local request_prompt=$1 material=$2 system_prompt=${3:-}
  local -a args
  nandakke_claude_args "$request_prompt" "$system_prompt"
  args=("${reply[@]}")
  printf '%s' "$material" | nandakke_claude_exec "${args[@]}"
}

typeset -g NANDAKKE_CLAUDE_RESULT
typeset -g NANDAKKE_CLAUDE_ERROR
typeset -gi NANDAKKE_CLAUDE_TOKENS NANDAKKE_CLAUDE_INPUT_TOKENS NANDAKKE_CLAUDE_OUTPUT_TOKENS
typeset -g NANDAKKE_CLAUDE_SECONDS=0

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
