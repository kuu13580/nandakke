typeset -g NANDAKKE_MASK_PROMPT_NOTE=' <伏せ1:パスワード> のような目印は、秘密の値を伏せたものです。目印は書き換えずそのまま使い、目印の値の役割 (例: パスワードとして渡す) を解説に書いてください。'

typeset -g NANDAKKE_SYSTEM_PROMPT='あなたは zsh のコマンドラインを日本語で簡潔に解説するアシスタントです。入力されたコマンドと、標準入力で渡された man や --help の内容だけを根拠にしてください。推測で存在しない説明を作らず、資料にない一般知識は簡潔に補ってください。出力に制御文字や ANSI エスケープを含めないでください。'"$NANDAKKE_MASK_PROMPT_NOTE"

nandakke_build_explain_prompt() {
  emulate -L zsh
  local input=$1 expanded=$2 option=$3 p='' raw_input
  nandakke_lex_strip_comment_lines "$input"
  input=$reply[1]
  raw_input=$input
  nandakke_mask_begin
  nandakke_mask_text "$raw_input"
  input=$reply[1]
  p+="入力されたコマンド: ${input}"$'\n'
  if [[ -n $expanded && $expanded != "$raw_input" ]]; then
    nandakke_mask_text "$expanded"
    expanded=$reply[1]
    p+="alias 展開後: ${expanded}"$'\n'
  fi
  if [[ -n $option ]]; then
    nandakke_mask_text "$option"
    option=$reply[1]
    nandakke_mask_apply_known "$option"
    option=$reply[1]
    p+="カーソルはオプション ${option} の上にあります。このオプションだけを詳しく日本語で解説してください。コマンド全体の解説や前置き、マークダウン装飾は不要です。"
  else
    p+="コマンドを部分ごと (コマンド名・オプション・引数・パイプ・リダイレクト) に、日本語で1行ずつ解説してください。各部分は「<部分>: <説明>」の形式で、前置きやマークダウン装飾は付けないでください。-rn のように束ねたオプションは1行にまとめて各文字を説明し、コマンドに無い部分 (パイプなど) の行は書かないでください。"
  fi
  p+=$'\n'"man や --help の全文を標準入力で渡します。"
  reply=("$p")
}

typeset -g NANDAKKE_REWRITE_SYSTEM_PROMPT='あなたは zsh のコマンドラインを日本語で手直し・生成するアシスタントです。入力されたコマンド、希望、標準入力で渡された man や --help の内容だけを根拠にしてください。推測で存在しないオプションを作らず、資料にない一般知識は簡潔に補ってください。出力に制御文字や ANSI エスケープを含めないでください。'"$NANDAKKE_MASK_PROMPT_NOTE"'
出力は次のどちらかの形式だけにしてください。前置きやコードフェンスは付けないでください。
実現できる場合:
NANDAKKE_COMMAND
<1行のコマンド>
NANDAKKE_EXPLANATION
<足した・変えた部分と、なぜそのオプションを選んだかの解説>
実現できない場合:
NANDAKKE_IMPOSSIBLE
<理由と代わりのコマンド>'

nandakke_build_rewrite_prompt() {
  emulate -L zsh
  local mode=$1 command=$2 expanded=$3 desire=$4 p='' raw_command
  nandakke_mask_begin
  if [[ $mode == generate ]]; then
    nandakke_mask_text "$desire"
    desire=$reply[1]
    p+="希望: ${desire}"$'\n'
    p+="希望を満たす zsh のコマンドを1つ生成してください。"
  else
    nandakke_lex_strip_comment_lines "$command"
    command=$reply[1]
    raw_command=$command
    nandakke_mask_text "$raw_command"
    command=$reply[1]
    p+="入力されたコマンド: ${command}"$'\n'
    if [[ -n $expanded && $expanded != "$raw_command" ]]; then
      nandakke_mask_text "$expanded"
      expanded=$reply[1]
      p+="alias 展開後: ${expanded}"$'\n'
    fi
    nandakke_mask_text "$desire"
    desire=$reply[1]
    p+="希望: ${desire}"$'\n'
    p+="入力されたコマンドを希望どおりに書き換えてください。"
  fi
  p+=$'\n'"解説には足した・変えた部分と、なぜそのオプションを選んだかを書いてください。希望があいまいなときは一番妥当な1つに決め、別の解釈を1行添えてください。"
  if [[ $mode == rewrite ]]; then
    p+="このコマンドでは実現できないときは NANDAKKE_IMPOSSIBLE の形式で理由と代わりのコマンドを書いてください。"
  else
    p+="実現できないときは NANDAKKE_IMPOSSIBLE の形式で理由と代わりのコマンドを書いてください。"
  fi
  p+=$'\n'"出力は NANDAKKE_COMMAND か NANDAKKE_IMPOSSIBLE で始まる指定の形式だけにし、それ以外の文章やコードフェンスを付けないでください。"
  if [[ $mode == rewrite ]]; then
    p+=$'\n'"man や --help の全文を標準入力で渡します。"
  fi
  reply=("$p")
}
