#!/usr/bin/env bash
# Stand-in for Claude Code's workspace-trust screen (text and keys copied from
# claude 2.1.341): Down moves to "Yes", Enter confirms. On "Yes" it writes
# "accepted" to $1 and shows the ready footer; on "No" it writes "refused".
out=$1
sel=0
draw() {
  clear
  echo " Accessing workspace:"
  echo
  echo " $PWD"
  echo
  echo " Quick safety check: Is this a project you created or one you trust?"
  echo
  if [ "$sel" = 0 ]; then
    echo " ❯ No, exit"
    echo "   Yes, I trust this folder"
  else
    echo "   No, exit"
    echo " ❯ Yes, I trust this folder"
  fi
  echo
  echo " enter to confirm · esc to cancel"
}
draw
while IFS= read -rsn1 key; do
  case "$key" in
    $'\e')
      read -rsn2 rest
      [ "$rest" = "[B" ] && sel=1
      [ "$rest" = "[A" ] && sel=0
      draw
      ;;
    "")
      if [ "$sel" = 1 ]; then
        echo accepted >"$out"
        clear
        echo "  ⏵⏵ bypass permissions on (shift+tab to cycle)"
        sleep 300
      fi
      echo refused >"$out"
      exit 0
      ;;
  esac
done
