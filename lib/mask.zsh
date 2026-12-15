typeset -ga _nandakke_mask_values
typeset -ga _nandakke_mask_markers
typeset -gi NANDAKKE_MASK_COUNT=0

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

_nandakke_mask_userpass_raw() {
  emulate -L zsh
  local raw=$1 q body endq prefix pass marker
  _nandakke_mask_split_quote "$raw"
  q=$reply[1]
  body=$reply[2]
  endq=$reply[3]
  [[ $body == *:* ]] || return 1
  prefix=${body%%:*}
  pass=${body#*:}
  [[ -n $pass ]] || return 1
  _nandakke_mask_register "$pass" 'パスワード'
  marker=$reply[1]
  reply=("${q}${prefix}:${marker}${endq}")
  return 0
}

_nandakke_mask_auth_header() {
  emulate -L zsh
  local raw=$1 q body endq lower name rest lead value marker
  _nandakke_mask_split_quote "$raw"
  q=$reply[1]
  body=$reply[2]
  endq=$reply[3]
  lower=${(L)body}
  case $lower in
    authorization:*|proxy-authorization:*|x-api-key:*|x-auth-token:*|cookie:*)
      name=${body%%:*}
      rest=${body#*:}
      lead=${rest%%[![:space:]]*}
      value=${rest#$lead}
      [[ -n $value ]] || return 1
      _nandakke_mask_register "$value" 'トークン'
      marker=$reply[1]
      body="${name}:${lead}${marker}"
      reply=("${q}${body}${endq}")
      return 0
      ;;
  esac
  return 1
}

_nandakke_mask_url_credentials() {
  emulate -L zsh
  local raw=$1 q body endq prefix pass suffix marker user
  _nandakke_mask_split_quote "$raw"
  q=$reply[1]
  body=$reply[2]
  endq=$reply[3]
  if [[ $body =~ '^(.*://[^/@:[:space:]]+:)([^/@[:space:]]+)(@.*)$' ]]; then
    prefix=$match[1]
    pass=$match[2]
    suffix=$match[3]
    _nandakke_mask_register "$pass" 'パスワード'
    marker=$reply[1]
    reply=("${q}${prefix}${marker}${suffix}${endq}")
    return 0
  fi
  if [[ $body =~ '^(.*://)([^/@:[:space:]]+)(@.*)$' ]]; then
    prefix=$match[1]
    user=$match[2]
    suffix=$match[3]
    marker=''
    if _nandakke_mask_token_shape "$user"; then
      marker=$reply[1]
    elif _nandakke_mask_random_token "$user"; then
      marker=$reply[1]
    fi
    if [[ -n $marker ]]; then
      reply=("${q}${prefix}${marker}${suffix}${endq}")
      return 0
    fi
  fi
  return 1
}

_nandakke_mask_assignment_token() {
  emulate -L zsh
  local raw=$1 q body endq name value lower type marker
  _nandakke_mask_split_quote "$raw"
  q=$reply[1]
  body=$reply[2]
  endq=$reply[3]
  [[ $body =~ '^([A-Za-z_][A-Za-z0-9_]*)=(.*)$' ]] || return 1
  name=$match[1]
  value=$match[2]
  [[ -n $value ]] || return 1
  lower=${(L)name}
  if [[ $lower == *pass* ]]; then
    type='パスワード'
  elif [[ $lower == *token* || $lower == *secret* || $lower == *key* ]]; then
    type='トークン'
  else
    return 1
  fi
  _nandakke_mask_wrap_value "$value" "$type"
  marker=$reply[1]
  body="${name}=${marker}"
  reply=("${q}${body}${endq}")
  return 0
}

_nandakke_mask_is_secret_name() {
  emulate -L zsh
  local lower=${(L)1}
  [[ $lower == *(secret|password|passwd|token|apikey|api[_-]key|access[_-]key|private[_-]key)* ]]
}

# --from-literal=password=xxx や URL の ?api_key=xxx のように、語の途中にある name=value
_nandakke_mask_keyword_pair() {
  emulate -L zsh
  local raw=$1 q body endq rest out='' name val changed=0
  _nandakke_mask_split_quote "$raw"
  q=$reply[1]
  body=$reply[2]
  endq=$reply[3]
  rest=$body
  while [[ $rest =~ '([A-Za-z0-9_-]+)=([^&;=[:space:]]+)' ]]; do
    name=$match[1]
    val=$match[2]
    out+=${rest[1,$(( MBEGIN - 1 ))]}
    if _nandakke_mask_is_secret_name "$name" && [[ $val != '<伏せ'* ]]; then
      _nandakke_mask_register "$val" 'パスワード'
      out+="${name}=${reply[1]}"
      rest=${rest[$(( MEND + 1 )),-1]}
      changed=1
    else
      out+="${name}="
      rest=${rest[$(( MBEGIN + ${#name} + 1 )),-1]}
    fi
  done
  (( changed )) || return 1
  reply=("${q}${out}${rest}${endq}")
}

_nandakke_mask_token_shape() {
  emulate -L zsh
  local raw=$1 q body endq type marker
  _nandakke_mask_split_quote "$raw"
  q=$reply[1]
  body=$reply[2]
  endq=$reply[3]
  case $body in
    ghp_?*|gho_?*|ghu_?*|ghs_?*|github_pat_?*|AKIA?*|ASIA?*|sk-?*|eyJ?*|xoxb-?*|xoxp-?*|AIza?*|glpat-?*|sk_live_?*|sk_test_?*|npm_?*)
      type='トークン'
      ;;
    *)
      if [[ $body =~ '^[0-9A-Fa-f]{40}$' ]]; then
        type='ハッシュ'
      else
        return 1
      fi
      ;;
  esac
  _nandakke_mask_register "$body" "$type"
  marker=$reply[1]
  reply=("${q}${marker}${endq}")
  return 0
}

_nandakke_mask_random_token() {
  emulate -L zsh
  local raw=$1 q body endq type marker
  _nandakke_mask_split_quote "$raw"
  q=$reply[1]
  body=$reply[2]
  endq=$reply[3]
  (( ${#body} >= 16 )) || return 1
  [[ $body =~ '^[A-Za-z0-9_]+$' ]] || return 1
  [[ $body == *[[:upper:]]* && $body == *[[:lower:]]* && $body == *[[:digit:]]* ]] || return 1
  [[ $body == [vV][0-9]* ]] && return 1
  type='ランダムな値'
  _nandakke_mask_register "$body" "$type"
  marker=$reply[1]
  reply=("${q}${marker}${endq}")
  return 0
}

_nandakke_mask_password_command() {
  emulate -L zsh
  case $1 in
    mysql|mysqldump|mysqladmin|mariadb|mariadb-dump|mysqlsh|sshpass) return 0 ;;
  esac
  return 1
}

_nandakke_mask_separate_password_command() {
  [[ $1 == sshpass ]]
}

_nandakke_mask_next_is_value() {
  emulate -L zsh
  local tok=$1 next=$2
  (( next > 0 )) || return 1
  [[ -n $tok ]] || return 1
  [[ $tok == '#'* ]] && return 1
  _nandakke_lex_is_separator "$tok" && return 1
  _nandakke_lex_is_redirect "$tok" && return 1
  [[ $tok == --* ]] && return 1
  return 0
}

_nandakke_mask_comment_token() {
  emulate -L zsh
  local raw=$1 hash='#' body=${raw#\#} q body2 endq out='' cursor=1
  local rawtok found marker
  local -a tokens starts ends newtok
  local -i n i pos vi len=${#body}
  tokens=(${(Z+c+)body})
  n=${#tokens}
  if (( n == 0 )); then
    reply=("$raw")
    return 0
  fi
  pos=1
  for (( i=1; i<=n; i++ )); do
    _nandakke_lex_token_span "$body" "$pos" "${tokens[i]}"
    starts[i]=$reply[1]
    ends[i]=$reply[2]
    pos=$reply[3]
  done
  newtok=("${tokens[@]}")
  for (( i=1; i<=n; i++ )); do
    rawtok=${tokens[i]}
    found=0
    marker=''
    _nandakke_mask_split_quote "$rawtok"
    q=$reply[1]
    body2=$reply[2]
    endq=$reply[3]
    for (( vi=1; vi<=${#_nandakke_mask_values}; vi++ )); do
      if [[ ${_nandakke_mask_values[vi]} == "$body2" && -n $body2 ]]; then
        newtok[i]="${q}${_nandakke_mask_markers[vi]}${endq}"
        found=1
        break
      fi
    done
    (( found )) && continue
    if _nandakke_mask_keyword_pair "$rawtok"; then
      newtok[i]=$reply[1]
      continue
    fi
    if _nandakke_mask_token_shape "$rawtok"; then
      newtok[i]=$reply[1]
      continue
    fi
    if _nandakke_mask_random_token "$rawtok"; then
      newtok[i]=$reply[1]
      continue
    fi
  done
  for (( i=1; i<=n; i++ )); do
    if (( starts[i] > cursor )); then
      out+=${body[$cursor,$(( starts[i] - 1 ))]}
    fi
    if [[ ${newtok[i]} == "${tokens[i]}" ]]; then
      out+=${body[$starts[i],$ends[i]]}
    else
      out+=${newtok[i]}
    fi
    cursor=$(( ends[i] + 1 ))
  done
  if (( cursor <= len )); then
    out+=${body[$cursor,-1]}
  fi
  reply=("${hash}${out}")
}

_nandakke_mask_nested_token() {
  emulate -L zsh
  local raw=$1 q body endq
  _nandakke_mask_split_quote "$raw"
  q=$reply[1]
  body=$reply[2]
  endq=$reply[3]
  if [[ -n $q ]]; then
    nandakke_mask_text "$body"
    reply=("${q}${reply[1]}${endq}")
    return 0
  fi
  local out='' seg_start=1 i=1 ch inner len=${#raw}
  local -i changed=0 depth j inner_start inner_end
  while (( i <= len )); do
    ch=${raw[i]}
    if [[ $ch == '$' && ${raw[i+1]} == '(' && ${raw[i+2]} != '(' ]]; then
      depth=1
      j=$(( i + 2 ))
      while (( j <= len && depth > 0 )); do
        ch=${raw[j]}
        if [[ $ch == '(' ]]; then
          (( depth++ ))
        elif [[ $ch == ')' ]]; then
          (( depth-- ))
        fi
        (( j++ ))
      done
      if (( depth == 0 )); then
        out+=${raw[$seg_start,$(( i - 1 ))]}
        inner_start=$(( i + 2 ))
        inner_end=$(( j - 2 ))
        inner=${raw[$inner_start,$inner_end]}
        nandakke_mask_text "$inner"
        out+="\$(${reply[1]})"
        i=$j
        seg_start=$j
        changed=1
        continue
      fi
    elif [[ $ch == '`' ]]; then
      j=$(( i + 1 ))
      while (( j <= len )) && [[ ${raw[j]} != '`' ]]; do
        (( j++ ))
      done
      if (( j <= len )); then
        out+=${raw[$seg_start,$(( i - 1 ))]}
        inner=${raw[$(( i + 1 )),$(( j - 1 ))]}
        nandakke_mask_text "$inner"
        out+="\`${reply[1]}\`"
        i=$(( j + 1 ))
        seg_start=$i
        changed=1
        continue
      fi
    fi
    (( i++ ))
  done
  if (( changed )); then
    out+=${raw[$seg_start,$len]}
    reply=("$out")
  else
    reply=("$raw")
  fi
}

nandakke_mask_text() {
  emulate -L zsh
  local text=$1
  local -a tokens starts ends newtok skip rest_tokens
  local -i n i pos prefix_remaining=0
  local raw q body endq lower name val opt_type current_cmd at_cmd=1 skip_redirect=0 header_skip=0
  local unq q2 body2 endq2
  tokens=(${(Z+c+)text})
  n=${#tokens}
  if (( n == 0 )); then
    reply=("$text")
    return 0
  fi
  pos=1
  for (( i=1; i<=n; i++ )); do
    _nandakke_lex_token_span "$text" "$pos" "${tokens[i]}"
    starts[i]=$reply[1]
    ends[i]=$reply[2]
    pos=$reply[3]
  done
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
      if _nandakke_lex_is_assignment "$unq"; then
        :
      elif _nandakke_lex_is_header_keyword "$unq"; then
        header_skip=1
        at_cmd=0
      elif _nandakke_lex_is_reserved_word "$unq"; then
        :
      elif _nandakke_lex_is_wrapper "$unq"; then
        if (( i < n )); then
          rest_tokens=("${(@)tokens[$((i+1)),$n]}")
          _nandakke_lex_wrapper_args "$unq" "${rest_tokens[@]}"
          prefix_remaining=$reply[1]
        else
          prefix_remaining=0
        fi
      else
        current_cmd=${unq:t}
        at_cmd=0
      fi
    fi
    if [[ $current_cmd == docker && $body == login ]]; then
      current_cmd='docker login'
    fi

    lower=${(L)body}
    opt_type=''
    case $lower in
      --password|--pass) opt_type='パスワード' ;;
      --token|--api-key|--apikey|--secret|--client-secret|--access-token|--auth-token) opt_type='トークン' ;;
    esac
    if [[ -n $opt_type ]]; then
      if _nandakke_mask_next_is_value "${tokens[i+1]:-}" $(( i + 1 )); then
        _nandakke_mask_wrap_value "${tokens[i+1]}" "$opt_type"
        newtok[i+1]=$reply[1]
        skip[i+1]=1
      fi
      continue
    fi
    case $lower in
      --password=*|--pass=*) opt_type='パスワード' ;;
      --token=*|--api-key=*|--apikey=*|--secret=*|--client-secret=*|--access-token=*|--auth-token=*) opt_type='トークン' ;;
    esac
    if [[ -n $opt_type ]]; then
      name=${body%%=*}
      val=${body#*=}
      if [[ -n $val ]]; then
        _nandakke_mask_wrap_value "$val" "$opt_type"
        newtok[i]="${q}${name}=${reply[1]}${endq}"
      fi
      continue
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
        _nandakke_mask_wrap_value "${tokens[i+1]}" 'パスワード'
        newtok[i+1]=$reply[1]
        skip[i+1]=1
      fi
      continue
    fi
    if [[ $current_cmd == redis-cli ]]; then
      if [[ $body == '-a' ]]; then
        if _nandakke_mask_next_is_value "${tokens[i+1]:-}" $(( i + 1 )); then
          _nandakke_mask_wrap_value "${tokens[i+1]}" 'パスワード'
          newtok[i+1]=$reply[1]
          skip[i+1]=1
        fi
        continue
      elif [[ $body == -a?* && $body != --* ]]; then
        val=${body#-a}
        _nandakke_mask_wrap_value "$val" 'パスワード'
        newtok[i]="${q}-a${reply[1]}${endq}"
        continue
      fi
    fi
    if _nandakke_mask_password_command "$current_cmd"; then
      if [[ $body == '-p' ]]; then
        if _nandakke_mask_separate_password_command "$current_cmd" && _nandakke_mask_next_is_value "${tokens[i+1]:-}" $(( i + 1 )); then
          _nandakke_mask_wrap_value "${tokens[i+1]}" 'パスワード'
          newtok[i+1]=$reply[1]
          skip[i+1]=1
        fi
        continue
      elif [[ $body == -p?* && $body != --* ]]; then
        val=${body#-p}
        _nandakke_mask_wrap_value "$val" 'パスワード'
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
    if (( i > 1 )) && [[ ${(Q)tokens[i-1]} == [A-Za-z0-9]*[_-]* &&$body != -* && -n $body ]] \
      && _nandakke_mask_is_secret_name "${(Q)tokens[i-1]}"; then
      _nandakke_mask_wrap_value "$raw" 'トークン'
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

  local out='' cursor=1 vi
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

  for (( i=1; i<=n; i++ )); do
    if (( starts[i] > cursor )); then
      out+=${text[$cursor,$(( starts[i] - 1 ))]}
    fi
    if [[ ${newtok[i]} == "${tokens[i]}" ]]; then
      out+=${text[$starts[i],$ends[i]]}
    else
      out+=${newtok[i]}
    fi
    cursor=$(( ends[i] + 1 ))
  done
  if (( cursor <= ${#text} )); then
    out+=${text[$cursor,-1]}
  fi
  reply=("$out")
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
  local text=$1 q body endq value marker out='' cursor=1
  local -a tokens starts ends newtok
  local -i n i pos vi
  tokens=(${(Z+c+)text})
  n=${#tokens}
  if (( n == 0 )); then
    reply=("$text")
    return 0
  fi
  pos=1
  for (( i=1; i<=n; i++ )); do
    _nandakke_lex_token_span "$text" "$pos" "${tokens[i]}"
    starts[i]=$reply[1]
    ends[i]=$reply[2]
    pos=$reply[3]
  done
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
  for (( i=1; i<=n; i++ )); do
    if (( starts[i] > cursor )); then
      out+=${text[$cursor,$(( starts[i] - 1 ))]}
    fi
    if [[ ${newtok[i]} == "${tokens[i]}" ]]; then
      out+=${text[$starts[i],$ends[i]]}
    else
      out+=${newtok[i]}
    fi
    cursor=$(( ends[i] + 1 ))
  done
  if (( cursor <= ${#text} )); then
    out+=${text[$cursor,-1]}
  fi
  reply=("$out")
}

nandakke_mask_has_leftover() {
  [[ $1 == *'<伏せ'* || $1 == *伏せ[0-9]*:* ]]
}
