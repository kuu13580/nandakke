_nandakke_dir=${${(%):-%x}:A:h}
source "$_nandakke_dir/lib/config.zsh"
source "$_nandakke_dir/lib/lexer.zsh"
source "$_nandakke_dir/lib/mask.zsh"
source "$_nandakke_dir/lib/alias.zsh"
source "$_nandakke_dir/lib/man.zsh"
source "$_nandakke_dir/lib/man-open.zsh"
source "$_nandakke_dir/lib/prompt.zsh"
source "$_nandakke_dir/lib/claude.zsh"
source "$_nandakke_dir/lib/ai.zsh"
source "$_nandakke_dir/lib/render.zsh"
source "$_nandakke_dir/lib/paste.zsh"
source "$_nandakke_dir/lib/rewrite.zsh"
source "$_nandakke_dir/lib/widget.zsh"
unset _nandakke_dir

zmodload zsh/zle 2>/dev/null
zle -N nandakke-explain 2>/dev/null
zle -N nandakke-man 2>/dev/null
zle -N nandakke-rewrite 2>/dev/null
# 既存の bracketed-paste (bracketed-paste-magic や zsh-syntax-highlighting の包み) を残して呼ぶ
if [[ ${widgets[bracketed-paste]-} == user:* && ${widgets[bracketed-paste]} != user:_nandakke_bracketed_paste ]]; then
  zle -A bracketed-paste _nandakke_orig_bracketed_paste
fi
zle -N bracketed-paste _nandakke_bracketed_paste 2>/dev/null
autoload -Uz add-zle-hook-widget 2>/dev/null
add-zle-hook-widget line-init _nandakke_zle_line_init 2>/dev/null
add-zle-hook-widget line-pre-redraw _nandakke_zle_line_pre_redraw 2>/dev/null
if [[ ${NANDAKKE_NO_DEFAULT_KEYS:-0} != 1 ]]; then
  # Enter に別の widget を割り当てているプラグインがあれば、書き換え対象外のときにそれを呼ぶ
  _nandakke_prev_enter=${${(z)$(bindkey '^M' 2>/dev/null)}[2]}
  if [[ -n $_nandakke_prev_enter && $_nandakke_prev_enter != (nandakke-rewrite|undefined-key) ]]; then
    typeset -g NANDAKKE_ENTER_FALLBACK=$_nandakke_prev_enter
  fi
  unset _nandakke_prev_enter
  bindkey -M emacs '^[e' nandakke-explain 2>/dev/null
  bindkey -M viins '^[e' nandakke-explain 2>/dev/null
  bindkey '^[e' nandakke-explain 2>/dev/null
  bindkey -M emacs '^[h' nandakke-man 2>/dev/null
  bindkey -M emacs '^[H' nandakke-man 2>/dev/null
  bindkey -M viins '^[h' nandakke-man 2>/dev/null
  bindkey -M viins '^[H' nandakke-man 2>/dev/null
  bindkey '^[h' nandakke-man 2>/dev/null
  bindkey '^[H' nandakke-man 2>/dev/null
  bindkey -M emacs '^M' nandakke-rewrite 2>/dev/null
  bindkey -M viins '^M' nandakke-rewrite 2>/dev/null
  bindkey -M vicmd '^M' nandakke-rewrite 2>/dev/null
  bindkey '^M' nandakke-rewrite 2>/dev/null
fi
