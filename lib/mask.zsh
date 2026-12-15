typeset -ga _nandakke_mask_values
typeset -ga _nandakke_mask_markers
typeset -gi NANDAKKE_MASK_COUNT=0

typeset -g NANDAKKE_MASK_PROMPT_NOTE=" <伏せ1:${_nandakke_mask_labels[password]}> のような目印は、秘密の値を伏せたものです。目印は書き換えずそのまま使い、目印の値の役割 (例: ${_nandakke_mask_labels[password]}として渡す) を解説に書いてください。目印を指すときは目印をそのまま書き、「伏せ1の値」のように番号だけで指さないでください。"

nandakke_mask_begin() {
  emulate -L zsh
  _nandakke_mask_values=()
  _nandakke_mask_markers=()
  NANDAKKE_MASK_COUNT=0
}

_nandakke_mask_register() {
  emulate -L zsh
  local value=$1 type=$2 marker i
  for (( i=1; i<=${#_nandakke_mask_values}; i++ )); do
    if [[ ${_nandakke_mask_values[i]} == "$value" ]]; then
      reply=("${_nandakke_mask_markers[i]}")
      return 0
    fi
  done
  NANDAKKE_MASK_COUNT=$(( NANDAKKE_MASK_COUNT + 1 ))
  marker="<伏せ${NANDAKKE_MASK_COUNT}:${type}>"
  _nandakke_mask_values+=("$value")
  _nandakke_mask_markers+=("$marker")
  reply=("$marker")
}

_nandakke_mask_split_quote() {
  emulate -L zsh
  local raw=$1 len=${#1}
  local q='' endq='' body=$raw
  if (( len >= 1 )); then
    q=${raw[1]}
    if [[ $q == '"' || $q == "'" ]]; then
      if (( len >= 2 )) && [[ ${raw[$len]} == "$q" ]]; then
        endq=$q
        if (( len == 2 )); then
          body=''
        else
          body=${raw[2,$(( len - 1 ))]}
        fi
      else
        if (( len == 1 )); then
          body=''
        else
          body=${raw[2,$len]}
        fi
      fi
    else
      q=''
    fi
  fi
  reply=("$q" "$body" "$endq")
}

_nandakke_mask_wrap_value() {
  emulate -L zsh
  local raw=$1 type=$2 q body endq marker
  _nandakke_mask_split_quote "$raw"
  q=$reply[1]
  body=$reply[2]
  endq=$reply[3]
  if [[ -z $body ]]; then
    reply=("$raw")
    return 0
  fi
  _nandakke_mask_register "$body" "$type"
  marker=$reply[1]
  reply=("${q}${marker}${endq}")
}

nandakke_mask_text() {
  emulate -L zsh
  local text=$1
  local -a tokens starts ends newtok skip rest_tokens
  local -i n i prefix_remaining=0
  local raw q body endq lower name val opt_type current_cmd at_cmd=1 skip_redirect=0 header_skip=0
  local unq q2 body2 endq2
  local vi
  nandakke_lex_split_spans "$text"
  tokens=("${_nandakke_lex_span_tokens[@]}")
  starts=("${_nandakke_lex_span_starts[@]}")
  ends=("${_nandakke_lex_span_ends[@]}")
  n=${#tokens}
  if (( n == 0 )); then
    reply=("$text")
    return 0
  fi
  newtok=("${tokens[@]}")
  current_cmd=''
  for (( i=1; i<=n; i++ )); do
    (( skip[i] )) && continue
    raw=${tokens[i]}
    if _nandakke_lex_is_separator "$raw"; then
      at_cmd=1
      current_cmd=''
      skip_redirect=0
      header_skip=0
      prefix_remaining=0
      continue
    fi
    if _nandakke_lex_is_redirect "$raw"; then
      skip_redirect=1
      continue
    fi
    if (( skip_redirect )); then
      skip_redirect=0
      continue
    fi
    if nandakke_lex_is_comment_token "$raw"; then
      _nandakke_mask_comment_token "$raw"
      newtok[i]=$reply[1]
      continue
    fi
    _nandakke_mask_split_quote "$raw"
    q=$reply[1]
    body=$reply[2]
    endq=$reply[3]
    if (( prefix_remaining > 0 )); then
      (( prefix_remaining-- ))
    elif (( ! header_skip )) && (( at_cmd )); then
      unq=${(Q)raw}
      _nandakke_lex_command_prefix_kind "$unq"
      case $reply[1] in
        assignment|reserved)
          ;;
        header)
          header_skip=1
          at_cmd=0
          ;;
        wrapper)
          if (( i < n )); then
            rest_tokens=("${(@)tokens[$((i+1)),$n]}")
            _nandakke_lex_wrapper_args "$unq" "${rest_tokens[@]}"
            prefix_remaining=$reply[1]
          else
            prefix_remaining=0
          fi
          ;;
        *)
          current_cmd=${unq:t}
          at_cmd=0
          ;;
      esac
    fi
    if [[ $current_cmd == docker && $body == login ]]; then
      current_cmd='docker login'
    fi

    lower=${(L)body}
    opt_type=''
    if (( ${+_nandakke_mask_option_types[$lower]} )); then
      opt_type=$_nandakke_mask_labels[${_nandakke_mask_option_types[$lower]}]
    fi
    if [[ -n $opt_type ]]; then
      if _nandakke_mask_next_is_value "${tokens[i+1]:-}" $(( i + 1 )); then
        _nandakke_mask_wrap_value "${tokens[i+1]}" "$opt_type"
        newtok[i+1]=$reply[1]
        skip[i+1]=1
      fi
      continue
    fi
    if [[ $body == *=* ]]; then
      name=${body%%=*}
      lower=${(L)name}
      if (( ${+_nandakke_mask_option_types[$lower]} )); then
        opt_type=$_nandakke_mask_labels[${_nandakke_mask_option_types[$lower]}]
        val=${body#*=}
        if [[ -n $val ]]; then
          _nandakke_mask_wrap_value "$val" "$opt_type"
          newtok[i]="${q}${name}=${reply[1]}${endq}"
        fi
        continue
      fi
    fi

    if [[ $body == '-u' || $body == '--user' ]]; then
      if _nandakke_mask_next_is_value "${tokens[i+1]:-}" $(( i + 1 )) && (( ! ${skip[i+1]:-0} )); then
        _nandakke_mask_userpass_raw "${tokens[i+1]}"
        if (( $? == 0 )); then
          newtok[i+1]=$reply[1]
        fi
        skip[i+1]=1
      fi
      continue
    fi
    if [[ $body == -u?* && $body != --* ]] || [[ $body == --user=* ]]; then
      if _nandakke_mask_userpass_raw "$raw"; then
        newtok[i]=$reply[1]
      fi
      continue
    fi

    if [[ $current_cmd == 'docker login' && $body == '-p' ]]; then
      if _nandakke_mask_next_is_value "${tokens[i+1]:-}" $(( i + 1 )); then
        _nandakke_mask_wrap_value "${tokens[i+1]}" "$_nandakke_mask_labels[password]"
        newtok[i+1]=$reply[1]
        skip[i+1]=1
      fi
      continue
    fi
    if [[ $current_cmd == redis-cli ]]; then
      if [[ $body == '-a' ]]; then
        if _nandakke_mask_next_is_value "${tokens[i+1]:-}" $(( i + 1 )); then
          _nandakke_mask_wrap_value "${tokens[i+1]}" "$_nandakke_mask_labels[password]"
          newtok[i+1]=$reply[1]
          skip[i+1]=1
        fi
        continue
      elif [[ $body == -a?* && $body != --* ]]; then
        val=${body#-a}
        _nandakke_mask_wrap_value "$val" "$_nandakke_mask_labels[password]"
        newtok[i]="${q}-a${reply[1]}${endq}"
        continue
      fi
    fi
    if _nandakke_mask_password_command "$current_cmd"; then
      if [[ $body == '-p' ]]; then
        if _nandakke_mask_separate_password_command "$current_cmd" && _nandakke_mask_next_is_value "${tokens[i+1]:-}" $(( i + 1 )); then
          _nandakke_mask_wrap_value "${tokens[i+1]}" "$_nandakke_mask_labels[password]"
          newtok[i+1]=$reply[1]
          skip[i+1]=1
        fi
        continue
      elif [[ $body == -p?* && $body != --* ]]; then
        val=${body#-p}
        _nandakke_mask_wrap_value "$val" "$_nandakke_mask_labels[password]"
        newtok[i]="${q}-p${reply[1]}${endq}"
        continue
      fi
    fi

    if _nandakke_mask_auth_header "$raw"; then
      newtok[i]=$reply[1]
      continue
    fi
    if _nandakke_mask_url_credentials "$raw"; then
      newtok[i]=$reply[1]
      continue
    fi
    if _nandakke_mask_assignment_token "$raw"; then
      newtok[i]=$reply[1]
      continue
    fi
    if _nandakke_mask_keyword_pair "$raw"; then
      newtok[i]=$reply[1]
      continue
    fi
    # aws configure set aws_secret_access_key xxx のように、区切りを含む秘密の名前の直後に置かれた値
    # 直前の語が伏せた値そのもの (ghp_...Token... など) のときは名前とみなさない
    if (( i > 1 )) && [[ ${newtok[i-1]} == "${tokens[i-1]}" && ${(Q)tokens[i-1]} == [A-Za-z0-9]*[_-]* && $body != -* && -n $body ]] \
      && _nandakke_mask_is_secret_name "${(Q)tokens[i-1]}"; then
      _nandakke_mask_wrap_value "$raw" "$_nandakke_mask_labels[token]"
      newtok[i]=$reply[1]
      continue
    fi
    if _nandakke_mask_token_shape "$raw"; then
      newtok[i]=$reply[1]
      continue
    fi
    if _nandakke_mask_random_token "$raw"; then
      newtok[i]=$reply[1]
      continue
    fi
    if _nandakke_mask_nested_token "$raw"; then
      if [[ $reply[1] != "$raw" ]]; then
        newtok[i]=$reply[1]
      fi
      continue
    fi
  done

  for (( i=1; i<=n; i++ )); do
    if [[ ${newtok[i]} == "${tokens[i]}" && -n ${tokens[i]} ]]; then
      _nandakke_mask_split_quote "${tokens[i]}"
      q2=$reply[1]
      body2=$reply[2]
      endq2=$reply[3]
      for (( vi=1; vi<=${#_nandakke_mask_values}; vi++ )); do
        if [[ -n $body2 && ${_nandakke_mask_values[vi]} == "$body2" ]]; then
          newtok[i]="${q2}${_nandakke_mask_markers[vi]}${endq2}"
          break
        fi
      done
      if [[ ${newtok[i]} == "${tokens[i]}" && ${tokens[i]} == *[\"\'\`\$]* ]]; then
        _nandakke_mask_nested_token "${tokens[i]}"
        if [[ $reply[1] != "${tokens[i]}" ]]; then
          newtok[i]=$reply[1]
        fi
      fi
    fi
  done

  nandakke_lex_join_spans "$text" "$n" "${tokens[@]}" "${starts[@]}" "${ends[@]}" "${newtok[@]}"
}

nandakke_mask_restore() {
  emulate -L zsh
  local text=$1 marker value
  local -i i
  for (( i=1; i<=${#_nandakke_mask_markers}; i++ )); do
    marker=${_nandakke_mask_markers[i]}
    value=${_nandakke_mask_values[i]}
    [[ $text == *"$marker"* ]] || continue
    text=${text//$marker/$value}
  done
  reply=("$text")
}

nandakke_mask_apply_known() {
  emulate -L zsh
  local text=$1 q body endq value marker
  local -a tokens starts ends newtok
  local -i n i vi
  nandakke_lex_split_spans "$text"
  tokens=("${_nandakke_lex_span_tokens[@]}")
  starts=("${_nandakke_lex_span_starts[@]}")
  ends=("${_nandakke_lex_span_ends[@]}")
  n=${#tokens}
  if (( n == 0 )); then
    reply=("$text")
    return 0
  fi
  newtok=("${tokens[@]}")
  for (( i=1; i<=n; i++ )); do
    _nandakke_mask_split_quote "${tokens[i]}"
    q=$reply[1]
    body=$reply[2]
    endq=$reply[3]
    for (( vi=1; vi<=${#_nandakke_mask_values}; vi++ )); do
      value=${_nandakke_mask_values[vi]}
      marker=${_nandakke_mask_markers[vi]}
      if [[ -n $body && $body == "$value" ]]; then
        newtok[i]="${q}${marker}${endq}"
        break
      elif [[ $body == -p?* && $body != --* && ${body#-p} == "$value" ]]; then
        newtok[i]="${q}-p${marker}${endq}"
        break
      elif [[ $body == -u?* && $body != --* && ${body#-u} == "$value" ]]; then
        newtok[i]="${q}-u${marker}${endq}"
        break
      fi
    done
  done
  nandakke_lex_join_spans "$text" "$n" "${tokens[@]}" "${starts[@]}" "${ends[@]}" "${newtok[@]}"
}

nandakke_mask_has_leftover() {
  [[ $1 == *'<伏せ'* || $1 == *伏せ[0-9]*:* ]]
}
