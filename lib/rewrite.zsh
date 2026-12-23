typeset -g NANDAKKE_REWRITE_MODE=''
typeset -g NANDAKKE_REWRITE_COMMAND=''
typeset -g NANDAKKE_REWRITE_DESIRE=''
typeset -g NANDAKKE_REWRITE_KIND=''
typeset -g NANDAKKE_REWRITE_OUTPUT_COMMAND=''
typeset -g NANDAKKE_REWRITE_EXPLANATION=''
typeset -g NANDAKKE_REWRITE_ERROR=''
typeset -gF _nandakke_rewrite_guard_until=0

nandakke_rewrite_analyze() {
  emulate -L zsh
  local buf=$1 text prefix comment desire command
  NANDAKKE_REWRITE_MODE=''
  NANDAKKE_REWRITE_COMMAND=''
  NANDAKKE_REWRITE_DESIRE=''
  text=$buf
  while [[ $text == *$'\n' ]]; do
    text=${text%$'\n'}
  done
  [[ $text == *$'\n'* ]] && return 1
  [[ -n ${text//[[:space:]]/} ]] || return 1
  nandakke_lex_split_comment "$text" || return 1
  prefix=$reply[1]
  comment=$reply[2]
  desire=${comment#\#}
  nandakke_lex_trim_text "$desire"
  desire=$reply[1]
  [[ -n $desire ]] || return 1
  nandakke_paste_comment_is_pasted "$comment" && return 1
  nandakke_lex_trim_text "$prefix"
  command=$reply[1]
  if [[ -z $command ]]; then
    NANDAKKE_REWRITE_MODE=generate
  else
    NANDAKKE_REWRITE_MODE=rewrite
    NANDAKKE_REWRITE_COMMAND=$command
  fi
  NANDAKKE_REWRITE_DESIRE=$desire
  return 0
}

nandakke_parse_rewrite_output() {
  emulate -L zsh
  local raw=$1 text first cmd explanation marker
  local -a lines
  NANDAKKE_REWRITE_KIND=invalid
  NANDAKKE_REWRITE_OUTPUT_COMMAND=''
  NANDAKKE_REWRITE_EXPLANATION=''
  NANDAKKE_REWRITE_ERROR=''
  nandakke_strip_control_chars "$raw"
  nandakke_trim_blank_edges "$reply[1]"
  text=$reply[1]
  if [[ -z $text ]]; then
    NANDAKKE_REWRITE_ERROR='AI の応答が空です'
    return 1
  fi
  lines=("${(f)text}")
  nandakke_lex_trim_text "${lines[1]}"
  first=$reply[1]
  case $first in
    NANDAKKE_COMMAND)
      local -i i=2 n=${#lines} exp_i=0
      while (( i <= n )); do
        nandakke_lex_trim_text "${lines[i]}"
        if [[ $reply[1] == 'NANDAKKE_EXPLANATION' ]]; then
          exp_i=$i
          break
        fi
        (( i++ ))
      done
      if (( exp_i == 0 )); then
        NANDAKKE_REWRITE_ERROR='AI の応答に NANDAKKE_EXPLANATION がありません'
        return 1
      fi
      cmd=''
      if (( exp_i > 2 )); then
        cmd="${(F)lines[2,$((exp_i - 1))]}"
      fi
      explanation=''
      if (( exp_i < n )); then
        explanation="${(F)lines[$((exp_i + 1)),$n]}"
      fi
      nandakke_trim_blank_edges "$cmd"
      cmd=$reply[1]
      nandakke_trim_blank_edges "$explanation"
      explanation=$reply[1]
      if [[ -z $cmd ]]; then
        NANDAKKE_REWRITE_ERROR='AI の応答にコマンドがありません'
        return 1
      fi
      if [[ $cmd == *$'\n'* ]]; then
        NANDAKKE_REWRITE_ERROR='AI の応答のコマンドが複数行です'
        return 1
      fi
      if [[ -z $explanation ]]; then
        NANDAKKE_REWRITE_ERROR='AI の応答に解説がありません'
        return 1
      fi
      NANDAKKE_REWRITE_KIND=command
      NANDAKKE_REWRITE_OUTPUT_COMMAND=$cmd
      NANDAKKE_REWRITE_EXPLANATION=$explanation
      return 0
      ;;
    NANDAKKE_IMPOSSIBLE)
      explanation=''
      if (( ${#lines} > 1 )); then
        explanation="${(F)lines[2,-1]}"
      fi
      nandakke_trim_blank_edges "$explanation"
      explanation=$reply[1]
      if [[ -z $explanation ]]; then
        NANDAKKE_REWRITE_ERROR='AI の応答に理由がありません'
        return 1
      fi
      NANDAKKE_REWRITE_KIND=impossible
      NANDAKKE_REWRITE_EXPLANATION=$explanation
      return 0
      ;;
  esac
  NANDAKKE_REWRITE_ERROR='AI の応答を解釈できませんでした'
  return 1
}

nandakke_rewrite_enter_suppressed() {
  emulate -L zsh
  local now=$1
  (( _nandakke_rewrite_guard_until > 0 && now <= _nandakke_rewrite_guard_until ))
}

nandakke_rewrite_set_guard() {
  emulate -L zsh
  _nandakke_rewrite_guard_until=$(( EPOCHREALTIME + NANDAKKE_ENTER_SUPPRESS_SECONDS ))
}

nandakke_rewrite_history_match() {
  emulate -L zsh
  local line=$1 histno=${2:-0} histcmd=${3:-0}
  [[ -n ${line//[[:space:]]/} ]] || return 1
  (( ${+history} )) || return 1
  # 打ち直した行が過去の履歴と同じなだけなら書き換える。↑・Ctrl+R で戻した行だけを除く
  [[ $histno == <-> && $histcmd == <-> ]] || return 1
  (( histno > 0 && histno < histcmd )) || return 1
  [[ ${history[$histno]-} == "$line" ]]
}
