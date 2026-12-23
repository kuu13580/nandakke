#!/usr/bin/env zsh
emulate -L zsh

root=${${(%):-%x}:A:h:h}
for f in config text lexer alias json claude mask-rules mask man man-open prompt error render ai paste rewrite widget keys; do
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
zmodload zsh/system 2>/dev/null
_nandakke_test_pid=${sysparams[pid]:-0}
trap 'zmodload zsh/zpty 2>/dev/null; zmodload zsh/system 2>/dev/null; if [[ ${sysparams[pid]:-0} == ${_nandakke_test_pid:-0} ]]; then zpty -d 2>/dev/null; rm -rf -- "$work"; fi' EXIT

# 字句解析
nandakke_alias_expand_buffer 'echo "a # b" | grep foo\ bar # comment'
assert_array "lexer tokens" 'echo' '"a # b"' '|' 'grep' 'foo\ bar' '# comment'

# # の判定
check_comment() {
  local label=$1 buf=$2 expect=$3
  if nandakke_lex_split_comment "$buf"; then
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
lex_commands() {
  local -a tokens
  tokens=(${(Z+c+)${1}})
  nandakke_lex_commands_from_tokens "${tokens[@]}"
}
lex_commands 'cat f | grep x | head -n 2'
assert_array "pipeline commands" 'cat' 'grep' 'head'
lex_commands 'git log --oneline | head'
assert_array "pipeline subcommand" 'git'$'\t''log' 'head'
lex_commands 'FOO=1 BAR=2 grep x 2>&1 | tee out > log'
assert_array "pipeline assignments and redirects" 'grep' 'tee'
lex_commands 'git -C /tmp log -5 && ls; pwd'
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
saved_style=$NANDAKKE_STYLE
saved_meta=$NANDAKKE_META
NANDAKKE_STYLE=plain NANDAKKE_META=plain
nandakke_render_lines $'\n結果\n\e[31m赤\e[0m\n'
assert_array "render lines" $'結果\n赤' '出所: grep: man / head: AI だけ' 'トークン数: 123 (入力 100 / 出力 23)'
NANDAKKE_STYLE=$saved_style NANDAKKE_META=$saved_meta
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
NANDAKKE_META=plain
nandakke_render_lines '説明'
if [[ ${reply[-1]} == '伏せて送った値: 2 件' ]]; then pass "render shows mask count"; else fail "render shows mask count" "${reply[*]}"; fi
NANDAKKE_MASK_COUNT=0
nandakke_render_lines '説明'
if [[ ${reply[-1]} != '伏せて送った値'* ]]; then pass "render hides zero mask count"; else fail "render hides zero mask count" "${reply[*]}"; fi
NANDAKKE_META=badge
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
check_rewrite "generate with no space after #" '#ls を詳しく' generate '' 'ls を詳しく'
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
NANDAKKE_STYLE=plain
nandakke_report_error 'claude の実行に失敗しました (exit 1)'
assert_eq "error display first line" "${reply[1]}" 'nandakke: claude の実行に失敗しました (exit 1)'
NANDAKKE_STYLE=$saved_style
log_content=$(cat -- "$work/cache/last-error.log")
if [[ $log_content == *'claude の実行に失敗しました'* && $log_content != *'BUFFER'* ]]; then
  pass "error log written"
else
  fail "error log written" "$log_content"
fi
NANDAKKE_CACHE_DIR=$saved_cache

# vi コマンドモードの Enter
key=$(zsh -f -c "zmodload zsh/zle; source ${(q)root}/nandakke.zsh; bindkey -M vicmd '^M'")
assert_eq "default enter binding vicmd" "$key" '"^M" nandakke-rewrite'
key=$(NANDAKKE_NO_DEFAULT_KEYS=1 zsh -f -c "zmodload zsh/zle; source ${(q)root}/nandakke.zsh; bindkey -M vicmd '^M'")
if [[ $key == *nandakke-rewrite* ]]; then
  fail "no default keys leaves vicmd enter" "$key"
else
  pass "no default keys leaves vicmd enter"
fi

# man のパス・名前の扱い
mkdir -p "$work/pkg" "$work/notpkg"
cat > "$work/pkg/cmd" <<SH
#!/bin/sh
echo ran >> "$work/cmd_marker"
SH
cat > "$work/notpkg/script" <<SH
#!/bin/sh
echo ran >> "$work/script2_marker"
SH
chmod +x "$work/pkg/cmd" "$work/notpkg/script"
printf 'GREP PAGE\n' > "$work/man_page_grep"
: > "$man_calls"
nandakke_man_resolve /usr/bin/grep ''
assert_array "man packaged absolute path uses basename" 'man' 'grep' 'GREP PAGE'
assert_eq "man packaged abs path call" "$(cat -- "$man_calls")" 'grep'
: > "$man_calls"
nandakke_man_resolve /home/u/bin/x ''
assert_array "man non-packaged absolute path AI only" 'AI だけ' '' ''
nandakke_man_resolve ./deploy.sh ''
assert_array "man relative path AI only" 'AI だけ' '' ''
if [[ ! -s $man_calls ]]; then pass "man path not passed to man"; else fail "man path not passed to man" "$(cat -- "$man_calls")"; fi
nandakke_man_resolve --version ''
assert_array "man dash name AI only" 'AI だけ' '' ''
if [[ ! -s $man_calls ]]; then pass "man dash name not passed to man"; else fail "man dash name not passed to man" "$(cat -- "$man_calls")"; fi
saved_packaged=("${NANDAKKE_PACKAGED_DIRS[@]}")
saved_path=$PATH
NANDAKKE_PACKAGED_DIRS=("$work/pkg")
PATH="$work/pkg:$work/notpkg:$PATH"
rm -f -- "$work/script2_marker" "$work/cmd_marker"
nandakke_man_resolve "$work/notpkg/script" ''
assert_array "man absolute non-packaged path AI only" 'AI だけ' '' ''
if [[ ! -f "$work/script2_marker" && ! -s $man_calls ]]; then pass "man non-packaged path neither man nor help"; else fail "man non-packaged path neither man nor help" "marker=$(cat -- "$work/script2_marker" 2>/dev/null) calls=$(cat -- "$man_calls")"; fi
printf 'CMD PAGE\n' > "$work/man_page_cmd"
: > "$man_calls"
nandakke_man_resolve "$work/pkg/cmd" ''
assert_array "man absolute packaged custom path uses basename" 'man' 'cmd' 'CMD PAGE'
NANDAKKE_PACKAGED_DIRS=("${saved_packaged[@]}")
PATH=$saved_path
rm -f -- "$work/man_page_grep" "$work/man_page_cmd"

# ラッパー・予約語の読み飛ばし
lex_commands 'sudo apt install x'
assert_array "wrapper sudo" 'apt'
lex_commands 'env FOO=1 make'
assert_array "wrapper env" 'make'
lex_commands 'nohup cmd'
assert_array "wrapper nohup" 'cmd'
lex_commands 'time cmd'
assert_array "wrapper time" 'cmd'
lex_commands 'xargs grep'
assert_array "wrapper xargs" 'grep'
lex_commands 'timeout 5 curl x'
assert_array "wrapper timeout" 'curl'
lex_commands 'for f in *; do rm $f; done'
assert_array "reserved for/do" 'rm'
lex_commands 'if true; then grep x f; else head f; fi'
assert_array "reserved if/then/else/fi" 'true' 'grep' 'head'
alias g='git'
nandakke_alias_expand_buffer 'sudo g log'
assert_array "alias expansion after wrapper" 'sudo' 'git' 'log'
unalias g 2>/dev/null
: > "$man_calls"
printf 'GREP PAGE\n' > "$work/man_page_grep"
printf 'SUDO PAGE\n' > "$work/man_page_sudo"
nandakke_man_gather 'sudo grep x'
reply=("${NANDAKKE_MAN_SOURCES[@]}")
assert_array "man gather wrapper inner command" 'grep: man'
if [[ $(cat -- "$man_calls") == 'grep' ]]; then pass "man gather does not use wrapper man"; else fail "man gather does not use wrapper man" "$(cat -- "$man_calls")"; fi
: > "$man_calls"
nandakke_man_gather 'for f in *; do grep x $f; done'
reply=("${NANDAKKE_MAN_SOURCES[@]}")
assert_array "man gather reserved inner command" 'grep: man'
nandakke_mask_begin
nandakke_mask_text 'sudo mysql -u root -psecret'
if [[ $reply[1] == 'sudo mysql -u root -p<伏せ1:パスワード>' ]]; then pass "mask password command after wrapper"; else fail "mask password command after wrapper" "$reply[1]"; fi
rm -f -- "$work/man_page_grep" "$work/man_page_sudo"

# BSD man の太字 (文字\b文字)
printf 'g\bgr\bre\be _\bx\n' > "$work/man_page_overstrike"
nandakke_man_get_page overstrike
assert_eq "man strips bold overstrike" "$reply[1]" 'gre x'
# curl の man (約 28 万文字) 程度でも待たせない
{ repeat 6000 print -r -- $'       -r, --recursive\b\b  Read all files under each directory, recursively.' } > "$work/man_page_bigpage"
_big_start=$EPOCHREALTIME
nandakke_man_get_page bigpage
if (( EPOCHREALTIME - _big_start < 3 )); then pass "man large page is fast"; else fail "man large page is fast" "$(( EPOCHREALTIME - _big_start ))s"; fi
rm -f -- "$work/man_page_overstrike"

# カーソル位置のコマンド (区切り直前)
nandakke_lex_command_at_cursor 'ls a| grep a' 4
assert_array "command at cursor before pipe" 'ls'
nandakke_lex_command_at_cursor 'ls a | grep a' 5
assert_array "command at cursor before spaced pipe" 'ls'
nandakke_lex_command_at_cursor 'ls a | grep a' 6
assert_array "command at cursor after pipe" 'grep'
nandakke_lex_command_at_cursor $'echo a\nls b' 7
assert_array "command at cursor after newline" 'ls'

# Alt+H の語の直後のオプション
nandakke_man_option_at_cursor 'grep -r' 7
assert_array "man option after short option" '-r'
nandakke_man_option_at_cursor 'grep -rn' 8
assert_array "man option after bundled option" '-n'
if nandakke_lex_option_at_cursor 'grep -r' 7; then fail "explain option at end stays off" "$reply[1]"; else pass "explain option at end stays off"; fi

# マスキング: 複数行・未閉じ引用符・継続行
nandakke_mask_begin
nandakke_mask_text $'for i in 1 2\ndo\n echo $i\ndone'
assert_eq "mask preserves multiline newlines" "$reply[1]" $'for i in 1 2\ndo\n echo $i\ndone'
nandakke_mask_begin
nandakke_mask_text $'ls # c1\ngrep x'
assert_eq "mask preserves comment newline" "$reply[1]" $'ls # c1\ngrep x'
nandakke_mask_begin
nandakke_mask_text 'curl "https://u:pw@host/'
assert_eq "mask unclosed url quote" "$reply[1]" 'curl "https://u:<伏せ1:パスワード>@host/'
nandakke_mask_begin
nandakke_mask_text 'echo "Authorization: Bearer abc'
assert_eq "mask unclosed auth header" "$reply[1]" 'echo "Authorization: <伏せ1:トークン>'
nandakke_mask_begin
nandakke_mask_text $'echo a\\\nb --token xyz; echo ab --token q'
assert_eq "mask continuation and repeated word" "$reply[1]" $'echo a\\\nb --token <伏せ1:トークン>; echo ab --token <伏せ2:トークン>'

# マスキング: 同じ秘密の再出現・部分文字列
nandakke_mask_begin
nandakke_mask_text 'x --token ab && echo ab'
assert_eq "mask same secret second position" "$reply[1]" 'x --token <伏せ1:トークン> && echo <伏せ1:トークン>'
assert_eq "mask same secret count" "$NANDAKKE_MASK_COUNT" '1'
nandakke_mask_begin
nandakke_mask_text 'export API_TOKEN=abc; curl -d abc'
assert_eq "mask same assignment value later" "$reply[1]" 'export API_TOKEN=<伏せ1:トークン>; curl -d <伏せ1:トークン>'
nandakke_mask_begin
nandakke_mask_text 'x --token ab && echo abc'
assert_eq "mask does not replace substring" "$reply[1]" 'x --token <伏せ1:トークン> && echo abc'
nandakke_mask_begin
nandakke_mask_text 'x --token 1'
nandakke_mask_apply_known 'echo <伏せ1:トークン> 1 abc'
assert_eq "mask apply known keeps markers and words" "$reply[1]" 'echo <伏せ1:トークン> <伏せ1:トークン> abc'
nandakke_mask_begin
nandakke_mask_text 'x --token ab'
nandakke_mask_apply_known 'echo abc ab'
assert_eq "mask apply known no substring" "$reply[1]" 'echo abc <伏せ1:トークン>'

# マスキング: 引用符の中・$(...) の中
nandakke_mask_begin
nandakke_mask_text 'sh -c "curl -u user:pass http://x"'
assert_eq "mask inside double quoted command" "$reply[1]" 'sh -c "curl -u user:<伏せ1:パスワード> http://x"'
nandakke_mask_begin
nandakke_mask_text 'sh -c "echo abc" --token abc'
assert_eq "mask same secret inside quoted command" "$reply[1]" 'sh -c "echo <伏せ1:トークン>" --token <伏せ1:トークン>'
nandakke_mask_begin
nandakke_mask_text "ssh h \"curl -H 'Authorization: Bearer abc' x\""
assert_eq "mask inside nested quoted command" "$reply[1]" "ssh h \"curl -H 'Authorization: <伏せ1:トークン>' x\""
nandakke_mask_begin
nandakke_mask_text 'echo $(curl -u a:b http://x)'
assert_eq "mask inside command substitution" "$reply[1]" 'echo $(curl -u a:<伏せ1:パスワード> http://x)'

# マスキング: コメントの中
nandakke_mask_begin
nandakke_mask_text 'ls # ghp_1234567890abcdef'
assert_eq "mask token in comment" "$reply[1]" 'ls # <伏せ1:トークン>'
nandakke_mask_begin
nandakke_mask_text 'curl x # token=hunter2'
assert_eq "mask keyword pair in comment" "$reply[1]" 'curl x # token=<伏せ1:パスワード>'
nandakke_mask_begin
nandakke_mask_text 'ls # deploy 8fK2mQ9xLp3Zr7Tb'
assert_eq "mask random token in comment" "$reply[1]" 'ls # deploy <伏せ1:ランダムな値>'

# マスキング: URL のユーザー名位置のトークン
nandakke_mask_begin
nandakke_mask_text 'https://ghp_1234567890abcdef@github.com/x/y'
assert_eq "mask token-only url username" "$reply[1]" 'https://<伏せ1:トークン>@github.com/x/y'

# マスキング: mysql の -p と sshpass
nandakke_mask_begin
nandakke_mask_text 'mysql -u root -p mydb'
assert_eq "mysql -p separated not password" "$reply[1]" 'mysql -u root -p mydb'
assert_eq "mysql -p separated count" "$NANDAKKE_MASK_COUNT" '0'
nandakke_mask_begin
nandakke_mask_text 'mysql -p -h host'
assert_eq "mysql -p before option not password" "$reply[1]" 'mysql -p -h host'
assert_eq "mysql -p before option count" "$NANDAKKE_MASK_COUNT" '0'
nandakke_mask_begin
nandakke_mask_text 'sshpass -p pass ssh host'
assert_eq "sshpass -p separated still password" "$reply[1]" 'sshpass -p <伏せ1:パスワード> ssh host'

# マスキング: 形と位置の追加
for tok in 'xoxb-abc123' 'xoxp-abc123' 'AIzaSyDummy123' 'glpat-abc123' 'sk_live_abc123' 'sk_test_abc123' 'npm_abc123'; do
  nandakke_mask_begin
  nandakke_mask_text "echo $tok"
  if [[ $reply[1] == 'echo <伏せ1:トークン>' ]]; then pass "mask token shape $tok"; else fail "mask token shape $tok" "$reply[1]"; fi
done
nandakke_mask_begin
nandakke_mask_text 'redis-cli -a hunter2 GET k'
assert_eq "mask redis-cli -a" "$reply[1]" 'redis-cli -a <伏せ1:パスワード> GET k'
nandakke_mask_begin
nandakke_mask_text 'docker login -p hunter2'
assert_eq "mask docker login -p" "$reply[1]" 'docker login -p <伏せ1:パスワード>'
nandakke_mask_begin
nandakke_mask_text 'docker login --password hunter2'
assert_eq "mask docker login --password" "$reply[1]" 'docker login --password <伏せ1:パスワード>'

# claude 応答の JSON 解凍
_nandakke_json_unescape 'line1\u000aline2'
assert_eq "json unescape u000a newline" "$reply[1]" $'line1\nline2'
_nandakke_json_unescape '\ud83d\ude00'
assert_eq "json unescape surrogate pair" "$reply[1]" $'\U0001F600'
_nandakke_json_unescape '\u3042'
assert_eq "json unescape multibyte" "$reply[1]" $'\u3042'

# 一時ファイルと INT trap の復元
_nandakke_make_tempfile
tmp1=$reply[1]
_nandakke_make_tempfile
tmp2=$reply[1]
if [[ -n $tmp1 && -n $tmp2 && $tmp1 != $tmp2 && -f $tmp1 && -f $tmp2 && $tmp1 == *nandakke* ]]; then
  pass "make tempfile creates unique files"
else
  fail "make tempfile creates unique files" "tmp1=[$tmp1] tmp2=[$tmp2]"
fi
rm -f -- "$tmp1" "$tmp2"
trap 'typeset -g _nandakke_test_int=1' INT
print -r -- '#!/bin/sh
cat >/dev/null
printf "%s" "{\"type\":\"result\",\"is_error\":false,\"result\":\"ok\",\"usage\":{\"input_tokens\":1,\"output_tokens\":1}}"' >| "$work/bin/trap_claude"
chmod +x "$work/bin/trap_claude"
NANDAKKE_CLAUDE_BIN="$work/bin/trap_claude" nandakke_ai_call_widget p m >/dev/null 2>&1
trap >| "$work/trap_out"
if [[ $(<"$work/trap_out") == *'_nandakke_test_int'* ]]; then pass "save and restore INT trap"; else fail "save and restore INT trap" "$(<"$work/trap_out")"; fi
trap - INT

# claude のタイムアウト
if (( ${+NANDAKKE_TIMEOUT} )); then pass "timeout default is set"; else fail "timeout default is set" "unset"; fi
assert_eq "timeout default seconds" "${NANDAKKE_TIMEOUT:-}" '60'
cat > "$work/bin/slow_claude" <<SH
#!/bin/sh
sleep 5
SH
chmod +x "$work/bin/slow_claude"
cat > "$work/bin/retry_claude" <<SH
#!/bin/sh
sleep 5
SH
chmod +x "$work/bin/retry_claude"
unfunction nandakke_claude_exec 2>/dev/null
source "$root/lib/claude.zsh"
saved_bin=${NANDAKKE_CLAUDE_BIN:-}
saved_timeout=${NANDAKKE_TIMEOUT:-}
NANDAKKE_CLAUDE_BIN="$work/bin/slow_claude"
NANDAKKE_TIMEOUT=1
t_start=$EPOCHREALTIME
nandakke_claude_call 'p' '' >/dev/null 2>/dev/null
st=$?
t_end=$EPOCHREALTIME
if (( st == 124 )); then pass "claude call timeout status"; else fail "claude call timeout status" "status=$st"; fi
if (( t_end - t_start < 3 )); then pass "claude call timeout returns quickly"; else fail "claude call timeout returns quickly" "elapsed=$(( t_end - t_start ))"; fi
NANDAKKE_CLAUDE_BIN=$saved_bin
NANDAKKE_TIMEOUT=$saved_timeout

# 表示の形式・色・差分
saved_style=$NANDAKKE_STYLE
saved_meta=$NANDAKKE_META
saved_color=$NANDAKKE_COLOR
saved_columns=${COLUMNS:-80}
saved_nocolor=${NO_COLOR-__UNSET__}
saved_seconds=${NANDAKKE_CLAUDE_SECONDS:-0}
saved_sources=("${NANDAKKE_MAN_SOURCES[@]}")
saved_tokens=$NANDAKKE_CLAUDE_TOKENS
saved_input_tokens=$NANDAKKE_CLAUDE_INPUT_TOKENS
saved_output_tokens=$NANDAKKE_CLAUDE_OUTPUT_TOKENS
saved_mask_count=${NANDAKKE_MASK_COUNT:-0}
saved_cache_style=$NANDAKKE_CACHE_DIR

NO_COLOR=1 NANDAKKE_COLOR=always COLUMNS=80
NANDAKKE_STYLE=stack NANDAKKE_META=off
nandakke_render_lines $'curl\tHTTP でデータを転送する\n-fsSL\t-f 失敗 / -s 進捗なし\n|\tcurl の出力を jq に渡す' 'curl -fsSL https://example.com | jq .'
assert_array "style stack" 'curl' '    HTTP でデータを転送する' '-fsSL' '    -f 失敗 / -s 進捗なし' '|' '    curl の出力を jq に渡す'
nandakke_render_lines $'区切りなしの行\ncurl\t説明' 'curl x'
assert_array "style stack tabless line" '区切りなしの行' 'curl' '    説明'

NANDAKKE_STYLE=table NANDAKKE_META=off COLUMNS=80
nandakke_render_lines $'curl\t説明\n-a\tオプション' 'curl -a'
assert_array "style table" 'curl │ 説明' '-a   │ オプション'
COLUMNS=79
nandakke_render_lines $'curl\t説明' 'curl'
assert_array "style table falls back below 80" 'curl' '    説明'

NANDAKKE_STYLE=plain NANDAKKE_META=off COLUMNS=80
nandakke_render_lines $'curl\t説明\n壊れた行' 'curl'
assert_array "style plain" $'curl: 説明\n壊れた行'

NANDAKKE_STYLE=number NANDAKKE_META=off COLUMNS=80
nandakke_render_lines $'curl\t説明1\n-fsSL\t説明2' 'curl -fsSL https://example.com'
assert_array "style number" 'curl -fsSL https://example.com' '1    2' '1 説明1' '2 説明2'
nandakke_render_lines $'存在しない部分\t説明' 'curl -x'
assert_array "style number missing part falls back" '存在しない部分' '    説明'

NANDAKKE_STYLE=stack NANDAKKE_META=off COLUMNS=20
desc_full='あいうえおかきくけこさしすせそたちつてと'
nandakke_render_lines $'x\t'"${desc_full}" 'x'
if (( ${#reply} > 1 )) && [[ ${reply[1]} == 'x' ]]; then
  pass "style stack fullwidth wrap"
else
  fail "style stack fullwidth wrap" "${(j:,:)reply}"
fi
wrap_ok=1
for l in "${reply[@]}"; do
  (( ${(m)#l} <= 20 )) || wrap_ok=0
done
for (( wi=2; wi<=${#reply}; wi++ )); do
  [[ ${reply[wi]} == "    "* ]] || wrap_ok=0
done
if (( wrap_ok )); then pass "style stack fullwidth width limit"; else fail "style stack fullwidth width limit" "${reply[*]}"; fi
COLUMNS=80 NANDAKKE_STYLE=table
nandakke_render_lines $'x\tあいうえおかきくけこさしすせそたちつてとなりぬぬねのたはひふへほまみむめもやゆよ' 'x'
wrap_ok=1
for l in "${reply[@]}"; do
  (( ${(m)#l} <= 80 )) || wrap_ok=0
done
if (( wrap_ok && ${#reply} > 1 )); then pass "style table fullwidth width limit"; else fail "style table fullwidth width limit" "${(j:,:)reply}"; fi

NANDAKKE_COLOR=never
_nandakke_format_tokens 123
assert_eq "tokens under 10000" "$reply[1]" '123 トークン'
_nandakke_format_tokens 9999
assert_eq "tokens 9999" "$reply[1]" '9999 トークン'
_nandakke_format_tokens 10000
assert_eq "tokens 10000" "$reply[1]" '1.0万 トークン'
_nandakke_format_tokens 132000
assert_eq "tokens 132000" "$reply[1]" '13.2万 トークン'
_nandakke_format_tokens 132500
assert_eq "tokens 132500 rounds" "$reply[1]" '13.3万 トークン'

NANDAKKE_STYLE=stack NO_COLOR=1 NANDAKKE_META=badge COLUMNS=80
NANDAKKE_MAN_SOURCES=('curl: man' 'jq: man' 'deploy.sh: AI だけ')
NANDAKKE_CLAUDE_TOKENS=132000
NANDAKKE_CLAUDE_INPUT_TOKENS=100
NANDAKKE_CLAUDE_OUTPUT_TOKENS=23
NANDAKKE_CLAUDE_SECONDS=4.7
NANDAKKE_MASK_COUNT=1
nandakke_render_lines $'curl\tx' 'curl'
assert_eq "meta badge" "${reply[-1]}" '[man curl jq] [AI だけ: deploy.sh] [13.2万 トークン] [4.7 秒] [伏せた値 1]'
NANDAKKE_META=line
nandakke_render_lines $'curl\tx' 'curl'
assert_eq "meta line" "${reply[-1]}" '  man: curl, jq  ·  AI だけ: deploy.sh  ·  13.2万 トークン  ·  4.7 秒  ·  伏せた値 1'
NANDAKKE_META=plain
nandakke_render_lines $'curl\tx' 'curl'
assert_eq "meta plain source" "${reply[-3]}" '出所: curl: man / jq: man / deploy.sh: AI だけ'
assert_eq "meta plain tokens" "${reply[-2]}" 'トークン数: 132000 (入力 100 / 出力 23)'
assert_eq "meta plain mask" "${reply[-1]}" '伏せて送った値: 1 件'
NANDAKKE_META=off
nandakke_render_lines $'curl\tx' 'curl'
assert_eq "meta off count" "${#reply}" '2'
NANDAKKE_META=badge NANDAKKE_MASK_COUNT=0
nandakke_render_lines $'curl\tx' 'curl'
if [[ ${reply[-1]} == *'伏せた値'* ]]; then fail "meta badge hides zero mask" "${reply[-1]}"; else pass "meta badge hides zero mask"; fi
NANDAKKE_MASK_COUNT=1 NANDAKKE_VERBOSE=1
nandakke_render_lines $'curl\tx' 'curl'
if [[ ${reply[-1]} == *'(入力 100 / 出力 23)'* ]]; then pass "meta verbose breakdown"; else fail "meta verbose breakdown" "${reply[-1]}"; fi
unset NANDAKKE_VERBOSE

NANDAKKE_STYLE=stack NANDAKKE_META=off
unset NO_COLOR
NANDAKKE_COLOR=always
nandakke_render_lines $'curl\tx' 'curl'
if [[ ${reply[1]} == *$'\e['* ]]; then pass "color always"; else fail "color always" "${reply[*]}"; fi
NANDAKKE_COLOR=never
nandakke_render_lines $'curl\tx' 'curl'
if [[ ${reply[1]} != *$'\e['* && ${reply[2]} != *$'\e['* ]]; then pass "color never"; else fail "color never" "${reply[*]}"; fi
NANDAKKE_COLOR=always NO_COLOR=1
nandakke_render_lines $'curl\tx' 'curl'
if [[ ${reply[1]} != *$'\e['* && ${reply[2]} != *$'\e['* ]]; then pass "NO_COLOR wins over always"; else fail "NO_COLOR wins over always" "${reply[*]}"; fi
NO_COLOR='' NANDAKKE_COLOR=always
nandakke_render_lines $'curl\tx' 'curl'
if [[ ${reply[1]} == *$'\e['* ]]; then pass "empty NO_COLOR allows color"; else fail "empty NO_COLOR allows color" "${reply[*]}"; fi
NO_COLOR='' NANDAKKE_COLOR=auto
auto_out=$(nandakke_render_lines $'curl\tx' 'curl'; print -r -- "${reply[1]}${reply[2]}")
if [[ $auto_out != *$'\e['* ]]; then pass "color auto no tty"; else fail "color auto no tty" "$auto_out"; fi

NANDAKKE_STYLE=stack NANDAKKE_META=off NO_COLOR='' NANDAKKE_COLOR=always
_nandakke_mask_values=(hunter2)
_nandakke_mask_markers=('<伏せ1:パスワード>')
NANDAKKE_MASK_COUNT=1
nandakke_render_lines $'mysql\thunter2 を使う' 'mysql hunter2'
if [[ ${reply[2]} == *$'\e[4mhunter2'* ]]; then pass "restored value underlined"; else fail "restored value underlined" "${reply[2]}"; fi
NO_COLOR=1 NANDAKKE_COLOR=always
nandakke_render_lines $'mysql\thunter2 を使う' 'mysql hunter2'
if [[ ${reply[2]} != *$'\e['* ]]; then pass "restored value no underline without color"; else fail "restored value no underline without color" "${reply[2]}"; fi

NANDAKKE_STYLE=stack NANDAKKE_META=off NO_COLOR=1 NANDAKKE_CACHE_DIR="$work/cache-style"
nandakke_report_error '失敗しました'
assert_eq "error style cause" "${reply[1]}" '✗ 失敗しました'
assert_eq "error style log" "${reply[2]}" "  ログ $work/cache-style/last-error.log"
nandakke_report_error 'claude の応答がタイムアウトしました (1 秒)'
if [[ ${reply[2]} == *'  ·  待ち時間は NANDAKKE_TIMEOUT で変えられます' ]]; then pass "error timeout hint"; else fail "error timeout hint" "${reply[2]}"; fi
NO_COLOR='' NANDAKKE_COLOR=always
nandakke_report_error '失敗しました'
if [[ ${reply[1]} == *$'\e[31m✗'* && ${reply[2]} == *$'\e[90m'* ]]; then pass "error colors"; else fail "error colors" "${reply[*]}"; fi

NANDAKKE_STYLE=stack NANDAKKE_META=off NO_COLOR=1 NANDAKKE_COLOR=always COLUMNS=80
nandakke_render_rewrite_lines rewrite 'grep -rn foo .' 'grep -n foo **/*.ts' '説明です。' command 1
assert_eq "rewrite diff plain text" "${reply[1]}" '書き換え  grep -rn -n foo . **/*.ts'
assert_eq "rewrite explanation indented" "${reply[2]}" '    説明です。'
assert_eq "rewrite hint" "${reply[3]}" 'Enter で実行 / Ctrl+_ で戻す'
nandakke_mask_begin; nandakke_mask_text 'echo ghp_DemoToken1234567890abcdEF https://x.com/a'
assert_eq "mask token not treated as secret name" "${reply[1]}" 'echo <伏せ1:トークン> https://x.com/a'
# widget では呼び出し側に command という変数がある
() { local command='grep -rn TODO .'; nandakke_render_rewrite_lines rewrite "$command" 'grep -n TODO .' '説明です。' command 1 } 2>/dev/null
assert_eq "rewrite header with caller command var" "${reply[1]}" '書き換え  grep -rn -n TODO .'
NO_COLOR='' NANDAKKE_COLOR=always
nandakke_render_rewrite_lines rewrite 'grep -rn foo .' 'grep -n foo **/*.ts' '説明です。' command 1
if [[ ${reply[1]} == *$'\e[9m\e[31m-rn\e[0m'* && ${reply[1]} == *$'\e[32m-n\e[0m'* && ${reply[1]} == *$'\e[9m\e[31m.\e[0m'* && ${reply[1]} == *$'\e[32m**/*.ts\e[0m'* ]]; then
  pass "rewrite diff colors"
else
  fail "rewrite diff colors" "${reply[1]}"
fi
nandakke_render_rewrite_lines generate '' 'ls -la' '説明' command 1
assert_eq "rewrite generate header" "${reply[1]}" '生成  ls -la'
NANDAKKE_STYLE=plain NANDAKKE_META=plain NANDAKKE_COLOR=always NO_COLOR=''
nandakke_render_rewrite_lines rewrite 'grep -rn foo .' 'grep -n foo **/*.ts' '説明' command 1
if [[ ${reply[1]} == '説明' ]] && [[ ${reply[*]} != *'書き換え  grep'* && ${reply[*]} != *'Enter で実行'* ]]; then
  pass "rewrite plain keeps old display"
else
  fail "rewrite plain keeps old display" "${(j:,:)reply}"
fi

NANDAKKE_STYLE=stack NANDAKKE_META=off NO_COLOR='' NANDAKKE_COLOR=always
nandakke_render_lines $'-r: 再帰的に検索します。\n二行目' 'grep -r' '-r'
if [[ ${reply[1]} == *$'\e[33m-r'* && ${reply[2]} == '二行目' ]]; then pass "option explanation colors first line"; else fail "option explanation colors first line" "${(j:,:)reply}"; fi

NANDAKKE_STYLE=$saved_style
NANDAKKE_META=$saved_meta
NANDAKKE_COLOR=$saved_color
COLUMNS=$saved_columns
if [[ $saved_nocolor == __UNSET__ ]]; then unset NO_COLOR; else NO_COLOR=$saved_nocolor; fi
NANDAKKE_CLAUDE_SECONDS=$saved_seconds
NANDAKKE_MAN_SOURCES=("${saved_sources[@]}")
NANDAKKE_CLAUDE_TOKENS=$saved_tokens
NANDAKKE_CLAUDE_INPUT_TOKENS=$saved_input_tokens
NANDAKKE_CLAUDE_OUTPUT_TOKENS=$saved_output_tokens
NANDAKKE_MASK_COUNT=$saved_mask_count
NANDAKKE_CACHE_DIR=$saved_cache_style
_nandakke_mask_values=()
_nandakke_mask_markers=()

# README の interactivecomments
readme=$(<"$root/README.ja.md")
if [[ $readme == *interactivecomments* && $readme == *'設定を変えない'* ]]; then
  pass "README mentions interactivecomments"
else
  fail "README mentions interactivecomments" "missing"
fi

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
  head|git|git-log|cat|ls) printf 'FAKE MAN %s\n' "\$1" ;;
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
  *'希望: エラー'*)
    printf '{"type":"result","is_error":true,"result":"Not logged in. Please run /login"}\n'
    exit 1
    ;;
  *'希望: 遅い'*)
    sleep 5 </dev/null >/dev/null 2>&1
    result='NANDAKKE_COMMAND\nls -la\nNANDAKKE_EXPLANATION\n遅い応答です。'
    ;;
  *'希望: 長い待ち'*)
    echo \$\$ > "$work/long_claude_pid"
    sleep 5
    result='NANDAKKE_COMMAND\ngrep -r foo\nNANDAKKE_EXPLANATION\n長い待ちです。'
    ;;
  *'希望: 待ち'*)
    sleep 0.5
    result='NANDAKKE_COMMAND\nls -la\nNANDAKKE_EXPLANATION\n待ちました。'
    ;;
  *'待ち解説'*)
    sleep 0.5
    result='curl\t待ち解説です。'
    ;;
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
  now=$EPOCHREALTIME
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
    now=$EPOCHREALTIME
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
  if pty_read_until "$pty_name" 'grep -r foo' 5 && [[ $pty_out == *'-r を足しました。'* && $pty_out == *'15 トークン'* ]]; then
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
  cancel_deadline=$(( EPOCHREALTIME + 3 ))
  while (( $(wc -l < "$work/claude_calls") <= calls_before_cancel )); do
    (( EPOCHREALTIME > cancel_deadline )) && break
    sleep 0.02
  done
  sleep 0.4
  pty_write "$pty_name" $'\x03'
  if pty_read_until "$pty_name" '中止しました' 2; then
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
  if pty_read_until "$pty_name" '伏せた値 1' 5 && [[ $pty_out == *'パスワード hunter2'* && $pty_out == *'mysql -u root -phunter2 db'* ]]; then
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
  calls_before_comment_explain=$(wc -l < "$work/claude_calls")
  pty_write "$pty_name" '#ファイルをサイズ順に'
  sleep 0.1
  pty_write "$pty_name" $'\x1be'
  if pty_read_until "$pty_name" '解説するコマンドがありません' 5 && [[ $(wc -l < "$work/claude_calls") == $calls_before_comment_explain ]]; then
    pass "pty explain on comment-only line does not call ai"
  else
    fail "pty explain on comment-only line does not call ai" "calls=$(wc -l < "$work/claude_calls") want=$calls_before_comment_explain out=[$pty_out]"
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
  if pty_read_until "$pty_name" '伏せた値 1' 5 && [[ $pty_out == *'パスワード hunter2'* ]]; then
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

# ZLE の継続行で BUFFER と PREBUFFER が分かれることを確認
cat > "$work/probe_widget.zsh" <<SH
_probe_enter() {
  print -r -- "\$CONTEXT|\$BUFFER|\$PREBUFFER" >| "$work/probe_result"
  zle .accept-line
}
zle -N _probe_enter
bindkey -M main '^M' _probe_enter
bindkey -M emacs '^M' _probe_enter
SH
rm -f -- "$work/probe_result"
if zpty -b ndkprobe "env PS1='PR> ' HOME=$work/home LANG=C.UTF-8 TERM=xterm-256color $zsh_bin -f"; then
  sleep 0.5
  pty_drain ndkprobe
  pty_write ndkprobe "source ${(q)work}/probe_widget.zsh"$'\r'
  sleep 0.4
  pty_drain ndkprobe
  pty_write ndkprobe $'echo foo \\\n'
  sleep 0.2
  pty_write ndkprobe $'bar\r'
  sleep 0.4
  if [[ -f "$work/probe_result" ]]; then
    probe_line=$(<"$work/probe_result")
  else
    probe_line=''
  fi
  if [[ $probe_line == 'cont|bar|echo foo \'* ]]; then
    pass "zle continuation splits buffer and prebuffer"
  else
    fail "zle continuation splits buffer and prebuffer" "[$probe_line]"
  fi
  zpty -d ndkprobe 2>/dev/null
else
  fail "zle continuation probe started" "zpty failed"
fi

# 追加の擬似端末テスト (継続行・履歴・カーソル位置・エラー・タイムアウト)
mkdir -p "$work/cache2" "$work/bin" "$work/home"
: > "$work/claude_calls"
pty_name2=ndkpty2
pty_cmd2="env PS1='N2> ' HOME=$work/home LANG=C.UTF-8 TERM=xterm-256color NANDAKKE_ENTER_SUPPRESS_SECONDS=0.01 NANDAKKE_TIMEOUT=1 NANDAKKE_CLAUDE_BIN=$work/fake_claude NANDAKKE_CACHE_DIR=$work/cache2 PATH=$work/bin:$work/other:/usr/bin:/bin $zsh_bin -f"
if zpty -b "$pty_name2" "$pty_cmd2"; then
  pty_read_until "$pty_name2" 'N2> ' 5 >/dev/null 2>&1 || true
  pty_write "$pty_name2" "source ${(q)root}/nandakke.zsh; NANDAKKE_PACKAGED_DIRS=($work/bin); print -r -- \"N2\"'_READY'"$'\n'
  if pty_read_until "$pty_name2" 'N2_READY' 5; then
    pass "pty2 shell sourced nandakke"
  else
    fail "pty2 shell sourced nandakke" "$pty_out"
  fi

  # 継続行 (バックスラッシュ)
  pty_drain "$pty_name2"
  rm -f -- "$work/grep_ran"
  calls_before=$(wc -l < "$work/claude_calls")
  pty_write "$pty_name2" '_nandakke_rewrite_guard_until=0'$'\n'
  pty_read_until "$pty_name2" 'N2> ' 3 >/dev/null 2>&1 || true
  pty_drain "$pty_name2"
  pty_write "$pty_name2" $'grep foo \\\n'
  sleep 0.2
  pty_write "$pty_name2" $'--bar # heading\r'
  if pty_read_until "$pty_name2" 'GREP OUTPUT' 5 && [[ -f "$work/grep_ran" ]] && [[ $(wc -l < "$work/claude_calls") == $calls_before ]]; then
    pass "pty continuation line with hash runs without ai"
  else
    fail "pty continuation line with hash runs without ai" "calls=$(wc -l < "$work/claude_calls") want=$calls_before ran=$(cat -- "$work/grep_ran" 2>/dev/null) out=[$pty_out]"
  fi

  # 継続行 (ヒアドキュメント)
  pty_read_until "$pty_name2" 'N2> ' 3 >/dev/null 2>&1 || true
  pty_drain "$pty_name2"
  calls_before=$(wc -l < "$work/claude_calls")
  pty_write "$pty_name2" $'cat <<EOF\r'
  sleep 0.15
  pty_write "$pty_name2" $'# HEREDOC_MARKER\r'
  sleep 0.15
  pty_write "$pty_name2" $'EOF\r'
  pty_read_until "$pty_name2" 'N2> ' 4 >/dev/null 2>&1 || true
  if [[ $(wc -l < "$work/claude_calls") == $calls_before ]]; then
    pass "pty heredoc hash line does not call ai"
  else
    fail "pty heredoc hash line does not call ai" "calls=$(wc -l < "$work/claude_calls") want=$calls_before out=[$pty_out]"
  fi

  # 継続行 (for)
  pty_drain "$pty_name2"
  calls_before=$(wc -l < "$work/claude_calls")
  pty_write "$pty_name2" $'for i in 1 2\r'
  sleep 0.15
  pty_write "$pty_name2" $'do\r'
  sleep 0.15
  pty_write "$pty_name2" $'echo $i # heading\r'
  sleep 0.15
  pty_write "$pty_name2" $'done\r'
  pty_read_until "$pty_name2" 'N2> ' 4 >/dev/null 2>&1 || true
  if [[ $(wc -l < "$work/claude_calls") == $calls_before ]]; then
    pass "pty for continuation hash line does not call ai"
  else
    fail "pty for continuation hash line does not call ai" "calls=$(wc -l < "$work/claude_calls") want=$calls_before out=[$pty_out]"
  fi

  # vared
  pty_drain "$pty_name2"
  calls_before=$(wc -l < "$work/claude_calls")
  pty_write "$pty_name2" $'x=""; vared x\r'
  sleep 0.2
  pty_write "$pty_name2" $'# heading\r'
  sleep 0.2
  pty_write "$pty_name2" $'print -r -- "XVAR=[$x]"\r'
  if pty_read_until "$pty_name2" 'XVAR=[# heading]' 5 && [[ $(wc -l < "$work/claude_calls") == $calls_before ]]; then
    pass "pty vared hash line does not call ai"
  else
    fail "pty vared hash line does not call ai" "calls=$(wc -l < "$work/claude_calls") want=$calls_before out=[$pty_out]"
  fi

  # select
  pty_read_until "$pty_name2" 'N2> ' 3 >/dev/null 2>&1 || true
  pty_drain "$pty_name2"
  calls_before=$(wc -l < "$work/claude_calls")
  pty_write "$pty_name2" $'select z in a b; do break; done\r'
  sleep 0.2
  pty_write "$pty_name2" $'# heading\r'
  sleep 0.2
  pty_write "$pty_name2" $'1\r'
  pty_read_until "$pty_name2" 'N2> ' 4 >/dev/null 2>&1 || true
  if [[ $(wc -l < "$work/claude_calls") == $calls_before ]]; then
    pass "pty select hash line does not call ai"
  else
    fail "pty select hash line does not call ai" "calls=$(wc -l < "$work/claude_calls") want=$calls_before out=[$pty_out]"
  fi

  # 履歴から戻した行は書き換えず実行する
  pty_drain "$pty_name2"
  pty_write "$pty_name2" '_nandakke_rewrite_guard_until=0'$'\n'
  pty_read_until "$pty_name2" 'N2> ' 3 >/dev/null 2>&1 || true
  pty_drain "$pty_name2"
  rm -f -- "$work/grep_ran"
  pty_write "$pty_name2" $'grep foo # memo\n'
  pty_read_until "$pty_name2" 'GREP OUTPUT' 5 >/dev/null 2>&1 || true
  pty_read_until "$pty_name2" 'N2> ' 3 >/dev/null 2>&1 || true
  calls_before=$(wc -l < "$work/claude_calls")
  rm -f -- "$work/grep_ran"
  pty_drain "$pty_name2"
  pty_write "$pty_name2" $'\e[A'
  sleep 0.2
  pty_write "$pty_name2" $'\r'
  if pty_read_until "$pty_name2" 'GREP OUTPUT' 5 && [[ -f "$work/grep_ran" ]] && [[ $(wc -l < "$work/claude_calls") == $calls_before ]]; then
    pass "pty history recalled line executes without ai"
  else
    fail "pty history recalled line executes without ai" "calls=$(wc -l < "$work/claude_calls") want=$calls_before ran=$(cat -- "$work/grep_ran" 2>/dev/null) out=[$pty_out]"
  fi

  # 履歴と同じ行でも、打ち直したものは書き換える
  pty_write "$pty_name2" 'print -s "#ls を詳しく"'$'\n'
  pty_read_until "$pty_name2" 'N2> ' 3 >/dev/null 2>&1 || true
  pty_write "$pty_name2" '[[ -n ${history[(Re)#ls を詳しく]} ]] && print -r -- HIST'"''"'_OK'$'\n'
  if ! pty_read_until "$pty_name2" 'HIST_OK' 5; then
    fail "pty typed wish matching history is still rewritten" "history entry not added: [$pty_out]"
  fi
  pty_read_until "$pty_name2" 'N2> ' 3 >/dev/null 2>&1 || true
  calls_before=$(wc -l < "$work/claude_calls")
  pty_drain "$pty_name2"
  pty_write "$pty_name2" '#ls を詳しく'$'\r'
  if pty_read_until "$pty_name2" '詳細を表示します。' 5 && [[ $(wc -l < "$work/claude_calls") == $(( calls_before + 1 )) ]]; then
    pass "pty typed wish matching history is still rewritten"
  else
    fail "pty typed wish matching history is still rewritten" "calls=$(wc -l < "$work/claude_calls") want=$(( calls_before + 1 )) out=[$pty_out]"
  fi
  sleep 0.1
  pty_write "$pty_name2" $'\x15'
  sleep 0.1

  # Alt+H カーソルがパイプの直前
  pty_read_until "$pty_name2" 'N2> ' 3 >/dev/null 2>&1 || true
  pty_drain "$pty_name2"
  rm -f -- "$work/less_calls" "$work/less_content" "$work/pty_man_calls"
  pty_write "$pty_name2" 'ls a| grep a'
  sleep 0.15
  pty_write "$pty_name2" $'\x01\x1b[C\x1b[C\x1b[C\x1b[C'
  sleep 0.1
  pty_write "$pty_name2" $'\x1bh'
  if pty_read_until "$pty_name2" 'FAKE LESS OPEN' 5; then
    if grep -q '^ls$' "$work/pty_man_calls" && [[ $(<"$work/less_content") == *'FAKE MAN ls'* ]]; then
      pass "pty alt-h before pipe opens left command man"
    else
      fail "pty alt-h before pipe opens left command man" "man=$(cat -- "$work/pty_man_calls") content=$(cat -- "$work/less_content")"
    fi
  else
    fail "pty alt-h before pipe opens left command man" "$pty_out"
  fi
  pty_write "$pty_name2" 'q'
  pty_read_until "$pty_name2" 'FAKE LESS CLOSED' 5 >/dev/null 2>&1 || true
  sleep 0.1
  pty_drain "$pty_name2"
  pty_write "$pty_name2" $'\x15'
  sleep 0.1
  pty_drain "$pty_name2"

  # Alt+H カーソルがオプションの語の直後
  rm -f -- "$work/less_calls" "$work/less_content" "$work/pty_man_calls"
  pty_write "$pty_name2" 'grep -r'
  sleep 0.15
  pty_write "$pty_name2" $'\x1bh'
  if pty_read_until "$pty_name2" 'FAKE LESS OPEN' 5; then
    less_line=$(<"$work/less_calls")
    if [[ $less_line == *'-p '* && $less_line == *'-r'* ]]; then
      pass "pty alt-h after option word opens option position"
    else
      fail "pty alt-h after option word opens option position" "$less_line"
    fi
  else
    fail "pty alt-h after option word opens option position" "$pty_out"
  fi
  pty_write "$pty_name2" 'q'
  pty_read_until "$pty_name2" 'FAKE LESS CLOSED' 5 >/dev/null 2>&1 || true
  sleep 0.1
  pty_drain "$pty_name2"
  pty_write "$pty_name2" $'\x15'
  sleep 0.1
  pty_drain "$pty_name2"

  # 待ち中のスピナー (書き換え) と結果表示時の消去
  pty_write "$pty_name2" $'\x15'
  sleep 0.1
  pty_drain "$pty_name2"
  pty_write "$pty_name2" '_nandakke_rewrite_guard_until=0'$'\n'
  pty_read_until "$pty_name2" 'N2> ' 3 >/dev/null 2>&1 || true
  pty_drain "$pty_name2"
  pty_write "$pty_name2" $'# 待ち\r'
  if pty_read_until "$pty_name2" '書き換え中' 2; then
    pass "pty spinner shows while rewriting"
  else
    fail "pty spinner shows while rewriting" "$pty_out"
  fi
  if pty_read_until "$pty_name2" '待ちました。' 3; then
    sleep 0.1
    pty_drain "$pty_name2"
    pty_write "$pty_name2" $'\x0c'
    pty_read_until "$pty_name2" 'N2> ' 3 >/dev/null 2>&1 || true
    if [[ $pty_out == *'書き換え中'* ]]; then
      fail "pty spinner cleared after result" "$pty_out"
    else
      pass "pty spinner cleared after result"
    fi
  else
    fail "pty spinner rewrite result" "$pty_out"
  fi

  # 待ち中のスピナー (解説) と消去
  pty_write "$pty_name2" $'\x15'
  sleep 0.1
  pty_drain "$pty_name2"
  pty_write "$pty_name2" '待ち解説'
  sleep 0.1
  pty_write "$pty_name2" $'\x1be'
  if pty_read_until "$pty_name2" '解説を作成中' 2; then
    pass "pty spinner shows while explaining"
  else
    fail "pty spinner shows while explaining" "$pty_out"
  fi
  if pty_read_until "$pty_name2" '待ち解説です。' 3; then
    sleep 0.1
    pty_drain "$pty_name2"
    pty_write "$pty_name2" $'\x0c'
    pty_read_until "$pty_name2" 'N2> ' 3 >/dev/null 2>&1 || true
    if [[ $pty_out == *'解説を作成中'* ]]; then
      fail "pty spinner explain cleared after result" "$pty_out"
    else
      pass "pty spinner explain cleared after result"
    fi
  else
    fail "pty spinner explain result" "$pty_out"
  fi
  pty_write "$pty_name2" $'\x15'
  sleep 0.1
  pty_drain "$pty_name2"

  # Ctrl+C で 0.5 秒以内に中止し、裏の claude を残さない
  rm -f -- "$work/long_claude_pid"
  pty_write "$pty_name2" '_nandakke_rewrite_guard_until=0'$'\n'
  pty_read_until "$pty_name2" 'N2> ' 3 >/dev/null 2>&1 || true
  pty_drain "$pty_name2"
  pty_write "$pty_name2" $'# 長い待ち\r'
  cancel_wait_start=$EPOCHREALTIME
  while [[ ! -f "$work/long_claude_pid" ]] && (( EPOCHREALTIME - cancel_wait_start < 3 )); do
    sleep 0.02
  done
  cancel_child=''
  if [[ -f "$work/long_claude_pid" ]]; then
    cancel_child=$(<"$work/long_claude_pid")
  fi
  sleep 0.2
  pty_drain "$pty_name2"
  cancel_t0=$EPOCHREALTIME
  pty_write "$pty_name2" $'\x03'
  if pty_read_until "$pty_name2" '中止しました' 1; then
    cancel_dt=$(( EPOCHREALTIME - cancel_t0 ))
    if (( cancel_dt < 0.5 )); then
      pass "pty ctrl-c cancels within 0.5 seconds"
    else
      fail "pty ctrl-c cancels within 0.5 seconds" "elapsed=$cancel_dt"
    fi
  else
    fail "pty ctrl-c cancels within 0.5 seconds" "$pty_out"
  fi
  sleep 0.1
  if [[ -n $cancel_child ]] && kill -0 "$cancel_child" 2>/dev/null; then
    fail "pty ctrl-c leaves no claude process" "pid $cancel_child alive"
  else
    pass "pty ctrl-c leaves no claude process"
  fi
  pty_write "$pty_name2" $'\x15'
  sleep 0.1
  pty_drain "$pty_name2"

  # claude が exit 1 で stdout にエラー JSON
  pty_write "$pty_name2" '_nandakke_rewrite_guard_until=0'$'\n'
  pty_read_until "$pty_name2" 'N2> ' 3 >/dev/null 2>&1 || true
  pty_drain "$pty_name2"
  pty_write "$pty_name2" $'# エラー\r'
  if pty_read_until "$pty_name2" 'Not logged in. Please run /login' 5; then
    pass "pty claude exit 1 shows json cause"
  else
    fail "pty claude exit 1 shows json cause" "$pty_out"
  fi
  pty_read_until "$pty_name2" 'N2> ' 3 >/dev/null 2>&1 || true
  pty_drain "$pty_name2"

  # claude タイムアウト
  pty_write "$pty_name2" '_nandakke_rewrite_guard_until=0'$'\n'
  pty_read_until "$pty_name2" 'N2> ' 3 >/dev/null 2>&1 || true
  pty_drain "$pty_name2"
  pty_write "$pty_name2" $'# 遅い\r'
  if pty_read_until "$pty_name2" '待ち時間は NANDAKKE_TIMEOUT で変えられます' 4 && [[ $pty_out == *'タイムアウト'* ]]; then
    pass "pty claude timeout shows cause"
  else
    fail "pty claude timeout shows cause" "$pty_out"
  fi
  pty_write "$pty_name2" $'\x15'
  sleep 0.1
  pty_drain "$pty_name2"

  zpty -d "$pty_name2" 2>/dev/null
else
  fail "pty2 shell started" "zpty failed"
fi

if (( failed )); then
  print -r -- "$passed passed, $failed failed"
  exit 1
fi
print -r -- "$passed passed"
exit 0
