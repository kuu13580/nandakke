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

nandakke-explain() {
  emulate -L zsh
  local buf=$BUFFER cursor=$CURSOR
  [[ -n ${buf//[[:space:]]/} ]] || return 0
  nandakke_man_gather "$buf"
  local expanded=$NANDAKKE_MAN_EXPANDED material=$NANDAKKE_MAN_MATERIAL
  local option=''
  nandakke_lex_option_at_cursor "$buf" "$cursor" && option=$reply[1]
  nandakke_build_explain_prompt "$buf" "$expanded" "$option"
  local ai_prompt=$reply[1]
  local errfile json err st flag=0
  errfile="${TMPDIR:-/tmp}/nandakke.$$.$RANDOM"
  (: >| "$errfile") 2>/dev/null || errfile=''
  trap 'flag=1' INT
  if [[ -n $errfile ]]; then
    json=$(nandakke_claude_call "$ai_prompt" "$material" 2>"$errfile")
  else
    json=$(nandakke_claude_call "$ai_prompt" "$material")
  fi
  st=$?
  trap - INT
  _nandakke_drain_input
  if (( flag || st == 130 )); then
    [[ -n $errfile ]] && _nandakke_remove_file "$errfile"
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
    zle -I
    print -rl -- "${reply[@]}"
    return 0
  fi
  [[ -n $errfile ]] && _nandakke_remove_file "$errfile"
  if ! nandakke_claude_parse_json "$json"; then
    nandakke_report_error "${NANDAKKE_CLAUDE_ERROR:-claude の応答を解釈できませんでした}"
    zle -I
    print -rl -- "${reply[@]}"
    return 0
  fi
  nandakke_render_lines "$NANDAKKE_CLAUDE_RESULT"
  zle -I
  print -rl -- "${reply[@]}"
  return 0
}
