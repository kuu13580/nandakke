_nandakke_dir=${${(%):-%x}:A:h}
source "$_nandakke_dir/lib/config.zsh"
source "$_nandakke_dir/lib/lexer.zsh"
source "$_nandakke_dir/lib/alias.zsh"
source "$_nandakke_dir/lib/man.zsh"
source "$_nandakke_dir/lib/prompt.zsh"
source "$_nandakke_dir/lib/claude.zsh"
source "$_nandakke_dir/lib/render.zsh"
source "$_nandakke_dir/lib/widget.zsh"
unset _nandakke_dir

zmodload zsh/zle 2>/dev/null
zle -N nandakke-explain 2>/dev/null
if [[ ${NANDAKKE_NO_DEFAULT_KEYS:-0} != 1 ]]; then
  bindkey -M emacs '^[e' nandakke-explain 2>/dev/null
  bindkey -M viins '^[e' nandakke-explain 2>/dev/null
  bindkey '^[e' nandakke-explain 2>/dev/null
fi
