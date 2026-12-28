# Per-command profiling:
# zmodload zsh/datetime
# setopt promptsubst
# PS4='+$EPOCHREALTIME %N:%i> '
# exec 3>&2 2> startlog.$$
# setopt xtrace prompt_subst

# work
[[ -f ~/.config/.aliases_work ]] && . ~/.config/.aliases_work

#==============
# setopt KSH_GLOB
#==============
# enables: rm -- !(*.dmg|*.txt)
#-------------o---------------

#=====================
setopt extended_glob
#=====================
# enables: rm -- ^*.dmg, rm -- ^*.(dmg|txt)
#-------------o---------------

# adds completion to alias arguments
unsetopt complete_aliases

# extend fpath BEFORE compinit so #compdef directives in our completions get registered
[[ -n "$ZDOTDIR" ]] && fpath=($ZDOTDIR/completions $fpath)

# only source if you dont login from a terminal
[[ -o login ]] || source $ZDOTDIR/.zprofile
#COLEMAK DOTFILES
#!  https://rgoswami.me/posts/colemak-dots-refactor/
#
#autoload -U colors && colors   # Load colors
#PS1="%B%{$fg[red]%}[%{$fg[yellow]%}%n%{$fg[green]%}@%{$fg[blue]%}%M %{$fg[magenta]%}%~%{$fg[red]%}]%{$reset_color%}$%b "

if [[ -d "$HOME/.oh-my-zsh" ]];then
	export ZSH="$HOME/.oh-my-zsh" ||
    if [[ -n "$(command -v compinit)" ]];then
        autoload -Uz compinit && compinit
    fi
fi


# See https://github.com/ohmyzsh/ohmyzsh/wiki/Themes
#echo $RANDOM_THEME
#ZSH_THEME_RANDOM_CANDIDATES=( "robbyrussell" "agnoster" )
#ZSH_THEME="random"
#
# ZSH_THEME="af-magic"
#ZSH_THEME="agnoster"
# ZSH_THEME="amuse"
# ZSH_THEME="daivasmara"
if [[ $(whoami) != root ]]; then
	ZSH_THEME="aussiegeek_edited"
	# ZSH_THEME="amuse"
else
	ZSH_THEME="afowler"
fi

# Preferred editor for local and remote sessions
[[ -n $SSH_CONNECTION ]] && color echo "came to visit? enjoy your stay"

#==========
#FUNCTIONS
#==========
#to open man in vim
# function manv() {
#     for arg in "$@"; do
# nvim -c 'execute "normal! :let no_man_maps = 1\<cr>:runtime ftplugin/man.vim\<cr>:Man '"${arg}"'\<cr>:wincmd o\<cr>"'
# done
# }

# Change cursor shape for different vi modes.
function zle-keymap-select {
	if [[ ${KEYMAP} == vicmd ]] ||
		[[ $1 = 'block' ]]; then
		echo -ne '\e[1 q'
	elif [[ ${KEYMAP} == main ]] ||
		[[ ${KEYMAP} == viins ]] ||
		[[ ${KEYMAP} = '' ]] ||
		[[ $1 = 'beam' ]]; then
		echo -ne '\e[5 q'
	fi
}
zle -N zle-keymap-select
zle-line-init() {
	zle -K viins # initiate `vi insert` as keymap (can be removed if `bindkey -V` has been set elsewhere)
	echo -ne "\e[5 q"
}
zle -N zle-line-init
echo -ne '\e[5 q'                # Use beam shape cursor on startup.
preexec() { echo -ne '\e[5 q'; } # Use beam shape cursor for each new prompt.

# # in archlinux put the archlinux plugin!
# docker adds completion for docker commands, same docker compose
##set history size
[ ! -d "$HOME/.cache/zsh" ] &&\
    mkdir -p "$HOME/.cache/zsh"
# plugins=(copybuffer dirhistory jsontools)
plugins=(
	git
  zsh-autosuggestions
  zsh-syntax-highlighting
  fzf-zsh-plugin # to update version, delete the ~/.fzf folder
)

# if [[ "$(hostname)" != "hagane" ]]; then
#     plugins+=('kube-ps1')
# fi
# if [[ "$(hostname)" != "hagane" ]]; then
#     plugins+=('kube-ps1')
# fi
. "$ZSH/oh-my-zsh.sh"


if grep -q "kube-ps1" <<<"$plugins"; then
  KUBE_PS1_SYMBOL_PADDING=true
  PROMPT='$(kube_ps1) '$PROMPT
fi

#==============
# KEYBINDINGS
#==============
# KEYTIMEOUT makes entering normal mode instant
KEYTIMEOUT=1 
# so you can use backspace after esc
# Enable Ctrl-x-e to edit command line
# Vi style:
bindkey -v

[[ -f ~/.fzf/bin/fzf ]] && eval "$(fzf --zsh)"
# bindkey '^R' history-incremental-search-backward
# use this for patterns, globs etc
# bindkey '^R' history-incremental-pattern-search-backward

#to fix the backspace problem
bindkey "^?" backward-delete-char
#to fix the backspace shift problem
bindkey "^[[127;2u" backward-delete-char

#to fix the space shift problem, inserts a space
bindkey -s "^[[32;2u" " "
bindkey -s "^[i" "^[OC"
bindkey -s "^[h" "^[OD"
# Yank to the system clipboard
function vi-yank-xclip {
    zle vi-yank
    # if macos use pbcopy
    if [[ "$(uname)" == "Darwin" ]]; then
      echo "$CUTBUFFER" | pbcopy
      return
    fi
    echo "$CUTBUFFER" | xclip -sel clipboard
}

zle -N vi-yank-xclip
bindkey -M vicmd 'y' vi-yank-xclip



# to delete word using ctrl and backspace
bindkey "^[[127;5u" backward-delete-word

# Colemak.
bindkey -M vicmd "h" backward-char
bindkey -M vicmd "n" down-line-or-history
bindkey -M vicmd "e" up-line-or-history
bindkey -M vicmd "i" forward-char
bindkey -M vicmd "l" vi-insert
bindkey -M vicmd "L" vi-insert-bol
bindkey -M vicmd "k" vi-repeat-search
bindkey -M vicmd "K" vi-rev-repeat-search
bindkey -M vicmd "0" beginning-of-line
bindkey -M vicmd "$" end-of-line
bindkey -M vicmd "j" vi-forward-word-end
bindkey -M vicmd "J" vi-forward-blank-word-end
bindkey -M vicmd v edit-command-line
# Sane Undo, Redo, Backspace, Delete.
bindkey -M vicmd "u" undo
bindkey -M vicmd "U" redo
bindkey -M vicmd "^?" backward-delete-char
bindkey -M vicmd "^[[3~" delete-char

# Use vim keys in tab complete menu:
bindkey -M menuselect 'h' vi-backward-char
bindkey -M menuselect 'e' vi-up-line-or-history
bindkey -M menuselect 'i' vi-forward-char
bindkey -M menuselect 'n' vi-down-line-or-history
bindkey -v '^?' backward-delete-char
bindkey '^[.' insert-last-word

# cl", cl', cl`, dl", etc
autoload -U select-quoted
zle -N select-quoted
for m in visual viopp; do
        for c in {a,l}{\',\",\`}; do
                bindkey -M $m $c select-quoted
        done
done

# cl{, cl(, cl<, dl{, etc
autoload -U select-bracketed
zle -N select-bracketed
for m in visual viopp; do
        for c in {a,l}${(s..)^:-'()[]{}<>bB'}; do
                bindkey -M "$m" "$c" select-bracketed
        done
done


bindkey -M vicmd "v" visual-mode
bindkey -M vicmd "" edit-command-line

# insert mode
bindkey '^H' backward-kill-word

# in visual mode move right with i
bindkey -M visual "i" vi-forward-char
bindkey -M visual "lw" select-in-word
bindkey -M visual "lW" select-in-blank-word
bindkey -M visual "lj" select-in-shell-word
bindkey -M visual "lJ" select-in-blank-shell-word
bindkey -M visual "j" vi-forward-word-end


# Compilation flags
# export ARCHFLAGS="-arch x86_64"

doge() {
	_fzf_complete --multi --reverse --prompt="doge> " -- "$@" < <(
		echo very
		echo wow
		echo such
		echo doge
	)
}

# control
bindkey -s "^n" "stn^M"

bindkey -s "^z" "gwts^M"
# alt
bindkey -s 'w' 'nw^M' # wiki
bindkey -s 'N' '$UTILITIES/grep/lgnotes^M' # projects and work
bindkey -s 'f' '$UTILITIES/tmux/nf^M' # projects and work
bindkey -s 'd' '$UTILITIES/tmux/nd^M' # start something new
bindkey -s 't' '$UTILITIES/tmux/nt^M' # notes
bindkey -s 'l' '$UTILITIES/tmux/nt learn^M' # notes
bindkey -s 'q' '$UTILITIES/tmux/ant^M' # notes
bindkey -s 'T' '$UTILITIES/tmux/ant todo^M' # notes
bindkey -s 'I' '$UTILITIES/tmux/ant ideas^M' # notes
bindkey -s 'g' '$UTILITIES/tmux/nf ~/repos 3^M' # projects and work
# bindkey -s 'p' 'vf ^M'
bindkey -s '^a' 'cdfzf ^M'
bindkey -s '^p' 'vf ^M'
bindkey -s '^g' 'vfg ^M'
bindkey -s 'D' 'vf $HOME/.config ^M'
# bindkey -s 'z' 'vf  "$LEARN"^M'
# bindkey -s 'z' '. cf  "$LEARN"^M'
bindkey -s 'm' 'scripts^M'
bindkey -s 'M' 'runscript^M'
# bindkey -s 'M' '. cf  "$SCRIPTS"^M'
bindkey -s 'o' '**	'
# tested, this shows stderr correctly on new terminal window

# this is used for previous command
# bindkey -s '.' 'setsid st &>/dev/null^M'
bindkey -s 'r' 'live_grep^M'
bindkey -s 'R' 'setsid st ranger &>/dev/null^M'

_fzf_compgen_path() {
	fd --hidden --follow . "$1"
}
# Use fd to generate the list for directory completion
_fzf_compgen_dir() {
	fd --type d --hidden --follow . "$1"
}

# ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE
#ZSH_AUTOSUGGEST_STRATEGY
#
# [[ -d $PROGRAMS/zsh-plugins/zsh-syntax-highlighting ]] &&
# 	. $PROGRAMS/zsh-plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh
# [[ -d $PROGRAMS/zsh-plugins/zsh-autosuggestions ]] &&
# 	. $PROGRAMS/zsh-plugins/zsh-autosuggestions/zsh-autosuggestions.plugin.zsh

# autosuggestions keybindings
# autosuggest-accept: Accepts the current suggestion.
# autosuggest-execute: Accepts and executes the current suggestion.
# autosuggest-clear: Clears the current suggestion.
# autosuggest-fetch: Fetches a suggestion (works even when suggestions are disabled).
# autosuggest-disable: Disables suggestions.
# autosuggest-enable: Re-enables suggestions.
# autosuggest-toggle: Toggles between enabled/disabled suggestions.

bindkey "^ " autosuggest-execute
# bindkey "^" autosuggest-toggle


# LESSKEYIN lives in .zprofile so non-interactive `zsh -lc` picks it up too.


# install https://github.com/relastle/pmy
# config
#https://github.com/relastle/pmy/wiki/Gallery#git-cherry-pickcp

setopt COMBINING_CHARS  # allows emojis in the prompt

# shellcheck source=/dev/null
[[ -f "$ZDOTDIR/.aliases" ]] && . "$ZDOTDIR/.aliases" # old aliases

# shellcheck source=/dev/null
[[ -f ~/.config/.aliases ]] && . ~/.config/.aliases # new aliases
[[ -f "$ZDOTDIR/.auto_aliases" ]] && . $ZDOTDIR/.auto_aliases
[[ -f "$ZDOTDIR/pr-prompt.zsh" ]] && . "$ZDOTDIR/pr-prompt.zsh"
[[ -f ~/.opam/ ]] && eval $(opam env)


# put settings here, since oh-my-zsh sets it's own settings

export HISTSIZE=500000
export SAVEHIST=500000
export HISTFILE="$HOME/.config/.zsh_history"
setopt EXTENDED_HISTORY # add timestamp to history file entries
setopt SHARE_HISTORY # Share history between multiple interactive shells
setopt HIST_IGNORE_ALL_DUPS # Delete old recorded entry if new entry is a duplicate.
setopt HIST_FCNTL_LOCK # Helps prevent corruption when multiple shells write to history
unsetopt HIST_IGNORE_SPACE

# A crash can leave NUL bytes in the history file, and zsh then ignores typed commands.
# Strips them before zsh reads the file, and keeps the last 7 daily backups.
protect_history() (
	umask 077
	local backup_dir="$HOME/.cache/zsh/history"
	local today="$backup_dir/daily-$(date +%Y-%m-%d)"
	local clean="$HISTFILE.clean.$$"
	[[ -s "$HISTFILE" ]] || return 0
	command mkdir -p "$backup_dir" || return 1

	if ! LC_ALL=C tr -d '\0' <"$HISTFILE" | cmp -s - "$HISTFILE"; then
		command cp "$HISTFILE" "$backup_dir/corrupt-$(date +%Y-%m-%d-%H%M%S)" || return 1
		LC_ALL=C tr -d '\0' <"$HISTFILE" >|"$clean" && command mv -f "$clean" "$HISTFILE" || return 1
		echo "zsh history was corrupt and got repaired, original in $backup_dir"
	fi

	[[ -e "$today" ]] && return 0
	command cp "$HISTFILE" "$today"
	# (N) allows no matches, (On) sorts names newest first
	local backups=("$backup_dir"/daily-*(NOn))
	((${#backups} > 7)) && command rm -f -- "${backups[@]:7}"
	return 0
)
protect_history


if command -v aws_completer &>/dev/null; then
    autoload bashcompinit && bashcompinit
    complete -C '/usr/local/bin/aws_completer' aws
fi

if [[ -f $PWD/.venv/bin/activate ]]; then
    source .venv/bin/activate
fi

# function cd {
#    builtin cd "$@"
#    if [[ -f .venv/bin/activate ]]; then
#        source .venv/bin/activate
#    fi
# }
