typeset -gA _nandakke_mask_labels=(
  password 'パスワード'
  token 'トークン'
  hash 'ハッシュ'
  random 'ランダムな値'
)
typeset -gA _nandakke_mask_option_types=(
  --password password
  --pass password
  --token token
  --api-key token
  --apikey token
  --secret token
  --client-secret token
  --access-token token
  --auth-token token
)
typeset -ga _nandakke_mask_secret_names=(
  secret password passwd token apikey
  api_key api-key access_key access-key private_key private-key
)
typeset -ga _nandakke_mask_assignment_password_names=(pass)
typeset -ga _nandakke_mask_assignment_token_names=(token secret key)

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
  _nandakke_mask_register "$pass" "$_nandakke_mask_labels[password]"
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
      _nandakke_mask_register "$value" "$_nandakke_mask_labels[token]"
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
    _nandakke_mask_register "$pass" "$_nandakke_mask_labels[password]"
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
  local raw=$1 q body endq name value lower type='' word marker
  _nandakke_mask_split_quote "$raw"
  q=$reply[1]
  body=$reply[2]
  endq=$reply[3]
  [[ $body =~ '^([A-Za-z_][A-Za-z0-9_]*)=(.*)$' ]] || return 1
  name=$match[1]
  value=$match[2]
  [[ -n $value ]] || return 1
  lower=${(L)name}
  for word in "${_nandakke_mask_assignment_password_names[@]}"; do
    if [[ $lower == *"$word"* ]]; then
      type=$_nandakke_mask_labels[password]
      break
    fi
  done
  if [[ -z $type ]]; then
    for word in "${_nandakke_mask_assignment_token_names[@]}"; do
      if [[ $lower == *"$word"* ]]; then
        type=$_nandakke_mask_labels[token]
        break
      fi
    done
  fi
  [[ -n $type ]] || return 1
  _nandakke_mask_wrap_value "$value" "$type"
  marker=$reply[1]
  body="${name}=${marker}"
  reply=("${q}${body}${endq}")
  return 0
}

_nandakke_mask_is_secret_name() {
  emulate -L zsh
  local lower=${(L)1} name
  for name in "${_nandakke_mask_secret_names[@]}"; do
    [[ $lower == *"$name"* ]] && return 0
  done
  return 1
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
      _nandakke_mask_register "$val" "$_nandakke_mask_labels[password]"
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
      type=$_nandakke_mask_labels[token]
      ;;
    *)
      if [[ $body =~ '^[0-9A-Fa-f]{40}$' ]]; then
        type=$_nandakke_mask_labels[hash]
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
  type=$_nandakke_mask_labels[random]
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
  local raw=$1 hash='#' body=${raw#\#} q body2 endq found marker rawtok
  local -a tokens starts ends newtok
  local -i n i vi
  nandakke_lex_split_spans "$body"
  tokens=("${_nandakke_lex_span_tokens[@]}")
  starts=("${_nandakke_lex_span_starts[@]}")
  ends=("${_nandakke_lex_span_ends[@]}")
  n=${#tokens}
  if (( n == 0 )); then
    reply=("$raw")
    return 0
  fi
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
  nandakke_lex_join_spans "$body" "$n" "${tokens[@]}" "${starts[@]}" "${ends[@]}" "${newtok[@]}"
  reply=("${hash}${reply[1]}")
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
