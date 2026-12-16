<div align="center">

<img src="docs/logo.svg" width="128" alt="nandakke logo">

<h1>nandakke</h1>

<p><em>なんだっけ</em> — 「これ何だっけ？」をその場で。</p>

<p>
  <img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-blue">
  <img alt="zsh 5.9 tested" src="https://img.shields.io/badge/zsh-5.9%20tested-informational">
  <img alt="Claude CLI haiku" src="https://img.shields.io/badge/Claude%20CLI-haiku-orange">
</p>

<p><a href="README.md">English</a> | 日本語</p>

<p><a href="#できること">できること</a> · <a href="#導入">導入</a> · <a href="#キー">キー</a> · <a href="#設定">設定</a> · <a href="#ライセンス">ライセンス</a></p>

</div>

手順書から貼ったコマンド。`-fsSL` って何？ `-xzf` で上書きされない？ **nandakke は実行する前に、入力欄のまま答えます。** 言葉で頼めば、その行を書き換えます。

<p align="center">
  <img src="docs/explain.gif" alt="tar -xzf backup.tgz -C /tmp を Alt+E で解説">
</p>

## できること

### 解説 — `Alt+E`

行の部分ごとに1項目ずつ。カーソルをオプションに置けば、そのオプションだけを詳しく。

### 書き換え — `# 希望` + `Enter`

![grep -rn TODO . # .ts だけ を --include で書き換え](docs/rewrite.gif)

やりたいことをコメントで書いて Enter。語ごとの差分付きで入力欄が置き換わり、もう一度 Enter するまで実行しません。`Ctrl+_` で戻せます。

<details><summary>書き換えの細かい動き</summary>

- コマンドがあるときは、希望どおりに書き換えて入力欄に置く。書き換え後にもう一度 `#` を付けて重ねて直せる。
- `# ls を詳しく` のように希望だけのときは、コマンドを生成する。
- 書き換えたコマンドは実行しない。実行するにはもう一度 Enter を押す。
- Ctrl+_ で書き換える前に戻せる。Ctrl+C で AI を待つのをやめられる。
- 手で打ったコメントを付けたまま実行したいときは Ctrl+J を使う。`cmd # メモ` をコメント付きで実行できるのは `setopt interactivecomments` のときだけで、nandakke 自身はこの設定を変えない。
- 次の行は書き換えず、通常の Enter で実行する: 貼り付けたコメント / 履歴 (↑・Ctrl+R) から戻した行で、行全体が履歴と一致するもの / `\` 改行やヒアドキュメントの続きの行

</details>

### man へ直行 — `Alt+H`

![-x の上で Alt+H を押し man tar の -x から開く](docs/man.gif)

カーソル位置のオプションの説明から `man` を開きます。AI は使いません。

## しくみ

```mermaid
flowchart LR
  A[ZLE の入力] --> B[字句解析 + alias 展開]
  B --> C[秘密を伏せる]
  B --> D[全コマンドの<br/>man を集める]
  C --> E["claude -p --model haiku<br/>ツールなし · セッションなし"]
  D --> E
  E --> F[手元で秘密を戻す]
  F --> G[表示]
```

- パイプラインの全コマンドの man を標準入力で渡します。手元の man なので、Web の解説と違い *入っている版の* `tar` に合います
- `claude` はツール・MCP・設定を無効にして起動し、nandakke が渡したものしか読めません
- 自作スクリプト (`./deploy.sh`) は `--help` のためにも実行せず、中身も送りません

## プライバシー

秘密らしい値は `<伏せ1:トークン>` のような目印に置き換えてから送り、書き換え後のコマンドと解説の両方で手元で戻します。判定は位置 (`--token X`・`-u user:pass`・`Authorization:`)・形 (`ghp_`・`AKIA`・`sk-`・JWT など)・ランダムさ (16 文字以上の英大小・数字混在) の3層。エラーログにはコマンドも値も書きません。 規則の一覧は [マスキングの規則](#マスキングの規則)。

## 似たツールとの違い

| | 対象 | 根拠 | 入力行の扱い |
| --- | --- | --- | --- |
| thefuck | 直前に失敗したコマンド | ルール | 実行後に直す |
| explainshell | Web のフォーム | Ubuntu の man | — |
| zsh-ai / Warp の `#` | 説明文 | モデルの知識 | 新しく生成 |
| **nandakke** | **入力中の行** | **手元の man** | **差分で書き換え** |

## 導入

必要なもの: zsh (5.9 で確認)、`claude` CLI (ログイン済み。既定のモデルは `haiku`)、`man`、`less`。ほかの依存はありません。

```zsh
git clone https://github.com/kuu13580/nandakke ~/.nandakke
# ~/.zshrc に追加
source ~/.nandakke/nandakke.zsh
```

`.zshrc` は nandakke からは変更しません。

## キー

既定の割り当て:

| キー | widget | 機能 |
| --- | --- | --- |
| Alt+E (`^[e`) | `nandakke-explain` | 解説 |
| Alt+H (`^[h`) / Alt+Shift+H (`^[H`) | `nandakke-man` | man を開く |
| Enter (`^M`) | `nandakke-rewrite` | `#` による書き換え・生成 |

既定の割り当てを止めて好きなキーに割り当てるときは、`NANDAKKE_NO_DEFAULT_KEYS=1` を設定してから `source` します。

```zsh
export NANDAKKE_NO_DEFAULT_KEYS=1
source ~/.nandakke/nandakke.zsh
bindkey '^[e' nandakke-explain
bindkey '^[h' nandakke-man
bindkey '^M' nandakke-rewrite
```

Enter に別の widget が割り当てられている場合は、`#` の対象外のときに元の widget を呼びます (`NANDAKKE_ENTER_FALLBACK` に自動で入ります)。

## 設定

| 変数 | 既定値 | 内容 |
| --- | --- | --- |
| `NANDAKKE_MODEL` | `haiku` | claude CLI に渡すモデル |
| `NANDAKKE_CLAUDE_BIN` | `claude` | claude CLI の実行ファイル |
| `NANDAKKE_CACHE_DIR` | `${XDG_CACHE_HOME:-$HOME/.cache}/nandakke` | エラーログ (`last-error.log`) の置き場所 |
| `NANDAKKE_MAX_MAN_CHARS` | `500000` | AI に渡す man の合計文字数の上限 (haiku の入力上限に収まる目安。curl の man 約 28 万文字で約 8.2 万トークン) |
| `NANDAKKE_PACKAGED_DIRS` | `/bin /usr/bin /sbin /usr/sbin` | `--help` を実行してよいコマンドのディレクトリ |
| `NANDAKKE_SUBCOMMAND_COMMANDS` | `git docker podman systemctl journalctl kubectl helm cargo npm yarn pnpm gh rustup` | `cmd-sub` の man を先に探すコマンド |
| `NANDAKKE_ENTER_SUPPRESS_SECONDS` | `0.3` | 書き換え直後の Enter を捨てる秒数 |
| `NANDAKKE_TIMEOUT` | `60` | claude の応答を待つ秒数 |
| `NANDAKKE_STYLE` | `stack` | 解説の形: `stack` / `table` / `number` / `plain` |
| `NANDAKKE_META` | `badge` | 出所・トークン数・秒数・伏せた数の形: `badge` / `line` / `plain` / `off` |
| `NANDAKKE_PROGRESS` | `spinner` | 待ち中の表示: `spinner` / `off` |
| `NANDAKKE_COLOR` | `auto` | 色: `auto` / `always` / `never`。`NO_COLOR` が空でなければ色なし |
| `NANDAKKE_VERBOSE` | `0` | `1` でトークン数の入力・出力の内訳も出す |
| `NANDAKKE_NO_DEFAULT_KEYS` | `0` | `1` で既定のキー割り当てをしない |

<a id="マスキングの規則"></a>

<details>
<summary><b>マスキングの規則</b></summary>

AI に送る前に、入力されたコマンド・alias 展開後・希望の中の秘密らしい値を `<伏せ1:パスワード>` のような目印に置き換えます。返ってきた書き換え後のコマンドと解説の両方で、目印を元の値に戻します。同じ値には同じ目印を使います。

伏せるもの:

- `--password` `--token` `--api-key` `--secret` の値
- `-u user:pass` や `https://user:pass@host` のパスワード部分
- `Authorization:` などの認証ヘッダーの値
- 名前に `PASS` `TOKEN` `SECRET` `KEY` を含む変数への代入
- `--from-literal=password=xxx` や URL の `?api_key=xxx` のように、語の途中にある秘密の名前の `name=value`
- `aws_secret_access_key xxx` のように、区切り (`_` `-`) を含む秘密の名前の直後に置いた値
- mysql 系の `-pxxx` (続けて書いた値だけ。`-p mydb` の `mydb` は伏せない) と `sshpass -p` の値
- `ghp_` `AKIA` `sk-` `eyJ` `xoxb-` `glpat-` `sk_live_` `npm_` などで始まるトークン (`https://<トークン>@github.com` の形も含む)
- `redis-cli -a`・`docker login -p` の値
- 16 文字以上で英大文字・英小文字・数字が混ざる値 (パス・拡張子付きの名前・バージョン・git の ref は除く)
- 40 桁の git ハッシュ
- 同じ値が別の位置にも出てくる場合はそこも伏せる。引用符の中のコマンド (`sh -c "..."`)・`$(...)`・行末のコメントの中も同じ規則で伏せる

伏せられないもの:

- 上のパターンに当てはまらない秘密。短いパスワードを単独で書いた場合や、自由な文章の中の値など。
- man や `--help` の内容は伏せずにそのまま送ります。`./deploy.sh` のようにパスで指定した自作スクリプトは、man も `--help` も使わず AI の知識だけで解説します (中身は送りません)。

書き換え後のコマンドに知らない目印や壊れた目印が残ったときは、書き換えずに理由を表示します。希望で不要になった目印がコマンドから消えるのは問題ありません。

解説の下には伏せた値の件数を表示します (`NANDAKKE_META=plain` では `伏せて送った値: n 件`。0 件のときは表示しません)。エラーログにはコマンドや元の値は書きません。失敗したときは原因とログの場所 (`~/.cache/nandakke/last-error.log`) を表示します。

</details>

## コスト

- 待ち時間: 4.5〜7.5 秒程度。ほぼ claude CLI の起動時間で決まります。
- トークン数 (実測): `grep` 約 1.1 万 / `git-log` 約 3.9 万 / `curl` 約 8.2 万。
- パイプラインの見積もり: `ps aux | grep | awk` 約 4.9 万 / `curl | jq` 約 12.7 万。

## 開発

```zsh
zsh tests/run.zsh                 # 単体 + pty テスト (偽の claude を使う)
python3 scripts/record-demo.py    # docs/*.gif を録り直す (GIF 化に agg が必要)
```

## 対象外

- 複数のコマンドを順に実行して調べる機能 (AI が自分で調べる、1 手ずつ進める、など)
- 「どう戻せばよいか」のような問題解決の手順を示す機能 (Claude との対話や自分で調べる)
- AI が作ったコマンドの自動実行

## ライセンス

[MIT](LICENSE)
