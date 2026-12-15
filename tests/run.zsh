#!/usr/bin/env zsh
emulate -L zsh

root=${${(%):-%x}:A:h:h}
for f in config lexer alias man prompt claude render widget; do
  source "$root/lib/$f.zsh"
done

passed=0
failed=0

pass() {
  (( passed++ ))
  print -r -- "ok - $1"
}

fail() {
  (( failed++ ))
  print -r -- "not ok - $1: $2"
}

assert_eq() {
  local label=$1 got=$2 want=$3
  if [[ $got == "$want" ]]; then
    pass "$label"
  else
    fail "$label" "got=[$got] want=[$want]"
  fi
}

assert_array() {
  local label=$1
  shift
  local -a want=("$@")
  if (( ${#reply} != ${#want} )); then
    fail "$label" "count got=${#reply} want=${#want} (${(j:,:)reply})"
    return 1
  fi
  local i
  for (( i=1; i<=${#want}; i++ )); do
    if [[ ${reply[i]} != "${want[i]}" ]]; then
      fail "$label" "element $i got=[${reply[i]}] want=[${want[i]}]"
      return 1
    fi
  done
  pass "$label"
}

work=$(mktemp -d "${TMPDIR:-/tmp}/nandakke-test.XXXXXX")
trap 'rm -rf -- "$work"' EXIT

# 字句解析
nandakke_lex_tokens 'echo "a # b" | grep foo\ bar # comment'
assert_array "lexer tokens" 'echo' '"a # b"' '|' 'grep' 'foo\ bar' '# comment'

# # の判定
check_comment() {
  local label=$1 buf=$2 expect=$3
  if nandakke_lex_last_is_comment "$buf"; then
    if [[ $expect == true ]]; then pass "$label"; else fail "$label" "expected false"; fi
  else
    if [[ $expect == false ]]; then pass "$label"; else fail "$label" "expected true"; fi
  fi
}
check_comment "comment at end" 'echo hi # comment' true
check_comment "comment only" '# only' true
check_comment "comment with japanese" 'rm -r build # -r いらない' true
check_comment "comment on last line" $'echo a # c\nls # d' true
check_comment "hash in word" 'echo hi#notcomment' false
check_comment "hash in double quotes" 'echo "#"' false
check_comment "hash in single quotes" "echo '#'" false
check_comment "hash in url" 'curl https://x/#frag' false
check_comment "comment before next command" $'echo a # c\nls' false
check_comment "escaped hash" 'echo \#' false
check_comment "comment with trailing newline" $'echo a # c\n' true

# パイプラインのコマンド抽出
nandakke_lex_commands 'cat f | grep x | head -n 2'
assert_array "pipeline commands" 'cat' 'grep' 'head'
nandakke_lex_commands 'git log --oneline | head'
assert_array "pipeline subcommand" 'git'$'\t''log' 'head'
nandakke_lex_commands 'FOO=1 BAR=2 grep x 2>&1 | tee out > log'
assert_array "pipeline assignments and redirects" 'grep' 'tee'
nandakke_lex_commands 'git -C /tmp log -5 && ls; pwd'
assert_array "pipeline separators and git options" 'git'$'\t''log' 'ls' 'pwd'

# alias 展開
alias g='git'
alias gl='g log'
alias ll='ls -la'
alias -g G='| grep'
nandakke_alias_expand_buffer 'gl --oneline | head'
assert_array "alias expansion recursive" 'git' 'log' '--oneline' '|' 'head'
nandakke_alias_expand_buffer 'echo g'
assert_array "alias argument not expanded" 'echo' 'g'
nandakke_alias_expand_buffer 'ls G foo'
assert_array "global alias expansion" 'ls' '|' 'grep' 'foo'
alias ls='ls -l'
nandakke_alias_expand_buffer 'ls /tmp'
assert_array "self alias does not loop" 'ls' '-l' '/tmp'
unalias g gl ll G ls 2>/dev/null

# man の探す順
man_calls="$work/man_calls"
: > "$man_calls"
man() {
  print -r -- "$1" >> "$man_calls"
  local f="$work/man_page_$1"
  [[ -f $f ]] || return 1
  cat -- "$f"
}
printf 'GIT-LOG PAGE\n' > "$work/man_page_git-log"
printf 'GIT PAGE\n' > "$work/man_page_git"
nandakke_man_resolve git log
assert_array "man cmd-sub first" 'man' 'git-log' 'GIT-LOG PAGE'
assert_eq "man cmd-sub call order" "$(cat -- "$man_calls")" 'git-log'

: > "$man_calls"
rm -f -- "$work/man_page_git-log"
nandakke_man_resolve git log
assert_array "man cmd fallback" 'man' 'git' 'GIT PAGE'
calls=("${(@f)$(cat -- "$man_calls")}")
assert_eq "man fallback call order" "${(j:,:)calls}" 'git-log,git'

: > "$man_calls"
rm -f -- "$work/man_page_git"
mkdir -p "$work/bin" "$work/other"
cat > "$work/bin/fakepkg" <<SH
#!/bin/sh
echo ran >> "$work/help_marker"
echo "FAKE HELP OUTPUT"
SH
chmod +x "$work/bin/fakepkg"
cat > "$work/other/myscript" <<SH
#!/bin/sh
echo ran >> "$work/script_marker"
echo "SCRIPT HELP"
SH
chmod +x "$work/other/myscript"
saved_path=$PATH
saved_packaged=("${NANDAKKE_PACKAGED_DIRS[@]}")
PATH="$work/bin:$work/other:$PATH"
NANDAKKE_PACKAGED_DIRS=("$work/bin")
nandakke_man_resolve fakepkg ''
assert_array "packaged command uses --help" '--help' 'fakepkg --help' 'FAKE HELP OUTPUT'
if [[ -f "$work/help_marker" ]]; then pass "packaged --help executed"; else fail "packaged --help executed" "marker missing"; fi
nandakke_man_resolve myscript ''
assert_array "non-packaged command uses AI only" 'AI だけ' '' ''
if [[ -f "$work/script_marker" ]]; then fail "non-packaged not executed" "script was executed"; else pass "non-packaged not executed"; fi
PATH=$saved_path
NANDAKKE_PACKAGED_DIRS=("${saved_packaged[@]}")

# パイプライン全コマンドの man と重複除外
: > "$man_calls"
printf 'GREP PAGE\n' > "$work/man_page_grep"
printf 'HEAD PAGE\n' > "$work/man_page_head"
nandakke_man_gather 'grep x | grep y | head -n 2'
reply=("${NANDAKKE_MAN_SOURCES[@]}")
assert_array "man gather sources" 'grep: man' 'head: man'
if [[ $(grep -c '^grep$' "$man_calls") == 1 ]]; then pass "same man fetched once"; else fail "same man fetched once" "call count $(grep -c '^grep$' "$man_calls")"; fi
if [[ $NANDAKKE_MAN_MATERIAL == *'===== grep ====='* && $NANDAKKE_MAN_MATERIAL == *'===== head ====='* ]]; then
  pass "man material contains all pages"
else
  fail "man material contains all pages" "$NANDAKKE_MAN_MATERIAL"
fi
rm -f -- "$work/man_page_grep" "$work/man_page_head"

# 上限超過時は大きい man から外す
: > "$man_calls"
printf '01234567890123456789\n' > "$work/man_page_grep"
printf 'HEAD\n' > "$work/man_page_head"
saved_max=$NANDAKKE_MAX_MAN_CHARS
NANDAKKE_MAX_MAN_CHARS=10
nandakke_man_gather 'grep x | head'
reply=("${NANDAKKE_MAN_SOURCES[@]}")
assert_array "man budget drops largest" 'grep: AI だけ' 'head: man'
if [[ $NANDAKKE_MAN_MATERIAL == *'===== grep ====='* || $NANDAKKE_MAN_MATERIAL != *'===== head ====='* ]]; then
  fail "man budget material" "$NANDAKKE_MAN_MATERIAL"
else
  pass "man budget material"
fi
NANDAKKE_MAX_MAN_CHARS=$saved_max
rm -f -- "$work/man_page_grep" "$work/man_page_head"

# control 文字の除去と表示
nandakke_strip_control_chars $'a\e[31mred\e[0m\ab\tc\r\nd\x7f'
assert_eq "strip control chars" "$reply[1]" $'aredb c\nd'
NANDAKKE_CLAUDE_RESULT=''
NANDAKKE_MAN_SOURCES=('grep: man' 'head: AI だけ')
NANDAKKE_CLAUDE_TOKENS=123
NANDAKKE_CLAUDE_INPUT_TOKENS=100
NANDAKKE_CLAUDE_OUTPUT_TOKENS=23
nandakke_render_lines $'\n結果\n\e[31m赤\e[0m\n'
assert_array "render lines" $'結果\n赤' '出所: grep: man / head: AI だけ' 'トークン数: 123 (入力 100 / 出力 23)'
NANDAKKE_MAN_SOURCES=()

# オプションの判定
nandakke_lex_option_at_cursor 'ls -la' 3
assert_array "option at cursor" '-la'
if nandakke_lex_option_at_cursor 'ls -la' 2; then fail "space not option" "$reply[1]"; else pass "space not option"; fi
if nandakke_lex_option_at_cursor 'ls -la' 6; then fail "end of line not option" "$reply[1]"; else pass "end of line not option"; fi
if nandakke_lex_option_at_cursor 'grep foo' 5; then fail "argument not option" "$reply[1]"; else pass "argument not option"; fi

# コメント行の除去
nandakke_lex_strip_comment_lines $'echo a\n# note\nls # inline'
assert_eq "strip comment lines" "$reply[1]" $'echo a\nls # inline'

# プロンプト
nandakke_build_explain_prompt 'ls -la' '' '-la'
if [[ $reply[1] == *'オプション -la'* ]]; then pass "prompt focuses option"; else fail "prompt focuses option" "$reply[1]"; fi
nandakke_build_explain_prompt 'ls -la' '' ''
if [[ $reply[1] == *'1行ずつ'* ]]; then pass "prompt explains parts"; else fail "prompt explains parts" "$reply[1]"; fi

# claude 呼び出しの差し替えと JSON 解析
fixture='{"type":"result","usage":{"input_tokens":2,"cache_creation_input_tokens":593,"cache_read_input_tokens":0,"output_tokens":4,"output_tokens_details":{"thinking_tokens":0},"iterations":[{"input_tokens":99}]},"is_error":false,"result":"grep: 検索します。\n-r: 再帰的に検索します。\n\"quote\""}'
nandakke_claude_exec() {
  print -rl -- "$@" > "$work/claude_args"
  cat > "$work/claude_stdin"
  print -r -- "$fixture"
}
json=$(nandakke_claude_call 'PROMPT TEXT' 'MAN MATERIAL')
st=$?
assert_eq "claude call status" "$st" '0'
args_text=$(cat -- "$work/claude_args")
if [[ $args_text == *$'-p\n--model\nhaiku\n--output-format\njson\n'* ]]; then pass "claude args use print/json/haiku"; else fail "claude args use print/json/haiku" "$args_text"; fi
if [[ $args_text == *$'--setting-sources\n\n--tools\n\n'* ]]; then pass "claude skips user settings and tools"; else fail "claude skips user settings and tools" "$args_text"; fi
if [[ $args_text == *$'--no-session-persistence\n'* ]]; then pass "claude no session persistence"; else fail "claude no session persistence" "$args_text"; fi
assert_eq "claude material via stdin" "$(cat -- "$work/claude_stdin")" 'MAN MATERIAL'
nandakke_claude_parse_json "$json"
assert_eq "claude parse status" "$?" '0'
assert_eq "claude parsed result" "$NANDAKKE_CLAUDE_RESULT" $'grep: 検索します。\n-r: 再帰的に検索します。\n"quote"'
assert_eq "claude token total" "$NANDAKKE_CLAUDE_TOKENS" '599'
assert_eq "claude input tokens" "$NANDAKKE_CLAUDE_INPUT_TOKENS" '595'
assert_eq "claude output tokens" "$NANDAKKE_CLAUDE_OUTPUT_TOKENS" '4'
NANDAKKE_MODEL=sonnet nandakke_claude_args 'p'
if [[ ${reply[(Ie)sonnet]} -gt 0 ]]; then pass "NANDAKKE_MODEL override"; else fail "NANDAKKE_MODEL override" "${reply[*]}"; fi
if nandakke_claude_parse_json '{"is_error":true,"result":"boom"}'; then fail "claude error json rejected" "returned success"; else pass "claude error json rejected"; fi
assert_eq "claude error result" "$NANDAKKE_CLAUDE_ERROR" 'boom'
nandakke_claude_parse_json '{"is_error": false, "usage": {"iterations": [{"input_tokens": 999}], "input_tokens": 3, "output_tokens": 7}, "result": "ok"}'
assert_eq "claude nested usage ignored" "$NANDAKKE_CLAUDE_TOKENS" '10'

# エラーログにコマンド行を書かない
saved_cache=$NANDAKKE_CACHE_DIR
NANDAKKE_CACHE_DIR="$work/cache"
nandakke_report_error 'claude の実行に失敗しました (exit 1)'
assert_eq "error display first line" "${reply[1]}" 'nandakke: claude の実行に失敗しました (exit 1)'
log_content=$(cat -- "$work/cache/last-error.log")
if [[ $log_content == *'claude の実行に失敗しました'* && $log_content != *'BUFFER'* ]]; then
  pass "error log written"
else
  fail "error log written" "$log_content"
fi
NANDAKKE_CACHE_DIR=$saved_cache

if (( failed )); then
  print -r -- "$passed passed, $failed failed"
  exit 1
fi
print -r -- "$passed passed"
exit 0
