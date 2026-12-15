_nandakke_color_enabled() {
  emulate -L zsh
  [[ ${NANDAKKE_STYLE:-stack} == plain ]] && return 1
  [[ -n ${NO_COLOR:-} ]] && return 1
  case ${NANDAKKE_COLOR:-auto} in
    always) return 0 ;;
    never) return 1 ;;
    *) [[ -t 1 ]] ;;
  esac
}

_nandakke_apply_color() {
  emulate -L zsh
  local code=$1 text=$2
  if _nandakke_color_enabled; then
    reply=($'\e['"${code}m${text}"$'\e[0m')
  else
    reply=("$text")
  fi
}

_nandakke_underline_restored() {
  emulate -L zsh
  local text=$1 out='' rest value best best_pos best_len pos len
  local -i found_any
  if ! _nandakke_color_enabled || (( ${#_nandakke_mask_values} == 0 )); then
    reply=("$text")
    return 0
  fi
  rest=$text
  while [[ -n $rest ]]; do
    best=''
    best_pos=0
    best_len=0
    for value in "${_nandakke_mask_values[@]}"; do
      [[ -n $value && $rest == *"$value"* ]] || continue
      pos=${rest%%"$value"*}
      best_len=${#value}
      if (( best_len == 0 )); then
        continue
      fi
      local -i p=$(( ${#pos} + 1 ))
      if (( best_pos == 0 || p < best_pos || (p == best_pos && best_len > ${#best}) )); then
        best=$value
        best_pos=$p
      fi
    done
    if [[ -z $best ]]; then
      out+=$rest
      break
    fi
    if (( best_pos > 1 )); then
      out+=${rest[1,$((best_pos - 1))]}
    fi
    out+=$'\e[4m'"${best}"$'\e[24m'
    rest=${rest[$((best_pos + ${#best})),-1]}
  done
  reply=("$out")
}

_nandakke_wrap_text() {
  emulate -L zsh
  local text=$1
  local -i width=$2 lw=0 cw i len=${#1} wrapped_flag=0
  local -a out=()
  local line='' ch
  (( width > 0 )) || width=1
  if [[ -z $text ]]; then
    reply=('')
    return 0
  fi
  for (( i=1; i<=len; i++ )); do
    ch=${text[i]}
    cw=${(m)#ch}
    if (( lw > 0 && lw + cw > width )); then
      out+=("$line")
      line=''
      lw=0
      wrapped_flag=1
    fi
    if (( wrapped_flag && lw == 0 )) && [[ $ch == ' ' ]]; then
      continue
    fi
    line+=$ch
    (( lw += cw ))
  done
  out+=("$line")
  reply=("${out[@]}")
}

typeset -ga _nandakke_cmd_span_texts _nandakke_cmd_span_kinds _nandakke_cmd_span_starts _nandakke_cmd_span_ends _nandakke_cmd_span_cols

_nandakke_prepare_command() {
  emulate -L zsh
  local command=$1
  local -a tokens starts ends kinds rest_tokens
  local -i n i skip_redirect=0 skip_wrapper=0 at_cmd=1 header_skip=0
  local raw unq kind
  nandakke_lex_split_spans "$command"
  tokens=("${_nandakke_lex_span_tokens[@]}")
  starts=("${_nandakke_lex_span_starts[@]}")
  ends=("${_nandakke_lex_span_ends[@]}")
  n=${#tokens}
  kinds=()
  for (( i=1; i<=n; i++ )); do
    raw=${tokens[i]}
    unq=${(Q)raw}
    if (( skip_redirect )); then
      kind=operator
      skip_redirect=0
    elif _nandakke_lex_is_separator "$raw"; then
      kind=operator
      at_cmd=1
      header_skip=0
      skip_wrapper=0
    elif _nandakke_lex_is_redirect "$raw"; then
      kind=operator
      skip_redirect=1
    elif nandakke_lex_is_comment_token "$raw"; then
      kind=operator
    elif (( skip_wrapper > 0 )); then
      (( skip_wrapper-- ))
      if [[ $unq == -* && $unq != - ]]; then kind=option; else kind=argument; fi
    elif (( header_skip )); then
      if [[ $unq == -* && $unq != - ]]; then kind=option; else kind=argument; fi
    elif (( at_cmd )); then
      _nandakke_lex_command_prefix_kind "$unq"
      case $reply[1] in
        assignment|reserved)
          kind=argument
          ;;
        header)
          kind=argument
          header_skip=1
          at_cmd=0
          ;;
        wrapper)
          kind=command
          if (( i < n )); then
            rest_tokens=("${(@)tokens[$((i+1)),$n]}")
            _nandakke_lex_wrapper_args "$unq" "${rest_tokens[@]}"
            skip_wrapper=$reply[1]
          else
            skip_wrapper=0
          fi
          ;;
        *)
          kind=command
          at_cmd=0
          ;;
      esac
    else
      if [[ $unq == -* && $unq != - ]]; then kind=option; else kind=argument; fi
    fi
    kinds+=("$kind")
  done
  _nandakke_cmd_span_texts=("${tokens[@]}")
  _nandakke_cmd_span_kinds=("${kinds[@]}")
  _nandakke_cmd_span_starts=("${starts[@]}")
  _nandakke_cmd_span_ends=("${ends[@]}")
  _nandakke_cmd_span_cols=()
  local -i col
  for (( i=1; i<=n; i++ )); do
    col=${(m)#command[1,$((starts[i] - 1))]}
    _nandakke_cmd_span_cols+=("$col")
  done
}

_nandakke_part_kind_heuristic() {
  local part=$1
  if _nandakke_lex_is_separator "$part" || _nandakke_lex_is_redirect "$part" || nandakke_lex_is_comment_token "$part"; then
    reply=(operator)
  elif [[ $part == -* && $part != - ]]; then
    reply=(option)
  else
    reply=(argument)
  fi
}

_nandakke_match_part_kind() {
  emulate -L zsh
  local part=$1
  local -i from=$2 n=${#_nandakke_cmd_span_texts} i
  local raw unq
  for (( i=from; i<=n; i++ )); do
    raw=${_nandakke_cmd_span_texts[i]}
    unq=${(Q)raw}
    if [[ $raw == "$part" || $unq == "$part" ]]; then
      reply=("${i}" "${_nandakke_cmd_span_kinds[i]}")
      return 0
    fi
  done
  _nandakke_part_kind_heuristic "$part"
  reply=("${from}" "$reply[1]")
}

_nandakke_colorize_part() {
  emulate -L zsh
  local part=$1 kind=$2 code text
  _nandakke_underline_restored "$part"
  text=$reply[1]
  case $kind in
    command) code=36 ;;
    option) code=33 ;;
    operator) code=35 ;;
    *) code=32 ;;
  esac
  _nandakke_apply_color "$code" "$text"
}

_nandakke_split_explain_line() {
  emulate -L zsh
  local line=$1
  if [[ $line == *$'\t'* ]]; then
    local part=${line%%$'\t'*}
    local desc=${line#*$'\t'}
    desc=${desc//$'\t'/ }
    reply=("1" "$part" "$desc")
  else
    reply=("0" "$line" "")
  fi
}

_nandakke_render_body_option() {
  emulate -L zsh
  local explanation=$1 option=$2
  local -a lines out=() wrapped
  local line first=1 rest styled
  lines=("${(f)explanation}")
  for line in "${lines[@]}"; do
    line=${line//$'\t'/ }
    if (( first )) && [[ $line == "$option"* ]]; then
      first=0
      _nandakke_underline_restored "${line#${option}}"
      rest=$reply[1]
      _nandakke_apply_color 33 "$option"
      styled="$reply[1]${rest}"
      out+=("$styled")
    else
      first=0
      _nandakke_underline_restored "$line"
      out+=("$reply[1]")
    fi
  done
  reply=("${out[@]}")
}

_nandakke_render_body_plain() {
  emulate -L zsh
  local explanation=$1 out='' converted line part desc
  local -a lines=("${(f)explanation}")
  local -i i
  for (( i=1; i<=${#lines}; i++ )); do
    line=${lines[i]}
    if [[ $line == *$'\t'* ]]; then
      part=${line%%$'\t'*}
      desc=${line#*$'\t'}
      desc=${desc//$'\t'/ }
      converted="${part}: ${desc}"
    else
      converted=$line
    fi
    if (( i > 1 )); then
      out+=$'\n'"$converted"
    else
      out=$converted
    fi
  done
  reply=("$out")
}

_nandakke_render_body_stack() {
  emulate -L zsh
  local explanation=$1 command=${2:-}
  local -i width=${COLUMNS:-80}
  local -a lines out=() wrapped
  local line part desc kind styled chunk
  local -i match_from=1
  (( width > 4 )) || width=80
  if [[ -n $command ]]; then
    _nandakke_prepare_command "$command"
  else
    _nandakke_cmd_span_texts=()
    _nandakke_cmd_span_kinds=()
    _nandakke_cmd_span_starts=()
    _nandakke_cmd_span_ends=()
    _nandakke_cmd_span_cols=()
  fi
  lines=("${(f)explanation}")
  for line in "${lines[@]}"; do
    _nandakke_split_explain_line "$line"
    if [[ $reply[1] == 0 ]]; then
      if [[ -z $line ]]; then
        out+=("")
      else
        _nandakke_underline_restored "$line"
        out+=("$reply[1]")
      fi
      continue
    fi
    part=$reply[2]
    desc=$reply[3]
    _nandakke_match_part_kind "$part" "$match_from"
    match_from=$reply[1]
    kind=$reply[2]
    _nandakke_colorize_part "$part" "$kind"
    styled=$reply[1]
    out+=("$styled")
    _nandakke_wrap_text "$desc" $(( width - 4 ))
    wrapped=("${reply[@]}")
    for chunk in "${wrapped[@]}"; do
      _nandakke_underline_restored "$chunk"
      out+=("    $reply[1]")
    done
  done
  reply=("${out[@]}")
}

_nandakke_render_body_table() {
  emulate -L zsh
  local explanation=$1 command=${2:-}
  local -i cols=${COLUMNS:-80}
  if (( cols < 80 )); then
    _nandakke_render_body_stack "$explanation" "$command"
    return 0
  fi
  local -a lines out=() wrapped
  local line part desc kind styled chunk
  local -i match_from=1 part_col=0 max_part=0 desc_width
  _nandakke_prepare_command "$command"
  lines=("${(f)explanation}")
  for line in "${lines[@]}"; do
    _nandakke_split_explain_line "$line"
    if [[ $reply[1] == 0 ]]; then
      continue
    fi
    part=$reply[2]
    local -i w=${(m)#part}
    (( w > max_part )) && max_part=$w
  done
  part_col=$max_part
  (( part_col > 28 )) && part_col=28
  desc_width=$(( cols - part_col - 3 ))
  (( desc_width > 0 )) || desc_width=1
  for line in "${lines[@]}"; do
    _nandakke_split_explain_line "$line"
    if [[ $reply[1] == 0 ]]; then
      if [[ -z $line ]]; then
        out+=("")
      else
        _nandakke_underline_restored "$line"
        out+=("$reply[1]")
      fi
      continue
    fi
    part=$reply[2]
    desc=$reply[3]
    _nandakke_match_part_kind "$part" "$match_from"
    match_from=$reply[1]
    kind=$reply[2]
    _nandakke_colorize_part "$part" "$kind"
    styled=$reply[1]
    local -i pw=${(m)#part}
    local -i pad=$(( part_col - pw ))
    (( pad < 0 )) && pad=0
    local padstr=''
    local -i pi
    for (( pi=0; pi<pad; pi++ )); do padstr+=' '; done
    _nandakke_wrap_text "$desc" "$desc_width"
    wrapped=("${reply[@]}")
    local -i li
    for (( li=1; li<=${#wrapped}; li++ )); do
      _nandakke_underline_restored "${wrapped[li]}"
      chunk=$reply[1]
      if (( li == 1 )); then
        out+=("${styled}${padstr} │ ${chunk}")
      else
        local contpad=''
        for (( pi=0; pi<part_col; pi++ )); do contpad+=' '; done
        out+=("${contpad} │ ${chunk}")
      fi
    done
  done
  reply=("${out[@]}")
}

_nandakke_render_body_number() {
  emulate -L zsh
  local explanation=$1 command=${2:-}
  local -i cols=${COLUMNS:-80}
  if [[ -z $command ]]; then
    _nandakke_render_body_stack "$explanation" "$command"
    return 0
  fi
  _nandakke_prepare_command "$command"
  local -a lines=("${(f)explanation}")
  local -a parts=() descs=() tabs=() nums=() cols_at=() kinds=()
  local line part desc kind rest before
  local -i search_pos=0 char_start display_col num=0 j
  for line in "${lines[@]}"; do
    _nandakke_split_explain_line "$line"
    tabs+=("$reply[1]")
    if [[ $reply[1] == 1 ]]; then
      part=$reply[2]
      desc=$reply[3]
      if [[ -z $part ]]; then
        _nandakke_render_body_stack "$explanation" "$command"
        return 0
      fi
      rest=${command[$((search_pos + 1)),-1]}
      if [[ $rest != *"$part"* ]]; then
        rest=$command
        if [[ $rest != *"$part"* ]]; then
          _nandakke_render_body_stack "$explanation" "$command"
          return 0
        fi
        before=${rest%%"$part"*}
        char_start=$(( ${#before} + 1 ))
      else
        before=${rest%%"$part"*}
        char_start=$(( search_pos + ${#before} + 1 ))
      fi
      display_col=${(m)#command[1,$((char_start - 1))]}
      search_pos=$(( char_start + ${#part} - 1 ))
      (( num++ ))
      parts+=("$part")
      descs+=("$desc")
      nums+=("$num")
      cols_at+=("$display_col")
      _nandakke_match_part_kind "$part" 1
      kinds+=("$reply[2]")
    else
      parts+=("$line")
      descs+=("")
      nums+=("")
      cols_at+=("")
      kinds+=("")
    fi
  done
  if (( num == 0 )); then
    _nandakke_render_body_stack "$explanation" "$command"
    return 0
  fi
  local -a out=()
  # コマンドの再掲
  local command_styled='' cursor=1
  local -i n=${#_nandakke_cmd_span_texts} k
  for (( k=1; k<=n; k++ )); do
    if (( _nandakke_cmd_span_starts[k] > cursor )); then
      local gap=${command[$cursor,$((_nandakke_cmd_span_starts[k] - 1))]}
      _nandakke_underline_restored "$gap"
      command_styled+=$reply[1]
    fi
    local raw=${_nandakke_cmd_span_texts[k]}
    _nandakke_underline_restored "$raw"
    local tok_text=$reply[1]
    case ${_nandakke_cmd_span_kinds[k]} in
      command) _nandakke_apply_color 36 "$tok_text" ;;
      option) _nandakke_apply_color 33 "$tok_text" ;;
      operator) _nandakke_apply_color 35 "$tok_text" ;;
      *) _nandakke_apply_color 32 "$tok_text" ;;
    esac
    command_styled+=$reply[1]
    cursor=$(( _nandakke_cmd_span_ends[k] + 1 ))
  done
  if (( cursor <= ${#command} )); then
    _nandakke_underline_restored "${command[$cursor,-1]}"
    command_styled+=$reply[1]
  fi
  out+=("$command_styled")
  # 開始桁に番号を置く
  local ruler='' numstr
  local -i rcol=0 target
  for (( j=1; j<=${#nums}; j++ )); do
    [[ -n ${nums[j]} ]] || continue
    target=${cols_at[j]}
    if (( target > rcol )); then
      while (( rcol < target )); do ruler+=' '; (( rcol++ )); done
    elif (( target < rcol )); then
      ruler+=' '
      (( rcol++ ))
    fi
    numstr=${nums[j]}
    ruler+=$numstr
    (( rcol += ${#numstr} ))
  done
  out+=("$ruler")
  # 番号と説明
  local prefix padstr chunk
  for (( j=1; j<=${#tabs}; j++ )); do
    if [[ ${tabs[j]} == 0 ]]; then
      if [[ -z ${parts[j]} ]]; then
        out+=("")
      else
        _nandakke_underline_restored "${parts[j]}"
        out+=("$reply[1]")
      fi
      continue
    fi
    prefix="${nums[j]} "
    local -i cw=${(m)#prefix}
    local -i dw=$(( cols - cw ))
    (( dw > 0 )) || dw=1
    _nandakke_wrap_text "${descs[j]}" "$dw"
    local -a wrapped=("${reply[@]}")
    local -i li
    for (( li=1; li<=${#wrapped}; li++ )); do
      _nandakke_underline_restored "${wrapped[li]}"
      chunk=$reply[1]
      if (( li == 1 )); then
        out+=("${prefix}${chunk}")
      else
        padstr=''
        while (( ${#padstr} < cw )); do padstr+=' '; done
        out+=("${padstr}${chunk}")
      fi
    done
  done
  reply=("${out[@]}")
}

_nandakke_format_tokens() {
  emulate -L zsh
  local tokens=$1
  if (( tokens >= 10000 )); then
    local -i tenths=$(( (tokens + 500) / 1000 ))
    reply=("$(( tenths / 10 )).$(( tenths % 10 ))万 トークン")
  else
    reply=("${tokens} トークン")
  fi
}

_nandakke_meta_lines() {
  emulate -L zsh
  local meta=${NANDAKKE_META:-badge}
  local -a out=()
  if [[ $meta == off ]]; then
    reply=()
    return 0
  fi
  if [[ $meta == plain ]]; then
    if (( ${#NANDAKKE_MAN_SOURCES} )); then
      out+=("出所: ${(j: / :)NANDAKKE_MAN_SOURCES}")
    fi
    out+=("トークン数: ${NANDAKKE_CLAUDE_TOKENS:-0} (入力 ${NANDAKKE_CLAUDE_INPUT_TOKENS:-0} / 出力 ${NANDAKKE_CLAUDE_OUTPUT_TOKENS:-0})")
    if (( ${NANDAKKE_MASK_COUNT:-0} > 0 )); then
      out+=("伏せて送った値: ${NANDAKKE_MASK_COUNT} 件")
    fi
    reply=("${out[@]}")
    return 0
  fi
  local -a source_keys=() pieces=() badge_chunks=()
  local entry label src key found
  for entry in "${NANDAKKE_MAN_SOURCES[@]}"; do
    if [[ $entry == *': '* ]]; then
      label=${entry%%: *}
      src=${entry#*: }
    else
      label=$entry
      src='man'
    fi
    found=0
    for key in "${source_keys[@]}"; do
      if [[ $key == "$src" ]]; then
        found=1
        break
      fi
    done
    if (( ! found )); then
      source_keys+=("$src")
    fi
  done
  local -i si
  for (( si=1; si<=${#source_keys}; si++ )); do
    src=${source_keys[si]}
    local joined_space='' joined_comma=''
    for entry in "${NANDAKKE_MAN_SOURCES[@]}"; do
      if [[ $entry == *': '* ]]; then
        label=${entry%%: *}
        key=${entry#*: }
      else
        label=$entry
        key='man'
      fi
      [[ $key == "$src" ]] || continue
      if [[ -n $joined_space ]]; then
        joined_space+=" $label"
        joined_comma+=", $label"
      else
        joined_space=$label
        joined_comma=$label
      fi
    done
    if [[ $src == 'AI だけ' ]]; then
      badge_chunks+=("[AI だけ: ${joined_space}]")
      pieces+=("AI だけ: ${joined_comma}")
    else
      badge_chunks+=("[${src}${joined_space:+ $joined_space}]")
      pieces+=("${src}: ${joined_comma}")
    fi
  done
  _nandakke_format_tokens "${NANDAKKE_CLAUDE_TOKENS:-0}"
  local token_text=$reply[1]
  if [[ ${NANDAKKE_VERBOSE:-0} == 1 ]]; then
    token_text+=" (入力 ${NANDAKKE_CLAUDE_INPUT_TOKENS:-0} / 出力 ${NANDAKKE_CLAUDE_OUTPUT_TOKENS:-0})"
  fi
  local sec_text
  printf -v sec_text '%.1f' "${NANDAKKE_CLAUDE_SECONDS:-0}"
  sec_text+=" 秒"
  local mask_text=''
  if (( ${NANDAKKE_MASK_COUNT:-0} > 0 )); then
    mask_text="伏せた値 ${NANDAKKE_MASK_COUNT}"
  fi
  if [[ $meta == badge ]]; then
    badge_chunks+=("[$token_text]" "[$sec_text]")
    (( ${#mask_text} )) && badge_chunks+=("[$mask_text]")
    local chunk line=''
    if _nandakke_color_enabled; then
      for chunk in "${badge_chunks[@]}"; do
        [[ -n $line ]] && line+=' '
        line+=$'\e[7m'" ${${chunk#\[}%\]} "$'\e[0m'
      done
    else
      line="${(j: :)badge_chunks}"
    fi
    out+=("$line")
  else
    pieces+=("$token_text" "$sec_text")
    (( ${#mask_text} )) && pieces+=("$mask_text")
    local content="  ${(j:  ·  :)pieces}"
    if _nandakke_color_enabled; then
      content=$'\e[90m'"${content}"$'\e[0m'
    fi
    out+=("$content")
  fi
  reply=("${out[@]}")
}

nandakke_render_lines() {
  emulate -L zsh
  local explanation=$1
  local command=${2:-${NANDAKKE_RENDER_COMMAND:-${BUFFER:-}}}
  local option=${3:-${NANDAKKE_RENDER_OPTION:-}}
  local style=${NANDAKKE_STYLE:-stack}
  local -a out=() meta=()
  nandakke_strip_control_chars "$explanation" 1
  nandakke_trim_blank_edges "$reply[1]"
  explanation=$reply[1]
  if [[ -n $option && $style != plain ]]; then
    _nandakke_render_body_option "$explanation" "$option"
    out=("${reply[@]}")
  else
    case $style in
      plain)
        _nandakke_render_body_plain "$explanation"
        out=("${reply[@]}")
        ;;
      table)
        _nandakke_render_body_table "$explanation" "$command"
        out=("${reply[@]}")
        ;;
      number)
        _nandakke_render_body_number "$explanation" "$command"
        out=("${reply[@]}")
        ;;
      *)
        _nandakke_render_body_stack "$explanation" "$command"
        out=("${reply[@]}")
        ;;
    esac
  fi
  _nandakke_meta_lines
  meta=("${reply[@]}")
  (( ${#meta} )) && out+=("${meta[@]}")
  reply=("${out[@]}")
}

_nandakke_diff_line() {
  emulate -L zsh
  local old=$1 new=$2
  local -a a b out=()
  a=(${(Z+c+)old})
  b=(${(Z+c+)new})
  local -i n=${#a} m=${#b} i j
  local -A dp
  for (( i=n; i>=1; i-- )); do
    for (( j=m; j>=1; j-- )); do
      if [[ ${a[i]} == "${b[j]}" ]]; then
        dp[$i,$j]=$(( ${dp[$((i+1)),$((j+1))]:-0} + 1 ))
      else
        local -i v1=${dp[$((i+1)),$j]:-0} v2=${dp[$i,$((j+1))]:-0}
        if (( v1 >= v2 )); then dp[$i,$j]=$v1; else dp[$i,$j]=$v2; fi
      fi
    done
  done
  i=1
  j=1
  local tok styled
  while (( i <= n && j <= m )); do
    if [[ ${a[i]} == "${b[j]}" ]]; then
      _nandakke_underline_restored "${a[i]}"
      out+=("$reply[1]")
      (( i++, j++ ))
    elif (( ${dp[$((i+1)),$j]:-0} >= ${dp[$i,$((j+1))]:-0} )); then
      tok=${a[i]}
      _nandakke_underline_restored "$tok"
      styled=$reply[1]
      if _nandakke_color_enabled; then styled=$'\e[9m\e[31m'"${styled}"$'\e[0m'; fi
      out+=("$styled")
      (( i++ ))
    else
      tok=${b[j]}
      _nandakke_underline_restored "$tok"
      styled=$reply[1]
      if _nandakke_color_enabled; then styled=$'\e[32m'"${styled}"$'\e[0m'; fi
      out+=("$styled")
      (( j++ ))
    fi
  done
  while (( i <= n )); do
    tok=${a[i]}
    _nandakke_underline_restored "$tok"
    styled=$reply[1]
    if _nandakke_color_enabled; then styled=$'\e[9m\e[31m'"${styled}"$'\e[0m'; fi
    out+=("$styled")
    (( i++ ))
  done
  while (( j <= m )); do
    tok=${b[j]}
    _nandakke_underline_restored "$tok"
    styled=$reply[1]
    if _nandakke_color_enabled; then styled=$'\e[32m'"${styled}"$'\e[0m'; fi
    out+=("$styled")
    (( j++ ))
  done
  reply=("${(j: :)out}")
}

nandakke_render_rewrite_lines() {
  emulate -L zsh
  local mode=$1 old_command=$2 new_command=$3 explanation=$4 kind=$5 show_hint=${6:-1}
  local style=${NANDAKKE_STYLE:-stack}
  local -a out=() meta=() wrapped=()
  local line chunk header
  if [[ $style == plain ]]; then
    nandakke_render_lines "$explanation"
    return 0
  fi
  nandakke_strip_control_chars "$explanation"
  nandakke_trim_blank_edges "$reply[1]"
  explanation=$reply[1]
  local -i cols=${COLUMNS:-80}
  if [[ $kind == command ]]; then
    if [[ $mode == generate ]]; then
      _nandakke_underline_restored "$new_command"
      header="生成  $reply[1]"
    else
      _nandakke_diff_line "$old_command" "$new_command"
      header="書き換え  $reply[1]"
    fi
    out+=("$header")
  fi
  if [[ -n $explanation ]]; then
    local -a lines=("${(f)explanation}")
    for line in "${lines[@]}"; do
      if [[ -z $line ]]; then
        out+=("")
        continue
      fi
      _nandakke_wrap_text "$line" $(( cols > 4 ? cols - 4 : 1 ))
      wrapped=("${reply[@]}")
      for chunk in "${wrapped[@]}"; do
        _nandakke_underline_restored "$chunk"
        out+=("    $reply[1]")
      done
    done
  fi
  _nandakke_meta_lines
  meta=("${reply[@]}")
  (( ${#meta} )) && out+=("${meta[@]}")
  if [[ $kind == command ]] && (( show_hint )); then
    local hint='Enter で実行 / Ctrl+_ で戻す'
    if _nandakke_color_enabled; then hint=$'\e[90m'"${hint}"$'\e[0m'; fi
    out+=("$hint")
  fi
  reply=("${out[@]}")
}

nandakke_show_lines() {
  emulate -L zsh
  zle -I
  print -rl -- "$@"
}
