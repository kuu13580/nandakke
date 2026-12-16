<div align="center">

<img src="docs/logo.svg" width="128" alt="nandakke logo">

<h1>nandakke</h1>

<p><em>nandakke</em> (なんだっけ) — Japanese for "wait, what was that again?"</p>

<p>
  <img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-blue">
  <img alt="zsh 5.9 tested" src="https://img.shields.io/badge/zsh-5.9%20tested-informational">
  <img alt="Claude CLI haiku" src="https://img.shields.io/badge/Claude%20CLI-haiku-orange">
</p>

<p>English | <a href="README.ja.md">日本語</a></p>

<p><a href="#features">Features</a> · <a href="#install">Install</a> · <a href="#keys">Keys</a> · <a href="#configuration">Configuration</a> · <a href="#license">License</a></p>

</div>

You pasted a command from a runbook. What does `-fsSL` do? Is `-xzf` going to overwrite anything? **nandakke answers inside your prompt, before you run it**, and rewrites the line when you ask in plain words.

> [!NOTE]
> Explanations and rewrite notes are written in Japanese for now.

<p align="center">
  <img src="docs/explain.gif" alt="Alt+E explains tar -xzf backup.tgz -C /tmp">
</p>

## Features

### Explain — `Alt+E`

Every part of the line, one entry each. Put the cursor on an option to explain only that option.

### Rewrite — `# wish` + `Enter`

![grep -rn TODO . # .ts only, rewritten with --include](docs/rewrite.gif)

Append a comment describing what you want. The new command replaces the line with a word-level diff; nothing runs until you press Enter again. `Ctrl+_` undoes it.

<details><summary>Rewrite details</summary>

- With a command, the line is rewritten to match the wish. Add another `# …` to refine it again.
- With only a wish (`# list files by size`), a command is generated.
- Rewritten commands are never run automatically. Press Enter again to run.
- `Ctrl+_` restores the line before the rewrite. `Ctrl+C` cancels the request.
- Use `Ctrl+J` to run a line with a typed comment as-is. Running `cmd # note` needs `setopt interactivecomments`; nandakke does not change that option.
- Enter behaves normally for pasted comments, lines recalled unchanged from history (↑, Ctrl+R), and continuation lines (`\`, heredocs).

</details>

### Jump to the man page — `Alt+H`

![Alt+H on -x opens man tar at -x](docs/man.gif)

Opens `man` right at the option under the cursor. No AI involved.

## How it works

```mermaid
flowchart LR
  A[ZLE buffer] --> B[lex + alias expand]
  B --> C[mask secrets]
  B --> D[collect man pages<br/>for every command]
  C --> E["claude -p --model haiku<br/>no tools · no session"]
  D --> E
  E --> F[restore secrets locally]
  F --> G[render]
```

- The man pages of every command in the pipeline go over stdin. Local pages mean the answer matches *your* `tar`, not the one on a website.
- `claude` runs with tools, MCP and settings disabled; it can only read what nandakke sends.
- Your own scripts (`./deploy.sh`) are never executed for `--help`, and their contents are never sent.

## Privacy

Values that look like secrets become markers like `<伏せ1:トークン>` before the request, and are restored locally in both the new command and the explanation. Detection uses position (`--token X`, `-u user:pass`, `Authorization:`), shape (`ghp_`, `AKIA`, `sk-`, JWT …) and randomness (16+ characters mixing upper, lower and digits). The error log never contains the command or its values. See [Secret masking](#secret-masking) for the full rules.

## Compared to

| | Works on | Grounded in | Your line |
| --- | --- | --- | --- |
| thefuck | the last failed command | rules | fixed after it ran |
| explainshell | a web form | Ubuntu man pages | — |
| zsh-ai / Warp `#` | a description | the model only | replaced by a new command |
| **nandakke** | **the line you're typing** | **your man pages** | **rewritten with a diff** |

## Install

Requires zsh (tested on 5.9), the `claude` CLI (logged in; `haiku` by default), `man` and `less`. No other dependencies.

```zsh
git clone https://github.com/kuu13580/nandakke ~/.nandakke
# add to ~/.zshrc
source ~/.nandakke/nandakke.zsh
```

nandakke never edits `.zshrc` itself.

## Keys

| Key | Widget | Action |
| --- | --- | --- |
| Alt+E (`^[e`) | `nandakke-explain` | Explain |
| Alt+H (`^[h`) / Alt+Shift+H (`^[H`) | `nandakke-man` | Open man (replaces `run-help`) |
| Enter (`^M`) | `nandakke-rewrite` | Rewrite / generate with `#` |

To choose your own keys, set `NANDAKKE_NO_DEFAULT_KEYS=1` before `source`:

```zsh
export NANDAKKE_NO_DEFAULT_KEYS=1
source ~/.nandakke/nandakke.zsh
bindkey '^[e' nandakke-explain
bindkey '^[h' nandakke-man
bindkey '^M' nandakke-rewrite
```

If Enter was already bound to another widget, nandakke calls it whenever the line has no `#` wish (stored in `NANDAKKE_ENTER_FALLBACK`).

## Configuration

| Variable | Default | Description |
| --- | --- | --- |
| `NANDAKKE_MODEL` | `haiku` | Model passed to the `claude` CLI |
| `NANDAKKE_CLAUDE_BIN` | `claude` | `claude` CLI executable |
| `NANDAKKE_TIMEOUT` | `60` | Seconds to wait for `claude` |
| `NANDAKKE_STYLE` | `stack` | Explanation layout: `stack` / `table` / `number` / `plain` |
| `NANDAKKE_META` | `badge` | Sources, tokens, time and masked count: `badge` / `line` / `plain` / `off` |
| `NANDAKKE_PROGRESS` | `spinner` | While waiting: `spinner` / `off` |
| `NANDAKKE_COLOR` | `auto` | `auto` / `always` / `never`. No color when `NO_COLOR` is set |
| `NANDAKKE_VERBOSE` | `0` | `1` adds the input/output token split |
| `NANDAKKE_MAX_MAN_CHARS` | `500000` | Total man text per request (fits `haiku`; curl's man is ~280k chars ≈ 82k tokens) |
| `NANDAKKE_PACKAGED_DIRS` | `/bin /usr/bin /sbin /usr/sbin` | Where `--help` may be executed |
| `NANDAKKE_SUBCOMMAND_COMMANDS` | `git docker podman systemctl journalctl kubectl helm cargo npm yarn pnpm gh rustup` | Look up `cmd-sub` man pages first |
| `NANDAKKE_ENTER_SUPPRESS_SECONDS` | `0.3` | Ignore Enter for this long after a rewrite |
| `NANDAKKE_CACHE_DIR` | `${XDG_CACHE_HOME:-$HOME/.cache}/nandakke` | Location of `last-error.log` |
| `NANDAKKE_NO_DEFAULT_KEYS` | `0` | `1` to skip the default key bindings |

<a id="secret-masking"></a>

<details>
<summary><b>Secret masking</b></summary>

Before sending, secret-looking values in the command, its alias expansion and the wish are replaced with markers. The same value always gets the same marker. Masked:

- Values of `--password` `--token` `--api-key` `--secret`
- The password in `-u user:pass` and `https://user:pass@host`
- Values of auth headers such as `Authorization:`
- Assignments to names containing `PASS` `TOKEN` `SECRET` `KEY`
- `name=value` with a secret name inside a word, such as `--from-literal=password=xxx` or `?api_key=xxx`
- A value right after a secret name containing `_` or `-`, such as `aws_secret_access_key xxx`
- `mysql -pxxx` (only when attached; `mydb` in `-p mydb` is not masked) and `sshpass -p`
- `redis-cli -a` and `docker login -p`
- Tokens starting with `ghp_` `AKIA` `sk-` `eyJ` `xoxb-` `glpat-` `sk_live_` `npm_` and similar, including `https://<token>@github.com`
- 16+ characters mixing upper, lower and digits (paths, file names with extensions, versions and git refs excluded)
- 40-digit git hashes
- The same value elsewhere on the line, and inside `sh -c "…"`, `$(…)` and trailing comments

Not masked:

- Secrets that match none of the above, such as a short standalone password or values in free text
- man and `--help` output, which is sent as-is. Scripts given by path (`./deploy.sh`) are explained from model knowledge only; their contents are not sent

If the rewritten command contains an unknown or broken marker, the line is left unchanged and the reason is shown. Errors are written to `~/.cache/nandakke/last-error.log` without the command or values.

</details>

## Cost

- Wait: about 4.5–7.5 s, mostly `claude` CLI start-up
- Tokens (measured): `grep` ≈ 11k, `git log` ≈ 39k, `curl` ≈ 82k, `curl | jq` ≈ 130k

## Development

```zsh
zsh tests/run.zsh                 # unit + pty tests with a fake claude
python3 scripts/record-demo.py    # re-record docs/*.gif (agg is needed for GIFs)
```

## Non-goals

- Agents that run several commands to investigate
- Step-by-step troubleshooting advice
- Running generated commands automatically

## License

[MIT](LICENSE)
