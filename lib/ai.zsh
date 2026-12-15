_nandakke_remove_file() {
  if (( ${+builtins[zf_rm]} )); then
    zf_rm -f -- "$1"
  else
    rm -f -- "$1"
  fi
}

_nandakke_drain_input() {
  local k count=0
  while (( count < 1000 )); do
    read -t 0.01 -k 1 k 2>/dev/null || break
    (( count++ ))
  done
}

typeset -ga _nandakke_progress_frames=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)

_nandakke_progress_draw() {
  emulate -L zsh
  local label=$1 start=$2 idx=$3
  local sec
  printf -v sec '%.1f' "$(( EPOCHREALTIME - start ))"
  zle -M "${_nandakke_progress_frames[idx]} ${label} ${sec}s  Ctrl+C で中止" 2>/dev/null
  zle -R 2>/dev/null
}

_nandakke_process_pgid() {
  emulate -L zsh
  local out
  out=$(ps -o pgid= -p "$1" 2>/dev/null) || {
    reply=('')
    return 1
  }
  out=${out//[[:space:]]/}
  [[ -n $out ]] || {
    reply=('')
    return 1
  }
  reply=("$out")
}

_nandakke_kill_tree() {
  emulate -L zsh
  local sig=$1 root=$2
  local -a lines parts pids=()
  local -A children
  local line pid ppid cur kids child
  lines=("${(@f)$(ps -eo pid=,ppid= 2>/dev/null)}")
  for line in "${lines[@]}"; do
    parts=(${=line})
    (( ${#parts} >= 2 )) || continue
    pid=${parts[1]}
    ppid=${parts[2]}
    children[$ppid]+=" $pid"
  done
  pids=("$root")
  local -i idx=1
  while (( idx <= ${#pids} )); do
    cur=${pids[idx]}
    kids=${children[$cur]:-}
    if [[ -n $kids ]]; then
      for child in ${=kids}; do
        pids+=("$child")
      done
    fi
    (( idx++ ))
  done
  for (( idx=${#pids}; idx>=1; idx-- )); do
    kill -s "$sig" "${pids[idx]}" 2>/dev/null
  done
}

_nandakke_kill_job() {
  emulate -L zsh
  local pid=$1 pgid=$2 self_pgid=$3
  local -i use_group=0 tries=0
  [[ -n $pgid && $pgid != $self_pgid ]] && use_group=1
  if (( use_group )); then
    kill -TERM -- -$pgid 2>/dev/null
  else
    _nandakke_kill_tree TERM "$pid"
  fi
  kill -TERM -- $pid 2>/dev/null
  if (( use_group )); then
    while kill -0 -- -$pgid 2>/dev/null && (( tries < 5 )); do
      zselect -t 1 2>/dev/null
      (( tries++ ))
    done
    kill -KILL -- -$pgid 2>/dev/null
  else
    while kill -0 $pid 2>/dev/null && (( tries < 5 )); do
      zselect -t 1 2>/dev/null
      (( tries++ ))
    done
    _nandakke_kill_tree KILL "$pid"
  fi
  kill -KILL -- $pid 2>/dev/null
}

_nandakke_cleanup_group() {
  emulate -L zsh
  local pid=$1 pgid=$2 self_pgid=$3
  [[ -n $pgid && $pgid != $self_pgid ]] || return 0
  kill -TERM -- -$pgid 2>/dev/null || return 0
  local -i tries=0
  while kill -0 -- -$pgid 2>/dev/null && (( tries < 5 )); do
    zselect -t 1 2>/dev/null
    (( tries++ ))
  done
  kill -KILL -- -$pgid 2>/dev/null
}

typeset -g NANDAKKE_AI_STATUS=''
typeset -g NANDAKKE_AI_RESULT=''
nandakke_ai_call_widget() {
  emulate -L zsh
  # 関数を抜けるとユーザーの INT trap に戻る
  setopt local_traps
  # 裏を起動するときのジョブ通知を出さない
  setopt localoptions no_monitor
  local ai_prompt=$1 material=$2 system_prompt=${3:-} kind=${4:-explain}
  local errfile='' infile='' outfile='' json='' err st flag=0 limit
  local self_pgid='' child_pgid='' pid='' label='解説を作成中'
  local -a args=()
  local -i want_spinner=0 frame_i=1
  local started next_update now ended
  NANDAKKE_AI_STATUS=''
  NANDAKKE_AI_RESULT=''
  NANDAKKE_CLAUDE_SECONDS=0
  _nandakke_make_tempfile && infile=$reply[1]
  _nandakke_make_tempfile && outfile=$reply[1]
  _nandakke_make_tempfile && errfile=$reply[1]
  if [[ -z $infile || -z $outfile || -z $errfile ]]; then
    [[ -n $infile ]] && _nandakke_remove_file "$infile"
    [[ -n $outfile ]] && _nandakke_remove_file "$outfile"
    [[ -n $errfile ]] && _nandakke_remove_file "$errfile"
    NANDAKKE_AI_STATUS=error
    nandakke_report_error '一時ファイルを作成できませんでした'
    nandakke_show_lines "${reply[@]}"
    return 0
  fi
  printf '%s' "$material" > "$infile"
  nandakke_claude_args "$ai_prompt" "$system_prompt"
  args=("${reply[@]}")
  [[ $kind == rewrite ]] && label='書き換え中'
  [[ ${NANDAKKE_PROGRESS:-spinner} != off && -n ${WIDGET:-} ]] && want_spinner=1
  _nandakke_process_pgid $$ && self_pgid=$reply[1]
  started=$EPOCHREALTIME
  trap 'flag=1' INT
  nandakke_claude_exec "${args[@]}" <"$infile" >"$outfile" 2>"$errfile" &
  pid=$!
  _nandakke_process_pgid "$pid" && child_pgid=$reply[1]
  next_update=$started
  if (( want_spinner )); then
    _nandakke_progress_draw "$label" "$started" "$frame_i"
    next_update=$(( started + 0.1 ))
  fi
  while kill -0 "$pid" 2>/dev/null; do
    (( flag )) && break
    if (( ${+builtins[zselect]} )); then
      zselect -t 2 2>/dev/null
    else
      sleep 0.02
    fi
    (( flag )) && break
    now=$EPOCHREALTIME
    if (( want_spinner )) && (( now >= next_update )); then
      (( frame_i = frame_i % 10 + 1 ))
      _nandakke_progress_draw "$label" "$started" "$frame_i"
      next_update=$(( now + 0.1 ))
    fi
  done
  if (( flag )); then
    _nandakke_kill_job "$pid" "$child_pgid" "$self_pgid"
    wait "$pid" 2>/dev/null
    st=130
  else
    wait "$pid" 2>/dev/null
    st=$?
    if (( st == 124 )); then
      _nandakke_cleanup_group "$pid" "$child_pgid" "$self_pgid"
    fi
  fi
  trap - INT
  ended=$EPOCHREALTIME
  printf -v NANDAKKE_CLAUDE_SECONDS '%.3f' "$(( ended - started ))"
  if (( want_spinner )); then
    zle -M '' 2>/dev/null
    zle -R 2>/dev/null
  fi
  [[ -s $outfile ]] && json=$(<"$outfile")
  _nandakke_drain_input
  if (( flag || st == 130 )); then
    _nandakke_remove_file "$infile"
    _nandakke_remove_file "$outfile"
    _nandakke_remove_file "$errfile"
    NANDAKKE_AI_STATUS=cancelled
    nandakke_show_lines "nandakke: 中止しました"
    return 0
  fi
  if (( st != 0 )); then
    err=''
    if [[ -n $json ]]; then
      if nandakke_claude_parse_json "$json"; then
        err=$NANDAKKE_CLAUDE_RESULT
      elif [[ -n $NANDAKKE_CLAUDE_ERROR ]]; then
        err=$NANDAKKE_CLAUDE_ERROR
      fi
    fi
    if [[ -z $err ]]; then
      if (( st == 124 )); then
        limit=${NANDAKKE_TIMEOUT:-60}
        err="claude の応答がタイムアウトしました (${limit} 秒)"
      elif [[ -n $errfile && -s $errfile ]]; then
        err=$(<"$errfile")
      else
        err="claude の実行に失敗しました (exit $st)"
      fi
    fi
    _nandakke_remove_file "$infile"
    _nandakke_remove_file "$outfile"
    _nandakke_remove_file "$errfile"
    nandakke_strip_control_chars "${err}"
    (( st == 124 )) && NANDAKKE_ERROR_TIMEOUT=1
    nandakke_report_error "$reply[1]"
    NANDAKKE_AI_STATUS=error
    nandakke_show_lines "${reply[@]}"
    return 0
  fi
  _nandakke_remove_file "$infile"
  _nandakke_remove_file "$outfile"
  _nandakke_remove_file "$errfile"
  if ! nandakke_claude_parse_json "$json"; then
    nandakke_report_error "${NANDAKKE_CLAUDE_ERROR:-claude の応答を解釈できませんでした}"
    NANDAKKE_AI_STATUS=error
    nandakke_show_lines "${reply[@]}"
    return 0
  fi
  NANDAKKE_AI_RESULT=$NANDAKKE_CLAUDE_RESULT
  NANDAKKE_AI_STATUS=ok
  return 0
}
