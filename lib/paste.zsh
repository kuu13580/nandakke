typeset -ga _nandakke_pasted_comments

nandakke_paste_clear() {
  _nandakke_pasted_comments=()
}

nandakke_paste_record_text() {
  emulate -L zsh
  local text=$1 comment
  nandakke_lex_split_comment "$text" || return 0
  comment=$reply[2]
  nandakke_lex_trim_text "$comment"
  comment=$reply[1]
  [[ -n $comment ]] || return 0
  if (( ! ${_nandakke_pasted_comments[(Ie)$comment]} )); then
    _nandakke_pasted_comments+=("$comment")
  fi
}

nandakke_paste_comment_is_pasted() {
  emulate -L zsh
  local comment=$1
  nandakke_lex_trim_text "$comment"
  comment=$reply[1]
  [[ -n $comment ]] || return 1
  (( ${_nandakke_pasted_comments[(Ie)$comment]} ))
}

_nandakke_bracketed_paste() {
  emulate -L zsh
  local before_buf=$BUFFER before_cur=$CURSOR
  local after_buf before_len added prefix='' suffix='' inserted start end
  if (( ${+widgets[_nandakke_orig_bracketed_paste]} )); then
    zle _nandakke_orig_bracketed_paste -- "$@"
  else
    zle .bracketed-paste -- "$@"
  fi
  after_buf=$BUFFER
  before_len=${#before_buf}
  added=$(( ${#after_buf} - before_len ))
  (( added > 0 )) || return 0
  if (( before_cur > 0 )); then
    prefix=${before_buf[1,$before_cur]}
  fi
  if (( before_cur < before_len )); then
    suffix=${before_buf[$((before_cur + 1)),$before_len]}
  fi
  [[ $after_buf == "$prefix"*"$suffix" ]] || return 0
  start=$(( before_cur + 1 ))
  end=$(( before_cur + added ))
  inserted=${after_buf[$start,$end]}
  nandakke_paste_record_text "$inserted"
}

_nandakke_zle_line_init() {
  nandakke_paste_clear
}

_nandakke_zle_line_pre_redraw() {
  emulate -L zsh
  (( ${#_nandakke_pasted_comments} )) || return 0
  if ! nandakke_lex_split_comment "$BUFFER"; then
    nandakke_paste_clear
    return 0
  fi
  local comment=$reply[2]
  if ! nandakke_paste_comment_is_pasted "$comment"; then
    nandakke_paste_clear
  fi
}
