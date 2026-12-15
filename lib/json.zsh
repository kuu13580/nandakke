_nandakke_json_ltrim() {
  local s=$1 lead=${1%%[![:space:]]*}
  reply=("${s#$lead}")
}

_nandakke_json_extract_string() {
  emulate -L zsh
  local json=$1 key=$2 rest raw='' ch i len
  local marker="\"${key}\":"
  rest=${json#*"$marker"}
  [[ $rest == "$json" ]] && return 1
  _nandakke_json_ltrim "$rest"
  rest=$reply[1]
  [[ ${rest[1]} == '"' ]] || return 1
  len=${#rest}
  i=2
  while (( i <= len )); do
    ch=${rest[i]}
    if [[ $ch == '"' ]]; then
      break
    fi
    if [[ $ch == '\' ]]; then
      (( i + 1 <= len )) || return 1
      raw+=${rest[i,i+1]}
      (( i += 2 ))
      continue
    fi
    raw+=$ch
    (( i++ ))
  done
  (( i <= len )) || return 1
  reply=("$raw")
}

_nandakke_json_utf8_char() {
  emulate -L zsh
  local -i cp=$1
  local hex ch byte_ch
  if (( cp < 0 || cp > 0x10FFFF )); then
    cp=0xFFFD
  fi
  if (( cp < 0x80 )); then
    printf -v hex '%02x' $cp
    printf -v ch '%b' "\\x$hex"
  elif (( cp < 0x800 )); then
    printf -v hex '%02x' $(( 0xC0 | (cp >> 6) ))
    printf -v ch '%b' "\\x$hex"
    printf -v hex '%02x' $(( 0x80 | (cp & 0x3F) ))
    printf -v byte_ch '%b' "\\x$hex"
    ch+=$byte_ch
  elif (( cp < 0x10000 )); then
    printf -v hex '%02x' $(( 0xE0 | (cp >> 12) ))
    printf -v ch '%b' "\\x$hex"
    printf -v hex '%02x' $(( 0x80 | ((cp >> 6) & 0x3F) ))
    printf -v byte_ch '%b' "\\x$hex"
    ch+=$byte_ch
    printf -v hex '%02x' $(( 0x80 | (cp & 0x3F) ))
    printf -v byte_ch '%b' "\\x$hex"
    ch+=$byte_ch
  else
    printf -v hex '%02x' $(( 0xF0 | (cp >> 18) ))
    printf -v ch '%b' "\\x$hex"
    printf -v hex '%02x' $(( 0x80 | ((cp >> 12) & 0x3F) ))
    printf -v byte_ch '%b' "\\x$hex"
    ch+=$byte_ch
    printf -v hex '%02x' $(( 0x80 | ((cp >> 6) & 0x3F) ))
    printf -v byte_ch '%b' "\\x$hex"
    ch+=$byte_ch
    printf -v hex '%02x' $(( 0x80 | (cp & 0x3F) ))
    printf -v byte_ch '%b' "\\x$hex"
    ch+=$byte_ch
  fi
  reply=("$ch")
}

_nandakke_json_unescape() {
  emulate -L zsh
  local raw=$1 out='' ch next hex low_hex i=1 len=${#1}
  local -i cp low
  while (( i <= len )); do
    ch=${raw[i]}
    if [[ $ch == '\' ]]; then
      (( i++ ))
      (( i <= len )) || break
      next=${raw[i]}
      case $next in
        '"') out+='"' ;;
        '\') out+='\' ;;
        '/') out+='/' ;;
        n) out+=$'\n' ;;
        r) out+=$'\r' ;;
        t) out+=$'\t' ;;
        b) out+=$'\b' ;;
        f) out+=$'\f' ;;
        u)
          hex=${raw[$((i+1)),$((i+4))]}
          if [[ $hex =~ '^[0-9A-Fa-f]{4}$' ]]; then
            cp=$(( 16#${hex} ))
            (( i += 4 ))
            if (( cp >= 0xD800 && cp <= 0xDBFF )); then
              if [[ ${raw[$((i+1)),$((i+2))]} == '\u' ]]; then
                low_hex=${raw[$((i+3)),$((i+6))]}
                if [[ $low_hex =~ '^[0-9A-Fa-f]{4}$' ]]; then
                  low=$(( 16#${low_hex} ))
                  if (( low >= 0xDC00 && low <= 0xDFFF )); then
                    cp=$(( 0x10000 + ((cp - 0xD800) << 10) + (low - 0xDC00) ))
                    (( i += 6 ))
                  else
                    cp=0xFFFD
                  fi
                else
                  cp=0xFFFD
                fi
              else
                cp=0xFFFD
              fi
            elif (( cp >= 0xDC00 && cp <= 0xDFFF )); then
              cp=0xFFFD
            fi
            _nandakke_json_utf8_char $cp
            out+=$reply[1]
          else
            out+=$next
          fi
          ;;
        *) out+=$next ;;
      esac
    else
      out+=$ch
    fi
    (( i++ ))
  done
  reply=("$out")
}

_nandakke_json_extract_object() {
  emulate -L zsh
  local json=$1 key=$2 rest ch i len depth=0 in_str=0 esc=0 start
  local marker="\"${key}\":"
  rest=${json#*"$marker"}
  [[ $rest == "$json" ]] && return 1
  _nandakke_json_ltrim "$rest"
  rest=$reply[1]
  len=${#rest}
  for (( i=1; i<=len; i++ )); do
    [[ ${rest[i]} == '{' ]] && { start=$i; break }
  done
  (( start )) || return 1
  for (( i=start; i<=len; i++ )); do
    ch=${rest[i]}
    if (( in_str )); then
      if (( esc )); then
        esc=0
      elif [[ $ch == '\' ]]; then
        esc=1
      elif [[ $ch == '"' ]]; then
        in_str=0
      fi
      continue
    fi
    case $ch in
      '"') in_str=1 ;;
      '{') (( depth++ )) ;;
      '}')
        (( depth-- ))
        if (( depth == 0 )); then
          reply=("${rest[$start,$i]}")
          return 0
        fi
        ;;
    esac
  done
  return 1
}

_nandakke_json_number() {
  emulate -L zsh
  local obj=$1 key=$2 needle ch i j len depth=0 in_str=0 esc=0 num
  needle="\"${key}\":"
  len=${#obj}
  for (( i=1; i<=len; i++ )); do
    ch=${obj[i]}
    if (( in_str )); then
      if (( esc )); then
        esc=0
      elif [[ $ch == '\' ]]; then
        esc=1
      elif [[ $ch == '"' ]]; then
        in_str=0
      fi
      continue
    fi
    if [[ $ch == '"' ]]; then
      if (( depth == 1 )) && [[ ${obj[i,i+${#needle}-1]} == "$needle" ]]; then
        j=$(( i + ${#needle} ))
        while (( j <= len )) && [[ ${obj[j]} == [[:space:]] ]]; do
          (( j++ ))
        done
        num=${obj[j,len]%%[^0-9]*}
        [[ -n $num ]] || num=0
        reply=("$num")
        return 0
      fi
      in_str=1
      continue
    fi
    case $ch in
      '{') (( depth++ )) ;;
      '}') (( depth-- )) ;;
    esac
  done
  reply=(0)
  return 0
}
