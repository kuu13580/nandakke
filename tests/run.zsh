#!/usr/bin/env zsh
emulate -L zsh

root=${${(%):-%x}:A:h:h}
for f in config lexer mask alias man man-open prompt claude ai render paste rewrite widget; do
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
trap 'zmodload zsh/zpty 2>/dev/null; zpty -d 2>/dev/null; rm -rf -- "$work"' EXIT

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

# 秘密のマスキング
mask_case() {
  local label=$1 input=$2
  nandakke_mask_begin
  nandakke_mask_text "$input"
  if [[ $reply[1] == *'<伏せ'* && $reply[1] == *'>'* ]]; then
    pass "$label"
  else
    fail "$label" "$reply[1]"
  fi
}
mask_case "mask mysql -p password" 'mysql -u root -phunter2'
if [[ $reply[1] != *'hunter2'* && $reply[1] == *'mysql -u root -p<伏せ1:パスワード>'* ]]; then pass "mask mysql hides password"; else fail "mask mysql hides password" "$reply[1]"; fi
nandakke_mask_begin
nandakke_mask_text 'curl -u admin:Summer2024! URL'
assert_eq "mask curl -u user:pass" "$reply[1]" 'curl -u admin:<伏せ1:パスワード> URL'
nandakke_mask_begin
nandakke_mask_text 'export DB_PASSWORD=hunter2'
assert_eq "mask password assignment" "$reply[1]" 'export DB_PASSWORD=<伏せ1:パスワード>'
nandakke_mask_begin
nandakke_mask_text 'https://user:pass@host'
assert_eq "mask url password" "$reply[1]" 'https://user:<伏せ1:パスワード>@host'
nandakke_mask_begin
nandakke_mask_text 'curl -H "Authorization: Bearer abc.def"'
assert_eq "mask auth header" "$reply[1]" 'curl -H "Authorization: <伏せ1:トークン>"'
nandakke_mask_begin
nandakke_mask_text 'echo ghp_1234567890abcdef'
if [[ $reply[1] != *'ghp_'* && $reply[1] == *'<伏せ1:トークン>'* ]]; then pass "mask ghp token"; else fail "mask ghp token" "$reply[1]"; fi
nandakke_mask_begin
nandakke_mask_text 'deploy 8fK2mQ9xLp3Zr7Tb'
assert_eq "mask random-looking token" "$reply[1]" 'deploy <伏せ1:ランダムな値>'
nandakke_mask_begin
nandakke_mask_text 'git show 0123456789abcdef0123456789abcdef01234567'
assert_eq "mask 40 hex hash" "$reply[1]" 'git show <伏せ1:ハッシュ>'
nandakke_mask_begin
nandakke_mask_text 'kubectl create secret generic s --from-literal=password=hunter2'
assert_eq "mask keyword pair inside option" "$reply[1]" 'kubectl create secret generic s --from-literal=password=<伏せ1:パスワード>'
nandakke_mask_begin
nandakke_mask_text 'curl "https://h/v1?api_key=AbC123&page=2"'
assert_eq "mask keyword pair in url query" "$reply[1]" 'curl "https://h/v1?api_key=<伏せ1:パスワード>&page=2"'
nandakke_mask_begin
nandakke_mask_text 'aws configure set aws_secret_access_key wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY'
assert_eq "mask value after secret name" "$reply[1]" 'aws configure set aws_secret_access_key <伏せ1:トークン>'

for not_secret in 'mkdir -p dir' 'ssh -p 22 host' 'nginx:1.25-alpine' 'IMG_2034.jpg' '/usr/local/bin/foo' 'v1.2.3' 'feature/ABC-123' 'grep password file.txt' 'kubectl get secret mysecret' 'sort --sort-key=3 x'; do
  nandakke_mask_begin
  nandakke_mask_text "$not_secret"
  if [[ $reply[1] == "$not_secret" && $NANDAKKE_MASK_COUNT == 0 ]]; then
    pass "not masked: $not_secret"
  else
    fail "not masked: $not_secret" "$reply[1] count=$NANDAKKE_MASK_COUNT"
  fi
done

nandakke_mask_begin
nandakke_mask_text 'export DB_PASSWORD=hunter2 && mysql -u root -phunter2'
assert_eq "same value same marker" "$reply[1]" 'export DB_PASSWORD=<伏せ1:パスワード> && mysql -u root -p<伏せ1:パスワード>'
assert_eq "masked distinct count" "$NANDAKKE_MASK_COUNT" '1'
marker='<伏せ1:パスワード>'
nandakke_mask_restore "mysql -u root -p${marker}"
assert_eq "restore command" "$reply[1]" 'mysql -u root -phunter2'
nandakke_mask_restore "パスワード ${marker} と ${marker} を使う"
assert_eq "restore explanation twice" "$reply[1]" 'パスワード hunter2 と hunter2 を使う'
nandakke_mask_restore 'mysql -u root -p'
assert_eq "restore when marker removed" "$reply[1]" 'mysql -u root -p'
if nandakke_mask_has_leftover 'mysql -u root -p'; then fail "removed marker is not leftover" "detected"; else pass "removed marker is not leftover"; fi
nandakke_mask_restore "mysql -u root -p${marker} --token=<伏せ9:トークン>"
if [[ $reply[1] == *'hunter2'* ]] && nandakke_mask_has_leftover "$reply[1]"; then pass "unknown marker detected after restore"; else fail "unknown marker detected after restore" "$reply[1]"; fi
nandakke_mask_restore 'mysql -p<伏せ1:パスワード'
if nandakke_mask_has_leftover "$reply[1]"; then pass "broken marker detected"; else fail "broken marker detected" "$reply[1]"; fi
nandakke_mask_restore 'mysql -p伏せ1:パスワード>'
if nandakke_mask_has_leftover "$reply[1]"; then pass "broken marker without angle bracket detected"; else fail "broken marker without angle bracket detected" "$reply[1]"; fi

nandakke_build_explain_prompt 'mysql -u root -phunter2' 'mysql -u root -phunter2 --ssl' ''
if [[ $reply[1] != *'hunter2'* && $reply[1] == *'<伏せ1:パスワード>'* && $reply[1] == *'--ssl'* ]]; then
  pass "explain prompt masks command and alias expansion"
else
  fail "explain prompt masks command and alias expansion" "$reply[1]"
fi
nandakke_build_explain_prompt 'mysql -u root -phunter2' '' '-phunter2'
if [[ $reply[1] != *'hunter2'* && $reply[1] == *'オプション -p<伏せ1:パスワード>'* ]]; then
  pass "explain prompt masks option value"
else
  fail "explain prompt masks option value" "$reply[1]"
fi
nandakke_build_rewrite_prompt rewrite 'mysql -u root -phunter2' 'mysql -u root -phunter2' 'データベースも'
if [[ $reply[1] != *'hunter2'* && $reply[1] == *'<伏せ1:パスワード>'* ]]; then
  pass "rewrite prompt masks command"
else
  fail "rewrite prompt masks command" "$reply[1]"
fi
nandakke_build_rewrite_prompt generate '' '' 'echo ghp_1234567890abcdef'
if [[ $reply[1] != *'ghp_'* && $reply[1] == *'<伏せ1:トークン>'* ]]; then
  pass "generate prompt masks desire"
else
  fail "generate prompt masks desire" "$reply[1]"
fi
if [[ $NANDAKKE_SYSTEM_PROMPT == *'目印'* && $NANDAKKE_REWRITE_SYSTEM_PROMPT == *'目印'* ]]; then
  pass "system prompts mention markers"
else
  fail "system prompts mention markers" "missing"
fi

NANDAKKE_CLAUDE_TOKENS=10
NANDAKKE_CLAUDE_INPUT_TOKENS=8
NANDAKKE_CLAUDE_OUTPUT_TOKENS=2
NANDAKKE_MAN_SOURCES=()
NANDAKKE_MASK_COUNT=2
nandakke_render_lines '説明'
if [[ ${reply[-1]} == '伏せて送った値: 2 件' ]]; then pass "render shows mask count"; else fail "render shows mask count" "${reply[*]}"; fi
NANDAKKE_MASK_COUNT=0
nandakke_render_lines '説明'
if [[ ${reply[-1]} != '伏せて送った値'* ]]; then pass "render hides zero mask count"; else fail "render hides zero mask count" "${reply[*]}"; fi
nandakke_mask_begin

# オプションの判定
nandakke_lex_option_at_cursor 'ls -la' 3
assert_array "option at cursor" '-la'
if nandakke_lex_option_at_cursor 'ls -la' 2; then fail "space not option" "$reply[1]"; else pass "space not option"; fi
if nandakke_lex_option_at_cursor 'ls -la' 6; then fail "end of line not option" "$reply[1]"; else pass "end of line not option"; fi
if nandakke_lex_option_at_cursor 'grep foo' 5; then fail "argument not option" "$reply[1]"; else pass "argument not option"; fi

# カーソル位置のコマンド
nandakke_lex_command_at_cursor 'cat f | grep x | head -n 2' 10
assert_array "command at cursor pipeline" 'grep'
nandakke_lex_command_at_cursor 'cat f | grep x | head -n 2' 23
assert_array "command at cursor later option" 'head'
nandakke_lex_command_at_cursor 'cat f | grep x | head -n 2' 26
assert_array "command at cursor end of line" 'head'
nandakke_lex_command_at_cursor $'echo foo\\\nbar | cat' 10
assert_array "command at cursor line continuation" 'echo'
nandakke_lex_command_at_cursor $'echo foo\\\nbar | cat' 17
assert_array "command at cursor after line continuation" 'cat'
nandakke_lex_command_at_cursor 'git log --oneline | head' 5
assert_array "command at cursor subcommand" $'git\tlog'
alias g='git'
nandakke_lex_command_at_cursor 'g log --oneline | head' 4
assert_array "command at cursor alias" $'git\tlog'
unalias g 2>/dev/null

# man の検索対象オプションとパターン
nandakke_man_option_at_cursor 'grep -r foo' 6
assert_array "man option short" '-r'
nandakke_man_option_at_cursor 'grep -rn foo' 6
assert_array "man option bundled first" '-r'
nandakke_man_option_at_cursor 'grep -rn foo' 7
assert_array "man option bundled second" '-n'
nandakke_man_option_at_cursor 'grep --include=GLOB foo' 8
assert_array "man option long with value" '--include'
nandakke_man_option_at_cursor 'grep --include=GLOB foo' 17
assert_array "man option long cursor in value" '--include'
nandakke_man_option_at_cursor 'grep -5 foo' 6
assert_array "man option numeric" '-5'
if nandakke_man_option_at_cursor 'grep foo' 6; then fail "man option argument" "$reply[1]"; else pass "man option argument"; fi
nandakke_man_option_search_pattern '-r'
pat=$reply[1]
if [[ '       -r, --recursive' =~ $pat ]]; then pass "search pattern matches -r definition"; else fail "search pattern matches -r definition" "$pat"; fi
if [[ '       --recursive' =~ $pat ]]; then fail "search pattern ignores --recursive" "$pat"; else pass "search pattern ignores --recursive"; fi
nandakke_man_option_search_pattern '-n'
pat=$reply[1]
if [[ '       -n, --line-number' =~ $pat ]]; then pass "search pattern matches bundled char"; else fail "search pattern matches bundled char" "$pat"; fi
nandakke_man_option_search_pattern '--include'
pat=$reply[1]
if [[ '       --include=GLOB' =~ $pat ]]; then pass "search pattern matches long option"; else fail "search pattern matches long option" "$pat"; fi
nandakke_man_option_search_pattern '-5'
pat=$reply[1]
if [[ '       -5' =~ $pat ]]; then pass "search pattern matches numeric option"; else fail "search pattern matches numeric option" "$pat"; fi
nandakke_man_search_pattern_matches $'       -n, --line-number\n' '^[[:space:]]*-n([^[:alnum:]-]|$)'
if (( $? == 0 )); then pass "search pattern matches page text"; else fail "search pattern matches page text" "not matched"; fi
if nandakke_man_search_pattern_matches $'       -n, --line-number\n' '^[[:space:]]*-z([^[:alnum:]-]|$)'; then
  fail "search pattern rejects missing explanation" "matched"
else
  pass "search pattern rejects missing explanation"
fi

# コメント行の除去
nandakke_lex_strip_comment_lines $'echo a\n# note\nls # inline'
assert_eq "strip comment lines" "$reply[1]" $'echo a\nls # inline'

# キー割り当て
key=$(zsh -f -c "zmodload zsh/zle; source ${(q)root}/nandakke.zsh; bindkey '^M'")
assert_eq "default enter binding" "$key" '"^M" nandakke-rewrite'
key=$(zsh -f -c "zmodload zsh/zle; source ${(q)root}/nandakke.zsh; bindkey '^J'")
assert_eq "default ctrl-j untouched" "$key" '"^J" accept-line'
key=$(zsh -f -c "zmodload zsh/zle; source ${(q)root}/nandakke.zsh; bindkey '^[h'")
assert_eq "default alt-h binding" "$key" '"^[h" nandakke-man'
key=$(zsh -f -c "zmodload zsh/zle; source ${(q)root}/nandakke.zsh; bindkey '^[H'")
assert_eq "default alt-shift-h binding" "$key" '"^[H" nandakke-man'
key=$(NANDAKKE_NO_DEFAULT_KEYS=1 zsh -f -c "zmodload zsh/zle; source ${(q)root}/nandakke.zsh; bindkey '^M'")
assert_eq "no default keys leaves enter" "$key" '"^M" accept-line'
key=$(NANDAKKE_NO_DEFAULT_KEYS=1 zsh -f -c "zmodload zsh/zle; source ${(q)root}/nandakke.zsh; bindkey '^[h'")
assert_eq "no default keys leaves alt-h" "$key" '"^[h" run-help'

# プロンプト
nandakke_build_explain_prompt 'ls -la' '' '-la'
if [[ $reply[1] == *'オプション -la'* ]]; then pass "prompt focuses option"; else fail "prompt focuses option" "$reply[1]"; fi
nandakke_build_explain_prompt 'ls -la' '' ''
if [[ $reply[1] == *'1行ずつ'* ]]; then pass "prompt explains parts"; else fail "prompt explains parts" "$reply[1]"; fi

# # の書き換え・生成の判定
check_rewrite() {
  local label=$1 buf=$2 expect=$3 want_cmd=${4:-} want_desire=${5:-}
  nandakke_paste_clear
  if nandakke_rewrite_analyze "$buf"; then
    if [[ $expect == none ]]; then
      fail "$label" "expected none, got $NANDAKKE_REWRITE_MODE"
    elif [[ $NANDAKKE_REWRITE_MODE != $expect || $NANDAKKE_REWRITE_COMMAND != "$want_cmd" || $NANDAKKE_REWRITE_DESIRE != "$want_desire" ]]; then
      fail "$label" "got mode=$NANDAKKE_REWRITE_MODE cmd=[$NANDAKKE_REWRITE_COMMAND] desire=[$NANDAKKE_REWRITE_DESIRE]"
    else
      pass "$label"
    fi
  else
    if [[ $expect == none ]]; then pass "$label"; else fail "$label" "expected $expect, got none"; fi
  fi
}
check_rewrite "rewrite target" 'grep foo # -r も' rewrite 'grep foo' '-r も'
check_rewrite "rewrite option name desire" 'grep -r foo # -w も' rewrite 'grep -r foo' '-w も'
check_rewrite "rewrite goal desire" 'grep -r foo # .ts だけ、行番号も' rewrite 'grep -r foo' '.ts だけ、行番号も'
check_rewrite "rewrite remove desire" 'grep -r foo # -r いらない' rewrite 'grep -r foo' '-r いらない'
check_rewrite "rewrite replace desire" 'grep -r foo # 再帰じゃなくてカレントだけ' rewrite 'grep -r foo' '再帰じゃなくてカレントだけ'
check_rewrite "chained rewrite after replacement" 'grep -r foo # -w も' rewrite 'grep -r foo' '-w も'
check_rewrite "generate target" '# .ts だけ' generate '' '.ts だけ'
check_rewrite "generate with leading spaces" '  # ls を詳しく' generate '' 'ls を詳しく'
check_rewrite "quote hash not target" 'echo "#"' none
check_rewrite "single quote hash not target" "echo '#'" none
check_rewrite "url hash not target" 'curl https://x/#frag' none
check_rewrite "escaped hash not target" 'echo \#' none
check_rewrite "hash in word not target" 'echo hi#notcomment' none
check_rewrite "multiline not target" $'echo a\nls # d' none
check_rewrite "heredoc not target" $'cat <<EOF\n# comment\nEOF' none
check_rewrite "empty comment not target" 'echo hi #   ' none
check_rewrite "quoted hash with comment" 'echo "a # b" # real' rewrite 'echo "a # b"' 'real'
check_rewrite "parameter expansion hash" 'echo ${#var} # hi' rewrite 'echo ${#var}' 'hi'

# 貼り付けたコメントの判定
nandakke_paste_clear
nandakke_paste_record_text 'grep foo # -r も'
if nandakke_rewrite_analyze 'grep foo # -r も'; then
  fail "pasted comment excluded" "handled as $NANDAKKE_REWRITE_MODE"
else
  pass "pasted comment excluded"
fi
if nandakke_rewrite_analyze 'grep bar # -r も'; then
  fail "pasted comment stays excluded after command edit" "handled as $NANDAKKE_REWRITE_MODE"
else
  pass "pasted comment stays excluded after command edit"
fi
if nandakke_rewrite_analyze 'grep foo # -r も more' && [[ $NANDAKKE_REWRITE_MODE == rewrite && $NANDAKKE_REWRITE_DESIRE == '-r も more' ]]; then
  pass "comment manually extended is target"
else
  fail "comment manually extended is target" "mode=$NANDAKKE_REWRITE_MODE desire=[$NANDAKKE_REWRITE_DESIRE]"
fi
if nandakke_rewrite_analyze 'grep foo # 別の希望' && [[ $NANDAKKE_REWRITE_MODE == rewrite && $NANDAKKE_REWRITE_DESIRE == '別の希望' ]]; then
  pass "pasted comment rewritten is target"
else
  fail "pasted comment rewritten is target" "mode=$NANDAKKE_REWRITE_MODE desire=[$NANDAKKE_REWRITE_DESIRE]"
fi
nandakke_paste_clear
nandakke_paste_record_text 'grep foo'
if nandakke_rewrite_analyze 'grep foo # -r も' && [[ $NANDAKKE_REWRITE_MODE == rewrite ]]; then
  pass "comment added after paste is target"
else
  fail "comment added after paste is target" "mode=$NANDAKKE_REWRITE_MODE"
fi
nandakke_paste_clear
nandakke_paste_record_text 'echo hi # pasted'
nandakke_paste_clear
if nandakke_rewrite_analyze 'echo hi # pasted' && [[ $NANDAKKE_REWRITE_MODE == rewrite ]]; then
  pass "paste record cleared for next line"
else
  fail "paste record cleared for next line" "mode=$NANDAKKE_REWRITE_MODE"
fi
nandakke_paste_clear
nandakke_paste_record_text 'echo hi # pasted'
BUFFER=''
_nandakke_zle_line_pre_redraw
if nandakke_rewrite_analyze 'echo hi # pasted' && [[ $NANDAKKE_REWRITE_MODE == rewrite ]]; then
  pass "paste record cleared after buffer edit"
else
  fail "paste record cleared after buffer edit" "mode=$NANDAKKE_REWRITE_MODE"
fi
unset BUFFER
nandakke_paste_clear
nandakke_paste_record_text 'echo hi # pasted'
_nandakke_zle_line_init
if nandakke_rewrite_analyze 'echo hi # pasted' && [[ $NANDAKKE_REWRITE_MODE == rewrite ]]; then
  pass "paste record cleared by line init"
else
  fail "paste record cleared by line init" "mode=$NANDAKKE_REWRITE_MODE"
fi
nandakke_paste_clear
nandakke_paste_record_text 'grep foo # list'
if nandakke_rewrite_analyze 'grep foo # list'; then
  fail "ai returned trailing comment does not retrigger" "handled as $NANDAKKE_REWRITE_MODE"
else
  pass "ai returned trailing comment does not retrigger"
fi
nandakke_paste_clear

# AI 出力の読み取り
nandakke_parse_rewrite_output $'NANDAKKE_COMMAND\ngrep -r foo\nNANDAKKE_EXPLANATION\n-r を足しました。\n別の解釈: foo も再帰。'
assert_eq "rewrite output parse status" "$?" '0'
assert_eq "rewrite output kind command" "$NANDAKKE_REWRITE_KIND" 'command'
assert_eq "rewrite output command" "$NANDAKKE_REWRITE_OUTPUT_COMMAND" 'grep -r foo'
assert_eq "rewrite output explanation" "$NANDAKKE_REWRITE_EXPLANATION" $'-r を足しました。\n別の解釈: foo も再帰。'
nandakke_parse_rewrite_output $'\n\nNANDAKKE_COMMAND\nls -la\nNANDAKKE_EXPLANATION\n詳細を表示します。\n'
assert_eq "rewrite output trim blank edges" "$NANDAKKE_REWRITE_OUTPUT_COMMAND" 'ls -la'
nandakke_parse_rewrite_output $'NANDAKKE_IMPOSSIBLE\nこのコマンドではできません。\n代わりに ls を使ってください。'
assert_eq "impossible output parse status" "$?" '0'
assert_eq "impossible output kind" "$NANDAKKE_REWRITE_KIND" 'impossible'
assert_eq "impossible output explanation" "$NANDAKKE_REWRITE_EXPLANATION" $'このコマンドではできません。\n代わりに ls を使ってください。'
for bad in \
  'こんにちは' \
  $'NANDAKKE_COMMAND\ngrep -r foo' \
  $'NANDAKKE_COMMAND\n\nNANDAKKE_EXPLANATION\n説明' \
  $'NANDAKKE_COMMAND\ngrep -r foo\nNANDAKKE_EXPLANATION\n' \
  $'NANDAKKE_IMPOSSIBLE\n' \
  ''; do
  if nandakke_parse_rewrite_output "$bad"; then
    fail "malformed output rejected" "accepted: $bad"
  else
    pass "malformed output rejected"
  fi
done
assert_eq "malformed output leaves state invalid" "$NANDAKKE_REWRITE_KIND" 'invalid'
if nandakke_parse_rewrite_output $'NANDAKKE_COMMAND\ngrep foo\nbar\nNANDAKKE_EXPLANATION\n説明'; then
  fail "multiline command rejected" "accepted"
else
  pass "multiline command rejected"
fi

# 書き換え・生成のプロンプト
nandakke_build_rewrite_prompt rewrite 'grep foo' 'grep foo' '-r も'
if [[ $reply[1] == *'希望: -r も'* && $reply[1] == *'man や --help の全文'* && $reply[1] == *'別の解釈'* ]]; then
  pass "rewrite prompt includes desire and man note"
else
  fail "rewrite prompt includes desire and man note" "$reply[1]"
fi
nandakke_build_rewrite_prompt generate '' '' 'ls を詳しく'
if [[ $reply[1] == *'希望: ls を詳しく'* && $reply[1] == *'生成'* && $reply[1] != *'man や --help の全文'* ]]; then
  pass "generate prompt has no man note"
else
  fail "generate prompt has no man note" "$reply[1]"
fi

# 直後の Enter 破棄
assert_eq "enter suppress default seconds" "$NANDAKKE_ENTER_SUPPRESS_SECONDS" '0.3'
_nandakke_rewrite_guard_until=100.3
if nandakke_rewrite_enter_suppressed 100.0 && nandakke_rewrite_enter_suppressed 100.3 && ! nandakke_rewrite_enter_suppressed 100.31; then
  pass "enter suppressed within 0.3 seconds"
else
  fail "enter suppressed within 0.3 seconds" "guard=$_nandakke_rewrite_guard_until"
fi
_nandakke_rewrite_guard_until=0
if nandakke_rewrite_enter_suppressed 100.0; then
  fail "enter allowed without guard" "suppressed"
else
  pass "enter allowed without guard"
fi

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
nandakke_claude_args 'p' "$NANDAKKE_REWRITE_SYSTEM_PROMPT"
if [[ ${reply[(Ie)$NANDAKKE_REWRITE_SYSTEM_PROMPT]} -gt 0 ]]; then pass "claude args use custom system prompt"; else fail "claude args use custom system prompt" "${reply[*]}"; fi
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

# 擬似端末での統合テスト
zmodload zsh/zpty 2>/dev/null
mkdir -p "$work/bin" "$work/home" "$work/cache"
cat > "$work/bin/grep" <<SH
#!/bin/sh
printf '%s\n' "RAN \$*" >> "$work/grep_ran"
case "\$*" in
  *pasted*) printf '%s\n' "PASTED OUTPUT" ;;
  *) printf '%s\n' "GREP OUTPUT" ;;
esac
SH
chmod +x "$work/bin/grep"
cat > "$work/bin/ls" <<SH
#!/bin/sh
printf '%s\n' "RAN \$*" >> "$work/ls_ran"
printf '%s\n' "LS FAKE"
SH
chmod +x "$work/bin/ls"
cat > "$work/bin/man" <<SH
#!/bin/sh
printf '%s\n' "\$1" >> "$work/pty_man_calls"
case "\$1" in
  grep)
    printf 'FAKE MAN %s\n' "\$1"
    printf '       -r, --recursive\n'
    printf '       -n, --line-number\n'
    ;;
  head|git|git-log|cat) printf 'FAKE MAN %s\n' "\$1" ;;
  *) exit 1 ;;
esac
SH
chmod +x "$work/bin/man"
cat > "$work/fake_claude" <<SH
#!/bin/sh
cat > "$work/claude_stdin"
printf '%s\n' "\$@" > "$work/claude_pty_args"
printf 'call\n' >> "$work/claude_calls"
case "\$*" in
  *キャンセル*)
    sleep 5
    result='NANDAKKE_COMMAND\ngrep -r foo\nNANDAKKE_EXPLANATION\n-r を足しました。'
    ;;
  *'希望: ls を詳しく'*)
    result='NANDAKKE_COMMAND\nls -la\nNANDAKKE_EXPLANATION\n詳細を表示します。'
    ;;
  *'希望: 接続先も'*)
    result='NANDAKKE_COMMAND\nmysql -u root -p<伏せ1:パスワード> db\nNANDAKKE_EXPLANATION\nパスワード <伏せ1:パスワード> を使います。'
    ;;
  *'希望: 不明な目印'*)
    result='NANDAKKE_COMMAND\nmysql -u root -p<伏せ9:トークン>\nNANDAKKE_EXPLANATION\n書き換えです。'
    ;;
  *mysql*)
    result='mysql: MySQL クライアントです。\n-p: パスワード <伏せ1:パスワード> を指定します。'
    ;;
  *)
    result='NANDAKKE_COMMAND\ngrep -r foo\nNANDAKKE_EXPLANATION\n-r を足しました。'
    ;;
esac
printf '{"type":"result","usage":{"input_tokens":10,"output_tokens":5},"is_error":false,"result":"%s"}\n' "\$result"
SH
chmod +x "$work/fake_claude"

pty_out=''
pty_buf=''
pty_read_until() {
  local name=$1 pattern=$2 timeout=${3:-5}
  local buf='' chunk clean now deadline
  _nandakke_now_seconds
  now=$reply[1]
  deadline=$(( now + timeout ))
  while :; do
    while zpty -r -t "$name" chunk 2>/dev/null; do
      buf+=$chunk
    done
    nandakke_strip_control_chars "$buf"
    clean=$reply[1]
    if [[ $clean == *$pattern* ]]; then
      pty_out=$clean
      pty_buf=$buf
      return 0
    fi
    _nandakke_now_seconds
    now=$reply[1]
    if (( now > deadline )); then
      pty_out=$clean
      pty_buf=$buf
      return 1
    fi
    sleep 0.02
  done
}
pty_drain() {
  local name=$1 chunk
  while zpty -r -t "$name" chunk 2>/dev/null; do :; done
}
pty_write() {
  zpty -w -n "$1" "$2"
}

zsh_bin=$(whence -p zsh)
cat > "$work/bin/less" <<SH
#!/usr/bin/env zsh
printf '%s\n' "\$*" >> "$work/less_calls"
local content=\$(cat)
printf '%s\n' "\$content" > "$work/less_content"
print -r -- "FAKE LESS OPEN \$*"
local key=''
while true; do
  read -r -k 1 key </dev/tty || break
  [[ \$key == q ]] && break
done
print -r -- "FAKE LESS CLOSED"
SH
chmod +x "$work/bin/less"
pty_name=ndkpty
pty_cmd="env PS1='NDK> ' HOME=$work/home LANG=C.UTF-8 TERM=xterm-256color NANDAKKE_ENTER_SUPPRESS_SECONDS=2 NANDAKKE_CLAUDE_BIN=$work/fake_claude NANDAKKE_CACHE_DIR=$work/cache PATH=$work/bin:$work/other:/usr/bin:/bin $zsh_bin -f"
if zpty -b "$pty_name" "$pty_cmd"; then
  pty_read_until "$pty_name" 'NDK> ' 5 >/dev/null 2>&1 || true
  pty_write "$pty_name" "source ${(q)root}/nandakke.zsh; NANDAKKE_PACKAGED_DIRS=($work/bin); print -r -- \"NDK\"'_READY'"$'\n'
  if pty_read_until "$pty_name" 'NDK_READY' 5; then
    pass "pty shell sourced nandakke"
  else
    fail "pty shell sourced nandakke" "$pty_out"
  fi

  pty_drain "$pty_name"
  pty_write "$pty_name" 'grep foo # -r も'$'\r\r'
  if pty_read_until "$pty_name" 'grep -r foo' 5 && [[ $pty_out == *'-r を足しました。'* && $pty_out == *'トークン数: 15'* ]]; then
    pass "pty rewrite replaces input and shows explanation"
  else
    fail "pty rewrite replaces input and shows explanation" "$pty_out"
  fi
  if [[ ! -f "$work/grep_ran" ]]; then
    pass "pty rewritten command is not executed"
  else
    fail "pty rewritten command is not executed" "$(cat -- "$work/grep_ran")"
  fi
  if grep -q 'FAKE MAN grep' "$work/claude_stdin"; then
    pass "pty rewrite passes man material"
  else
    fail "pty rewrite passes man material" "$(cat -- "$work/claude_stdin")"
  fi
  sleep 0.1
  pty_drain "$pty_name"
  pty_write "$pty_name" $'\r'
  sleep 0.2
  if [[ ! -f "$work/grep_ran" ]] && [[ $(wc -l < "$work/claude_calls") == 1 ]]; then
    pass "pty enter right after rewrite is discarded"
  else
    fail "pty enter right after rewrite is discarded" "ran=$(cat -- "$work/grep_ran" 2>/dev/null) calls=$(wc -l < "$work/claude_calls")"
  fi

  pty_drain "$pty_name"
  pty_write "$pty_name" $'\x1f'
  sleep 0.1
  pty_drain "$pty_name"
  pty_write "$pty_name" $'\x0c'
  if pty_read_until "$pty_name" 'grep foo # -r も' 5; then
    pass "pty undo restores original input"
  else
    fail "pty undo restores original input" "$pty_out"
  fi

  pty_drain "$pty_name"
  pty_write "$pty_name" $'\n'
  if pty_read_until "$pty_name" 'GREP OUTPUT' 5; then
    pass "pty ctrl-j executes without rewrite"
  else
    fail "pty ctrl-j executes without rewrite" "$pty_out"
  fi
  if [[ -f "$work/grep_ran" ]] && [[ $(wc -l < "$work/claude_calls") == 1 ]]; then
    pass "pty ctrl-j does not call ai"
  else
    fail "pty ctrl-j does not call ai" "ran=$(cat -- "$work/grep_ran" 2>/dev/null) calls=$(wc -l < "$work/claude_calls")"
  fi

  pty_drain "$pty_name"
  pty_write "$pty_name" '_nandakke_rewrite_guard_until=0'$'\n'
  pty_read_until "$pty_name" 'NDK> ' 3 >/dev/null 2>&1 || true
  rm -f -- "$work/grep_ran"
  pty_drain "$pty_name"
  pty_write "$pty_name" $'\e[200~grep foo # pasted\e[201~'
  sleep 0.2
  pty_write "$pty_name" $'\r'
  if pty_read_until "$pty_name" 'PASTED OUTPUT' 5 && [[ -f "$work/grep_ran" ]] && [[ $(wc -l < "$work/claude_calls") == 1 ]]; then
    pass "pty pasted comment is executed normally"
  else
    fail "pty pasted comment is executed normally" "ran=$(cat -- "$work/grep_ran" 2>/dev/null) calls=$(wc -l < "$work/claude_calls") out=[$pty_out]"
  fi

  pty_read_until "$pty_name" 'NDK> ' 3 >/dev/null 2>&1 || true
  calls_before_cancel=$(wc -l < "$work/claude_calls")
  pty_drain "$pty_name"
  pty_write "$pty_name" 'grep foo # キャンセル'$'\r'
  _nandakke_now_seconds
  cancel_deadline=$(( reply[1] + 3 ))
  while (( $(wc -l < "$work/claude_calls") <= calls_before_cancel )); do
    _nandakke_now_seconds
    (( reply[1] > cancel_deadline )) && break
    sleep 0.02
  done
  sleep 0.4
  pty_write "$pty_name" $'\x03'
  if pty_read_until "$pty_name" '中止しました' 5; then
    pty_drain "$pty_name"
    pty_write "$pty_name" $'\x0c'
    if pty_read_until "$pty_name" 'NDK> grep foo # キャンセル' 5; then
      pass "pty ctrl-c cancels rewrite keeping input"
    else
      fail "pty ctrl-c cancels rewrite keeping input" "$pty_out"
    fi
  else
    fail "pty ctrl-c cancels rewrite keeping input" "$pty_out"
  fi
  pty_write "$pty_name" $'\x15'
  sleep 0.1
  pty_drain "$pty_name"
  calls_before_generation=$(wc -l < "$work/claude_calls")

  pty_write "$pty_name" '# ls を詳しく'$'\r'
  if pty_read_until "$pty_name" 'ls -la' 5 && [[ $pty_out == *'詳細を表示します。'* ]]; then
    pass "pty generation puts command into input"
  else
    fail "pty generation puts command into input" "$pty_out"
  fi
  if [[ ! -f "$work/ls_ran" ]]; then
    pass "pty generated command is not executed"
  else
    fail "pty generated command is not executed" "$(cat -- "$work/ls_ran")"
  fi
  if [[ ! -s "$work/claude_stdin" ]]; then
    pass "pty generation passes no man material"
  else
    fail "pty generation passes no man material" "$(cat -- "$work/claude_stdin")"
  fi
  calls_after_generation=$(wc -l < "$work/claude_calls")
  sleep 0.1
  pty_drain "$pty_name"
  pty_write "$pty_name" $'\r'
  sleep 0.2
  if [[ ! -f "$work/ls_ran" ]] && [[ $(wc -l < "$work/claude_calls") == $calls_after_generation ]]; then
    pass "pty enter right after generation is discarded"
  else
    fail "pty enter right after generation is discarded" "ran=$(cat -- "$work/ls_ran" 2>/dev/null) calls=$(wc -l < "$work/claude_calls") want=$calls_after_generation"
  fi

  pty_write "$pty_name" $'\x15'
  sleep 0.1
  pty_drain "$pty_name"
  rm -f -- "$work/less_calls" "$work/less_content" "$work/pty_man_calls"
  pty_write "$pty_name" 'grep -rn foo'
  sleep 0.15
  pty_write "$pty_name" $'\x02\x02\x02\x02\x02'
  sleep 0.1
  pty_write "$pty_name" $'\x1bh'
  if pty_read_until "$pty_name" 'FAKE LESS OPEN' 5; then
    less_line=$(<"$work/less_calls")
    if [[ $less_line == *'-p ^[[:space:]]{7}-n([^[:alnum:]-]|$)'* ]]; then
      pass "pty alt-h passes option search pattern"
    else
      fail "pty alt-h passes option search pattern" "$less_line"
    fi
    if grep -q '^grep$' "$work/pty_man_calls" && [[ $(<"$work/less_content") == *'FAKE MAN grep'* ]]; then
      pass "pty alt-h opens cursor command man"
    else
      fail "pty alt-h opens cursor command man" "man=$(cat -- "$work/pty_man_calls") content=$(cat -- "$work/less_content")"
    fi
  else
    fail "pty alt-h opens man pager" "$pty_out"
  fi
  pty_write "$pty_name" 'q'
  if pty_read_until "$pty_name" 'FAKE LESS CLOSED' 5; then
    pass "pty alt-h closes pager with q"
  else
    fail "pty alt-h closes pager with q" "$pty_out"
  fi
  sleep 0.1
  pty_drain "$pty_name"
  pty_write "$pty_name" 'X'
  pty_write "$pty_name" $'\x0c'
  if pty_read_until "$pty_name" 'grep -rXn foo' 5; then
    pass "pty alt-h restores buffer and cursor"
  else
    fail "pty alt-h restores buffer and cursor" "$pty_out"
  fi
  pty_write "$pty_name" $'\x15'
  sleep 0.1
  pty_drain "$pty_name"

  rm -f -- "$work/less_calls" "$work/less_content"
  pty_write "$pty_name" 'grep foo'
  sleep 0.1
  pty_write "$pty_name" $'\x1bh'
  if pty_read_until "$pty_name" 'FAKE LESS OPEN' 5; then
    less_line=$(<"$work/less_calls")
    if [[ $less_line == *'-p '* ]]; then
      fail "pty alt-h opens top when not on option" "$less_line"
    else
      pass "pty alt-h opens top when not on option"
    fi
  else
    fail "pty alt-h opens top when not on option" "$pty_out"
  fi
  pty_write "$pty_name" 'q'
  pty_read_until "$pty_name" 'FAKE LESS CLOSED' 5 >/dev/null 2>&1 || true
  sleep 0.1
  pty_drain "$pty_name"
  pty_write "$pty_name" $'\x15'
  sleep 0.1
  pty_drain "$pty_name"

  rm -f -- "$work/less_calls" "$work/less_content"
  pty_write "$pty_name" 'grep -z foo'
  sleep 0.1
  pty_write "$pty_name" $'\x02\x02\x02\x02\x02'
  sleep 0.1
  pty_write "$pty_name" $'\x1bh'
  if pty_read_until "$pty_name" 'FAKE LESS OPEN' 5; then
    less_line=$(<"$work/less_calls")
    if [[ $less_line == *'-p '* ]]; then
      fail "pty alt-h opens man when explanation not found" "$less_line"
    else
      pass "pty alt-h opens man when explanation not found"
    fi
  else
    fail "pty alt-h opens man when explanation not found" "$pty_out"
  fi
  pty_write "$pty_name" 'q'
  pty_read_until "$pty_name" 'FAKE LESS CLOSED' 5 >/dev/null 2>&1 || true
  sleep 0.1
  pty_drain "$pty_name"
  pty_write "$pty_name" $'\x15'
  sleep 0.1
  pty_drain "$pty_name"

  rm -f -- "$work/script_marker" "$work/less_calls" "$work/pty_man_calls"
  pty_write "$pty_name" 'myscript -x'
  sleep 0.1
  pty_write "$pty_name" $'\x1bh'
  if pty_read_until "$pty_name" 'man も --help も見つかりません' 5; then
    if [[ ! -f "$work/script_marker" && ! -f "$work/less_calls" ]]; then
      pass "pty missing man reports reason without running help"
    else
      fail "pty missing man reports reason without running help" "script=$(cat -- "$work/script_marker" 2>/dev/null) less=$(cat -- "$work/less_calls" 2>/dev/null)"
    fi
  else
    fail "pty missing man reports reason" "$pty_out"
  fi
  pty_write "$pty_name" $'\x15'
  sleep 0.1
  pty_drain "$pty_name"

  rm -f -- "$work/help_marker" "$work/less_calls" "$work/less_content"
  pty_write "$pty_name" 'fakepkg -x'
  sleep 0.1
  pty_write "$pty_name" $'\x1bh'
  if pty_read_until "$pty_name" 'FAKE LESS OPEN' 5; then
    if [[ -f "$work/help_marker" ]] && grep -q 'FAKE HELP OUTPUT' "$work/less_content"; then
      pass "pty missing man opens packaged --help in pager"
    else
      fail "pty missing man opens packaged --help in pager" "content=$(cat -- "$work/less_content")"
    fi
  else
    fail "pty missing man opens packaged --help in pager" "$pty_out"
  fi
  pty_write "$pty_name" 'q'
  pty_read_until "$pty_name" 'FAKE LESS CLOSED' 5 >/dev/null 2>&1 || true
  sleep 0.1
  pty_drain "$pty_name"

  pty_write "$pty_name" $'\x15'
  sleep 0.1
  pty_drain "$pty_name"
  pty_write "$pty_name" '_nandakke_rewrite_guard_until=0'$'\n'
  pty_read_until "$pty_name" 'NDK> ' 3 >/dev/null 2>&1 || true
  pty_drain "$pty_name"
  rm -f -- "$work/claude_pty_args" "$work/claude_stdin" "$work/cache/last-error.log"
  pty_write "$pty_name" 'mysql -u root -phunter2 # 接続先も'$'\r'
  if pty_read_until "$pty_name" '伏せて送った値: 1 件' 5 && [[ $pty_out == *'パスワード hunter2'* && $pty_out == *'mysql -u root -phunter2 db'* ]]; then
    pass "pty rewrite restores command and explanation"
  else
    fail "pty rewrite restores command and explanation" "$pty_out"
  fi
  if [[ -f "$work/claude_pty_args" ]] && ! grep -q 'hunter2' "$work/claude_pty_args" && ! grep -q 'hunter2' "$work/claude_stdin"; then
    pass "pty rewrite sends no secret to claude"
  else
    fail "pty rewrite sends no secret to claude" "args=$(cat -- "$work/claude_pty_args" 2>/dev/null) stdin=$(cat -- "$work/claude_stdin" 2>/dev/null)"
  fi

  pty_write "$pty_name" $'\x15'
  sleep 0.1
  pty_drain "$pty_name"
  pty_write "$pty_name" '_nandakke_rewrite_guard_until=0'$'\n'
  pty_read_until "$pty_name" 'NDK> ' 3 >/dev/null 2>&1 || true
  pty_drain "$pty_name"
  rm -f -- "$work/claude_pty_args" "$work/claude_stdin"
  pty_write "$pty_name" 'mysql -u root -phunter2'
  sleep 0.1
  pty_write "$pty_name" $'\x1be'
  if pty_read_until "$pty_name" '伏せて送った値: 1 件' 5 && [[ $pty_out == *'パスワード hunter2'* ]]; then
    pass "pty explain restores explanation"
  else
    fail "pty explain restores explanation" "$pty_out"
  fi
  if [[ -f "$work/claude_pty_args" ]] && ! grep -q 'hunter2' "$work/claude_pty_args" && ! grep -q 'hunter2' "$work/claude_stdin"; then
    pass "pty explain sends no secret to claude"
  else
    fail "pty explain sends no secret to claude" "args=$(cat -- "$work/claude_pty_args" 2>/dev/null) stdin=$(cat -- "$work/claude_stdin" 2>/dev/null)"
  fi

  pty_write "$pty_name" $'\x15'
  sleep 0.1
  pty_drain "$pty_name"
  pty_write "$pty_name" '_nandakke_rewrite_guard_until=0'$'\n'
  pty_read_until "$pty_name" 'NDK> ' 3 >/dev/null 2>&1 || true
  pty_drain "$pty_name"
  rm -f -- "$work/claude_pty_args" "$work/claude_stdin" "$work/cache/last-error.log"
  pty_write "$pty_name" 'mysql -u root -phunter2 # 不明な目印'$'\r'
  if pty_read_until "$pty_name" '目印を元に戻せない' 5; then
    pty_drain "$pty_name"
    pty_write "$pty_name" $'\x0c'
    if pty_read_until "$pty_name" 'mysql -u root -phunter2 # 不明な目印' 5; then
      pass "pty leftover marker keeps original input"
    else
      fail "pty leftover marker keeps original input" "$pty_out"
    fi
  else
    fail "pty leftover marker reports reason" "$pty_out"
  fi
  if [[ -f "$work/cache/last-error.log" ]] && ! grep -q 'hunter2' "$work/cache/last-error.log" && ! grep -q 'mysql' "$work/cache/last-error.log"; then
    pass "error log has no command or secret"
  else
    fail "error log has no command or secret" "$(cat -- "$work/cache/last-error.log" 2>/dev/null)"
  fi
  pty_write "$pty_name" $'\x15'
  sleep 0.1
  pty_drain "$pty_name"

  zpty -d "$pty_name" 2>/dev/null
else
  fail "pty shell started" "zpty failed"
fi

if (( failed )); then
  print -r -- "$passed passed, $failed failed"
  exit 1
fi
print -r -- "$passed passed"
exit 0
