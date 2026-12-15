nandakke_render_lines() {
  emulate -L zsh
  local explanation=$1
  nandakke_strip_control_chars "$explanation"
  nandakke_trim_blank_edges "$reply[1]"
  reply=("$reply[1]")
  if (( ${#NANDAKKE_MAN_SOURCES} )); then
    reply+=("出所: ${(j: / :)NANDAKKE_MAN_SOURCES}")
  fi
  reply+=("トークン数: ${NANDAKKE_CLAUDE_TOKENS} (入力 ${NANDAKKE_CLAUDE_INPUT_TOKENS} / 出力 ${NANDAKKE_CLAUDE_OUTPUT_TOKENS})")
  if (( ${NANDAKKE_MASK_COUNT:-0} > 0 )); then
    reply+=("伏せて送った値: ${NANDAKKE_MASK_COUNT} 件")
  fi
}

nandakke_show_lines() {
  emulate -L zsh
  zle -I
  print -rl -- "$@"
}
