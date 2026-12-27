#!/bin/zsh
# ./web.sh build | serve | test <pictures folder>. The work is done by the web tools all the games share, in BBCGameKit.
KIT="${BBCGAMEKIT:-$HOME/Developer/BBCGameKit}"
if [[ ! -x "$KIT/Web/web.sh" ]]; then
  echo "Clone https://github.com/Redbreva/BBCGameKit to $KIT first, or set BBCGAMEKIT to where it is." >&2
  exit 1
fi
exec "$KIT/Web/web.sh" "${0:A:h}" "$@"
