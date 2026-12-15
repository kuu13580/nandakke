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
  nandakke_ai_call_widget "$ai_prompt" "$material" "$NANDAKKE_SYSTEM_PROMPT"
  [[ $NANDAKKE_AI_STATUS == ok ]] || return 0
  nandakke_render_lines "$NANDAKKE_AI_RESULT"
  zle -I
  print -rl -- "${reply[@]}"
  return 0
}

nandakke-rewrite() {
  emulate -L zsh
  _nandakke_now_seconds
  if nandakke_rewrite_enter_suppressed "$reply[1]"; then
    return 0
  fi
  if ! nandakke_rewrite_analyze "$BUFFER"; then
    zle ${NANDAKKE_ENTER_FALLBACK:-accept-line}
    return 0
  fi
  local mode=$NANDAKKE_REWRITE_MODE command=$NANDAKKE_REWRITE_COMMAND desire=$NANDAKKE_REWRITE_DESIRE
  local expanded='' material=''
  if [[ $mode == rewrite ]]; then
    nandakke_man_gather "$command"
    expanded=$NANDAKKE_MAN_EXPANDED
    material=$NANDAKKE_MAN_MATERIAL
  else
    nandakke_man_clear
  fi
  nandakke_build_rewrite_prompt "$mode" "$command" "$expanded" "$desire"
  local ai_prompt=$reply[1]
  nandakke_ai_call_widget "$ai_prompt" "$material" "$NANDAKKE_REWRITE_SYSTEM_PROMPT"
  [[ $NANDAKKE_AI_STATUS == ok ]] || return 0
  if ! nandakke_parse_rewrite_output "$NANDAKKE_AI_RESULT"; then
    nandakke_report_error "${NANDAKKE_REWRITE_ERROR:-AI の応答を解釈できませんでした}"
    zle -I
    print -rl -- "${reply[@]}"
    return 0
  fi
  nandakke_render_lines "$NANDAKKE_REWRITE_EXPLANATION"
  local -a lines=("${reply[@]}")
  zle -I
  print -rl -- "${lines[@]}"
  if [[ $NANDAKKE_REWRITE_KIND == command ]]; then
    BUFFER=$NANDAKKE_REWRITE_OUTPUT_COMMAND
    CURSOR=${#BUFFER}
    nandakke_paste_clear
    nandakke_paste_record_text "$BUFFER"
    nandakke_rewrite_set_guard
  fi
  return 0
}
