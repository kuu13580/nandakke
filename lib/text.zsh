nandakke_strip_control_chars() {
  emulate -L zsh
  local s=$1 out='' ch c i=1 len=${#1}
  local keep_tabs=${2:-0}
  while (( i <= len )); do
    ch=${s[i]}
    if [[ $ch == $'\e' ]]; then
      (( i++ ))
      if (( i <= len )) && [[ ${s[i]} == '[' ]]; then
        (( i++ ))
        while (( i <= len )); do
          c=${s[i]}
          (( i++ ))
          [[ $c == [@-~] ]] && break
        done
      fi
      continue
    fi
    case $ch in
      $'\n') out+=$'\n' ;;
      $'\t')
        if (( keep_tabs )); then
          out+=$'\t'
        else
          out+=' '
        fi
        ;;
      [[:cntrl:]]) ;;
      *) out+=$ch ;;
    esac
    (( i++ ))
  done
  reply=("$out")
}

nandakke_trim_blank_edges() {
  emulate -L zsh
  local s=$1
  while [[ $s == $'\n'* ]]; do
    s=${s#$'\n'}
  done
  while [[ $s == *$'\n' ]]; do
    s=${s%$'\n'}
  done
  reply=("$s")
}
