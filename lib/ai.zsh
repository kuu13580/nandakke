_nandakke_remove_file() {
  if (( ${+builtins[zf_rm]} )); then
    zf_rm -f -- "$1"
  else
    rm -f -- "$1"
  fi
}

_nandakke_drain_input() {
  local k count=0
  while (( count < 1000 )); do
    read -t 0.01 -k 1 k 2>/dev/null || break
    (( count++ ))
  done
}

typeset -g NANDAKKE_AI_STATUS=''
typeset -g NANDAKKE_AI_RESULT=''

nandakke_ai_call_widget() {
  emulate -L zsh
  local ai_prompt=$1 material=$2 system_prompt=${3:-}
  local errfile json err st flag=0
  NANDAKKE_AI_STATUS=''
  NANDAKKE_AI_RESULT=''
  errfile="${TMPDIR:-/tmp}/nandakke.$$.$RANDOM"
  (: >| "$errfile") 2>/dev/null || errfile=''
  trap 'flag=1' INT
  if [[ -n $errfile ]]; then
    json=$(nandakke_claude_call "$ai_prompt" "$material" "$system_prompt" 2>"$errfile")
  else
    json=$(nandakke_claude_call "$ai_prompt" "$material" "$system_prompt")
  fi
  st=$?
  trap - INT
  _nandakke_drain_input
  if (( flag || st == 130 )); then
    [[ -n $errfile ]] && _nandakke_remove_file "$errfile"
    NANDAKKE_AI_STATUS=cancelled
    zle -I
    print -r -- "nandakke: 中止しました"
    return 0
  fi
  if (( st != 0 )); then
    err=''
    if [[ -n $errfile && -s $errfile ]]; then
      err=$(<"$errfile")
    fi
    [[ -n $errfile ]] && _nandakke_remove_file "$errfile"
    nandakke_strip_control_chars "${err:-claude の実行に失敗しました (exit $st)}"
    nandakke_report_error "$reply[1]"
    NANDAKKE_AI_STATUS=error
    zle -I
    print -rl -- "${reply[@]}"
    return 0
  fi
  [[ -n $errfile ]] && _nandakke_remove_file "$errfile"
  if ! nandakke_claude_parse_json "$json"; then
    nandakke_report_error "${NANDAKKE_CLAUDE_ERROR:-claude の応答を解釈できませんでした}"
    NANDAKKE_AI_STATUS=error
    zle -I
    print -rl -- "${reply[@]}"
    return 0
  fi
  NANDAKKE_AI_RESULT=$NANDAKKE_CLAUDE_RESULT
  NANDAKKE_AI_STATUS=ok
  return 0
}
