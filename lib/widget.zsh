nandakke-explain() {
  emulate -L zsh
  local buf=$BUFFER cursor=$CURSOR
  [[ -n ${buf//[[:space:]]/} ]] || return 0
  # 「# 希望」だけの行は解説するコマンドが無いので、空のコマンドを AI に送らない
  nandakke_lex_strip_comment_lines "$buf"
  if [[ -z ${reply[1]//[[:space:]]/} ]]; then
    nandakke_show_lines "nandakke: 解説するコマンドがありません (# の後の希望は Enter で生成できます)"
    return 0
  fi
  nandakke_man_gather "$buf"
  local expanded=$NANDAKKE_MAN_EXPANDED material=$NANDAKKE_MAN_MATERIAL
  local option=''
  nandakke_lex_option_at_cursor "$buf" "$cursor" && option=$reply[1]
  nandakke_build_explain_prompt "$buf" "$expanded" "$option"
  local ai_prompt=$reply[1]
  nandakke_ai_call_widget "$ai_prompt" "$material" "$NANDAKKE_SYSTEM_PROMPT" explain
  [[ $NANDAKKE_AI_STATUS == ok ]] || return 0
  nandakke_mask_restore "$NANDAKKE_AI_RESULT"
  local explanation=$reply[1]
  nandakke_render_lines "$explanation" "$buf" "$option"
  nandakke_show_lines "${reply[@]}"
  return 0
}

nandakke-man() {
  emulate -L zsh
  local buf=$BUFFER cursor=$CURSOR
  [[ -n ${buf//[[:space:]]/} ]] || return 0
  nandakke_lex_command_at_cursor "$buf" "$cursor" || return 0
  local rec=$reply[1] cmd sub='' label pattern='' opt
  if [[ $rec == *$'\t'* ]]; then
    cmd=${rec%%$'\t'*}
    sub=${rec#*$'\t'}
  else
    cmd=$rec
  fi
  label=$cmd
  [[ -n $sub ]] && label="$cmd $sub"
  if nandakke_man_option_at_cursor "$buf" "$cursor"; then
    opt=$reply[1]
    nandakke_man_option_search_pattern "$opt"
    pattern=$reply[1]
  fi
  nandakke_man_resolve "$cmd" "$sub"
  local src=$reply[1] name=$reply[2] text=$reply[3]
  case $src in
    # pager は代替画面で開くので、閉じたら入力行をその場で描き直す (zle -I だと入力行が2行残る)
    man)
      nandakke_man_open_page "$name" "$text" "$pattern"
      zle reset-prompt
      ;;
    --help)
      nandakke_man_open_text "$text" "$pattern"
      zle reset-prompt
      ;;
    *)
      zle -I
      print -r -- "nandakke: ${label} の man も --help も見つかりません"
      ;;
  esac
  return 0
}

nandakke-rewrite() {
  emulate -L zsh
  if nandakke_rewrite_enter_suppressed "$EPOCHREALTIME"; then
    return 0
  fi
  if [[ ${CONTEXT:-start} != start || -n ${PREBUFFER:-} ]]; then
    zle ${NANDAKKE_ENTER_FALLBACK:-accept-line}
    return 0
  fi
  if ! nandakke_rewrite_analyze "$BUFFER" || nandakke_rewrite_history_match "$BUFFER"; then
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
  nandakke_ai_call_widget "$ai_prompt" "$material" "$NANDAKKE_REWRITE_SYSTEM_PROMPT" rewrite
  [[ $NANDAKKE_AI_STATUS == ok ]] || return 0
  if ! nandakke_parse_rewrite_output "$NANDAKKE_AI_RESULT"; then
    nandakke_report_error "${NANDAKKE_REWRITE_ERROR:-AI の応答を解釈できませんでした}"
    nandakke_show_lines "${reply[@]}"
    return 0
  fi
  nandakke_mask_restore "$NANDAKKE_REWRITE_EXPLANATION"
  NANDAKKE_REWRITE_EXPLANATION=$reply[1]
  local restored_command='' leftover=0 render_kind=$NANDAKKE_REWRITE_KIND show_hint=1
  if [[ $NANDAKKE_REWRITE_KIND == command ]]; then
    nandakke_mask_restore "$NANDAKKE_REWRITE_OUTPUT_COMMAND"
    restored_command=$reply[1]
    if nandakke_mask_has_leftover "$restored_command"; then
      leftover=1
    else
      NANDAKKE_REWRITE_OUTPUT_COMMAND=$restored_command
    fi
  else
    show_hint=0
  fi
  if (( leftover )); then
    render_kind=blocked
    show_hint=0
  fi
  nandakke_render_rewrite_lines "$mode" "$command" "$NANDAKKE_REWRITE_OUTPUT_COMMAND" "$NANDAKKE_REWRITE_EXPLANATION" "$render_kind" "$show_hint"
  local -a lines=("${reply[@]}")
  if (( leftover )); then
    nandakke_report_error '伏せた値の目印を元に戻せないため、書き換えませんでした'
    lines+=("${reply[@]}")
    nandakke_show_lines "${lines[@]}"
    return 0
  fi
  nandakke_show_lines "${lines[@]}"
  if [[ $NANDAKKE_REWRITE_KIND == command ]]; then
    BUFFER=$NANDAKKE_REWRITE_OUTPUT_COMMAND
    CURSOR=${#BUFFER}
    nandakke_paste_clear
    nandakke_paste_record_text "$BUFFER"
    nandakke_rewrite_set_guard
  fi
  return 0
}
