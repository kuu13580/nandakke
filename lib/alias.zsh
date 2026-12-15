typeset -ga _nandakke_alias_out
typeset -gi _nandakke_alias_at_cmd _nandakke_alias_skip_next _nandakke_alias_prefix_args
typeset -gA _nandakke_alias_stack

_nandakke_alias_walk() {
  local tok unq val
  local -a exp
  while (( $# )); do
    tok=$1
    shift
    if (( _nandakke_alias_skip_next )); then
      _nandakke_alias_out+=("$tok")
      _nandakke_alias_skip_next=0
      continue
    fi
    if nandakke_lex_is_comment_token "$tok"; then
      _nandakke_alias_out+=("$tok")
      _nandakke_alias_at_cmd=0
      _nandakke_alias_prefix_args=0
      continue
    fi
    if _nandakke_lex_is_separator "$tok"; then
      _nandakke_alias_out+=("$tok")
      _nandakke_alias_at_cmd=1
      _nandakke_alias_skip_next=0
      _nandakke_alias_prefix_args=0
      continue
    fi
    if _nandakke_lex_is_redirect "$tok"; then
      _nandakke_alias_out+=("$tok")
      _nandakke_alias_skip_next=1
      continue
    fi
    unq=${(Q)tok}
    if [[ $unq == "$tok" ]] && (( ${+galiases[$tok]} )) && [[ -z ${_nandakke_alias_stack[g:$tok]-} ]]; then
      _nandakke_alias_stack[g:$tok]=1
      val=${galiases[$tok]}
      exp=(${(Z+C+)val})
      _nandakke_alias_walk "${exp[@]}"
      unset "_nandakke_alias_stack[g:$tok]"
      continue
    fi
    if (( _nandakke_alias_at_cmd )); then
      if (( _nandakke_alias_prefix_args > 0 )); then
        _nandakke_alias_out+=("$tok")
        (( _nandakke_alias_prefix_args-- ))
        continue
      fi
      _nandakke_lex_command_prefix_kind "$unq"
      case $reply[1] in
        assignment)
          if [[ $unq == "$tok" ]]; then
            _nandakke_alias_out+=("$tok")
            continue
          fi
          ;;
        reserved)
          _nandakke_alias_out+=("$tok")
          continue
          ;;
        header)
          _nandakke_alias_out+=("$tok")
          _nandakke_alias_at_cmd=0
          continue
          ;;
        wrapper)
          _nandakke_lex_wrapper_args "$unq" "$@"
          _nandakke_alias_prefix_args=$reply[1]
          _nandakke_alias_out+=("$tok")
          continue
          ;;
      esac
      if [[ $unq == "$tok" ]] && (( ${+aliases[$tok]} )) && [[ -z ${_nandakke_alias_stack[a:$tok]-} ]]; then
        _nandakke_alias_stack[a:$tok]=1
        val=${aliases[$tok]}
        exp=(${(Z+C+)val})
        _nandakke_alias_walk "${exp[@]}"
        unset "_nandakke_alias_stack[a:$tok]"
        continue
      fi
      _nandakke_alias_out+=("$tok")
      _nandakke_alias_at_cmd=0
      continue
    fi
    _nandakke_alias_out+=("$tok")
  done
}

nandakke_alias_expand_tokens() {
  emulate -L zsh
  _nandakke_alias_out=()
  _nandakke_alias_at_cmd=1
  _nandakke_alias_skip_next=0
  _nandakke_alias_prefix_args=0
  _nandakke_alias_stack=()
  _nandakke_alias_walk "$@"
  reply=("${_nandakke_alias_out[@]}")
}

nandakke_alias_expand_buffer() {
  emulate -L zsh
  local -a tokens
  tokens=(${(Z+c+)${1}})
  nandakke_alias_expand_tokens "${tokens[@]}"
}
