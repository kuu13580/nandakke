nandakke_man_is_packaged_path() {
  emulate -L zsh
  local file_path=$1 dir allowed
  [[ -n $file_path && $file_path == /* ]] || return 1
  dir=${file_path:h}
  for allowed in "${NANDAKKE_PACKAGED_DIRS[@]}"; do
    [[ $dir == "${allowed%/}" ]] && return 0
  done
  return 1
}

nandakke_man_target() {
  emulate -L zsh
  local cmd=$1
  [[ -n $cmd && $cmd != -* ]] || return 1
  if [[ $cmd == */* ]]; then
    if [[ $cmd == /* ]] && nandakke_man_is_packaged_path "$cmd"; then
      cmd=${cmd:t}
    else
      return 1
    fi
  fi
  reply=("$cmd")
}

_nandakke_man_strip_overstrike() {
  emulate -L zsh
  local s=$1 out='' ch next i=1 len=${#1}
  while (( i <= len )); do
    ch=${s[i]}
    if [[ $ch == $'\b' ]]; then
      next=${s[i+1]}
      if [[ -n $next ]]; then
        if [[ $out == *"$next" && ${out[-1]} == "$next" ]]; then
          :
        elif [[ ${out[-1]} == '_' ]]; then
          out=${out%?}${next}
        else
          out+=$next
        fi
        (( i += 2 ))
        continue
      fi
      (( i++ ))
      continue
    fi
    out+=$ch
    (( i++ ))
  done
  reply=("$out")
}

nandakke_man_command_path() {
  emulate -L zsh
  local cmd_path
  cmd_path=$(whence -p -- "$1" 2>/dev/null) || return 1
  [[ -n $cmd_path ]] || return 1
  reply=("$cmd_path")
}

nandakke_man_get_page() {
  emulate -L zsh
  local name=$1 page
  [[ -n $name && $name != -* ]] || return 1
  page=$(unset MAN_KEEP_FORMATTING; man "$name" 2>/dev/null) || return 1
  _nandakke_man_strip_overstrike "$page"
  page=$reply[1]
  [[ -n $page ]] || return 1
  reply=("$page")
}

nandakke_man_get_help() {
  emulate -L zsh
  local cmd=$1 orig=${2:-} cmd_path out
  nandakke_man_target "$cmd" || return 1
  cmd=$reply[1]
  if [[ -n $orig && $orig == /* ]] && nandakke_man_is_packaged_path "$orig"; then
    [[ -f $orig && -x $orig ]] || return 1
    cmd_path=$orig
  else
    nandakke_man_command_path "$cmd" || return 1
    cmd_path=$reply[1]
    nandakke_man_is_packaged_path "$cmd_path" || return 1
  fi
  # ZLE の中で動くため、標準入力を読むコマンドや止まるコマンドで端末を奪われないようにする
  if (( ${+commands[timeout]} )); then
    out=$(timeout 3 "$cmd_path" --help </dev/null 2>/dev/null)
  else
    out=$("$cmd_path" --help </dev/null 2>/dev/null)
  fi
  [[ -n $out ]] || return 1
  reply=("$out")
}

nandakke_man_resolve() {
  emulate -L zsh
  local raw_cmd=$1 cmd=$1 sub=${2:-} page
  if ! nandakke_man_target "$cmd"; then
    reply=('AI だけ' '' '')
    return 0
  fi
  cmd=$reply[1]
  if [[ -n $sub ]] && nandakke_man_get_page "${cmd}-${sub}"; then
    page=$reply[1]
    reply=(man "${cmd}-${sub}" "$page")
    return 0
  fi
  if nandakke_man_get_page "$cmd"; then
    page=$reply[1]
    reply=(man "$cmd" "$page")
    return 0
  fi
  if nandakke_man_get_help "$cmd" "$raw_cmd"; then
    page=$reply[1]
    reply=('--help' "${cmd} --help" "$page")
    return 0
  fi
  reply=('AI だけ' '' '')
  return 0
}

typeset -g NANDAKKE_MAN_MATERIAL
typeset -g NANDAKKE_MAN_EXPANDED
typeset -ga NANDAKKE_MAN_SOURCES

nandakke_man_clear() {
  NANDAKKE_MAN_MATERIAL=''
  NANDAKKE_MAN_EXPANDED=''
  NANDAKKE_MAN_SOURCES=()
}

nandakke_man_gather_from_tokens() {
  emulate -L zsh
  local -a records labels sources names texts page_keys page_names page_texts page_sizes
  local -A seen_specs page_index dropped
  local rec cmd sub label key i n j total size max max_i max_size
  local -a tokens=("$@") visible=()
  for rec in "${tokens[@]}"; do
    nandakke_lex_is_comment_token "$rec" || visible+=("$rec")
  done
  NANDAKKE_MAN_EXPANDED="${(j: :)visible}"
  nandakke_lex_commands_from_tokens "${tokens[@]}"
  records=("${reply[@]}")
  for rec in "${records[@]}"; do
    if [[ $rec == *$'\t'* ]]; then
      cmd=${rec%%$'\t'*}
      sub=${rec#*$'\t'}
    else
      cmd=$rec
      sub=''
    fi
    label=$cmd
    [[ -n $sub ]] && label="$cmd $sub"
    key="$cmd"$'\t'"$sub"
    (( ${+seen_specs[$key]} )) && continue
    seen_specs[$key]=1
    nandakke_man_resolve "$cmd" "$sub"
    local src=$reply[1] mname=$reply[2] text=$reply[3]
    labels+=("$label")
    sources+=("$src")
    names+=("$mname")
    texts+=("$text")
  done
  n=${#labels}
  for (( i=1; i<=n; i++ )); do
    [[ -n ${names[i]} && -n ${texts[i]} ]] || continue
    if (( ! ${+page_index[${names[i]}]} )); then
      page_index[${names[i]}]=$(( ${#page_keys} + 1 ))
      page_keys+=("${names[i]}")
      page_names+=("${names[i]}")
      page_texts+=("${texts[i]}")
      page_sizes+=(${#texts[i]})
    fi
  done
  total=0
  for size in "${page_sizes[@]}"; do
    (( total += size ))
  done
  max=${NANDAKKE_MAX_MAN_CHARS:-400000}
  while (( total > max )); do
    max_i=0
    max_size=-1
    for (( j=1; j<=${#page_sizes}; j++ )); do
      (( ${+dropped[$j]} )) && continue
      if (( page_sizes[j] > max_size )); then
        max_size=${page_sizes[j]}
        max_i=$j
      fi
    done
    (( max_i == 0 )) && break
    dropped[$max_i]=1
    (( total -= max_size ))
  done
  local material=''
  for (( j=1; j<=${#page_keys}; j++ )); do
    (( ${+dropped[$j]} )) && continue
    material+="===== ${page_names[j]} ====="$'\n'"${page_texts[j]}"$'\n\n'
  done
  NANDAKKE_MAN_MATERIAL=$material
  NANDAKKE_MAN_SOURCES=()
  for (( i=1; i<=n; i++ )); do
    local src_label=${sources[i]}
    if [[ -n ${names[i]} ]] && (( ${+page_index[${names[i]}]} )); then
      local pi=${page_index[${names[i]}]}
      if (( ${+dropped[$pi]} )); then
        src_label='AI だけ'
      fi
    fi
    NANDAKKE_MAN_SOURCES+=("${labels[i]}: $src_label")
  done
}

nandakke_man_gather() {
  emulate -L zsh
  local buf=$1
  local -a exp
  nandakke_alias_expand_buffer "$buf"
  exp=("${reply[@]}")
  nandakke_man_gather_from_tokens "${exp[@]}"
}
