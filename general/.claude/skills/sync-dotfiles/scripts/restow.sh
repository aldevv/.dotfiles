#!/usr/bin/env bash
# Restow one dotfiles package, then make sure every newly-added file is linked.
#
# Usage: git diff ... --name-only --diff-filter=A | grep "^<pkg>/" | restow.sh <pkg>
#
# Stow refuses to touch links it didn't create ("existing target is not owned
# by stow") and aborts the whole package. Links that already resolve to the
# package's own file are safe to drop and let stow recreate, so they are
# replaced automatically. Real files and links pointing anywhere else are left
# alone and reported.

set -uo pipefail

pkg=$1
dotfiles="$HOME/.dotfiles"
export $(grep -v '^#' ~/.machine_metadata | xargs)

case "$pkg" in
skills) echo "skip $pkg: on-demand skills, never stowed"; exit 0 ;;
steamdeck) [ "$id" != "steamdeck" ] && { echo "skip $pkg restow (machine id=$id, not steamdeck)"; exit 0; } ;;
esac

cd "$dotfiles" || exit 1

removed=()
while IFS= read -r rel; do
	dest="$HOME/$rel"
	if [ -L "$dest" ] && [ "$(readlink -f "$dest")" = "$(readlink -f "$dotfiles/$pkg/$rel")" ]; then
		rm "$dest"
		removed+=("$rel")
		echo "replaced unowned link $rel"
	else
		echo "conflict left alone: $rel"
	fi
done < <(stow -n -R "$pkg" 2>&1 | sed -n 's/^  \* existing target is not owned by stow: //p')

stow -R "$pkg" 2>&1 | grep -v '^BUG in find_stowed_path' || true

# Stow aborts the whole package on any other conflict, so put back every link
# removed above that it didn't recreate.
# ${arr[@]+...} form: bash 3.2 (macOS) treats an empty array as unbound under set -u.
for rel in ${removed[@]+"${removed[@]}"}; do
	dest="$HOME/$rel"
	[ -e "$dest" ] || [ -L "$dest" ] && continue
	ln -s "$dotfiles/$pkg/$rel" "$dest"
	echo "restored link $rel (stow did not recreate it)"
done

while IFS= read -r src; do
	rel=${src#"${pkg}"/}
	dest="$HOME/$rel"
	expected="$dotfiles/$src"
	# -e (not -L): with directory folding, $dest is a regular file reached
	# through a folded parent; rm on it would delete the package's real file.
	if [ -e "$dest" ] && [ "$(readlink -f "$dest")" = "$(readlink -f "$expected")" ]; then
		continue
	fi
	rm -rf "$dest"
	mkdir -p "$(dirname "$dest")"
	ln -sfn "$expected" "$dest"
	echo "manually linked $rel"
done
