#!/bin/bash
# FF6HD_SOFTWARE=1 uses the slow CPU renderer; FF6HD_DATA moves the data folder.
R="$(cd "$(dirname "$0")/../Resources" && pwd)"
DATA="${FF6HD_DATA:-$HOME/Library/Application Support/FF6-HD2D}"
mkdir -p "$DATA"
export WINEPREFIX="$DATA/prefix" WINEDEBUG="${WINEDEBUG:--all}"
export WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d;opengl32=n"
if [ -n "$FF6HD_SOFTWARE" ]; then
  export GALLIUM_DRIVER=llvmpipe; DLLS="$R/driver/win-software"
else
  DLLS="$R/driver/win"
  export GALLIUM_DRIVER=zink VK_DRIVER_FILES="$R/driver/icd.json"
  export MESA_GL_VERSION_OVERRIDE=4.5 MESA_GLSL_VERSION_OVERRIDE=450
fi
"$R/update.sh" "$DATA" >"$DATA/last-run.log" 2>&1
GAME="$DATA/game/$(cat "$DATA/game/current" 2>/dev/null || echo none)"
[ -f "$GAME/ff6hd.exe" ] || GAME="$R/game"
cd "$GAME" || exit 1
# -p keeps the timestamps, which are part of the shader cache key.
for f in opengl32.dll libgallium_wgl.dll; do cmp -s "$DLLS/$f" "$f" || cp -p "$DLLS/$f" "$f"; done
echo "[start-dir] $GAME" >>"$DATA/last-run.log"
exec "$R/wine/bin/wine" ff6hd.exe "$@" >>"$DATA/last-run.log" 2>&1
