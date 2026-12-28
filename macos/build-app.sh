#!/bin/bash
# Builds "FF6 HD-2D.app" for Apple Silicon from the official Windows release.
# Usage: macos/build-app.sh [output-dir]     (WORK=/path keeps downloads and build files there)
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="${1:-$PWD}"; mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
WORK="${WORK:-$(mktemp -d)}"; mkdir -p "$WORK/dl"; WORK="$(cd "$WORK" && pwd)"
APP="$OUT/FF6 HD-2D.app"; RES="$APP/Contents/Resources"

GAME_VERSION=1.0.0a
GH=https://github.com
die(){ echo "error: $*" >&2; exit 1; }
[ "$(uname -s)-$(uname -m)" = Darwin-arm64 ] || die "this needs an Apple Silicon Mac"
[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 26 ] || die "this needs macOS 26 or later"
arch -x86_64 /usr/bin/true 2>/dev/null || die "install Rosetta first: softwareupdate --install-rosetta"
SDKROOT="$(xcrun --show-sdk-path)" || die "install Xcode or its command line tools"
[ ! -e "$APP" ] || die "$APP already exists; move it away first"
case "$WORK" in *' '*) die "WORK must not contain spaces";; esac

fetch(){ # file sha256 url
  local f="$WORK/dl/$1"
  [ -f "$f" ] || { curl -fsSL --retry 3 -o "$f.part" "$3" && mv "$f.part" "$f"; }
  echo "$2  $f" | shasum -a 256 -c - >/dev/null || { echo "checksum mismatch: $1" >&2; return 1; }
}
echo "==> Downloading"
pids=()
fetch game.zip a7fa769929ba2129b112a6e3d9addae479de7a60cc727d689d021519022d8a6a "$GH/saieno/FF6-HD2D/releases/download/$GAME_VERSION/FF6-HD-2D-$GAME_VERSION-windows-x86_64.zip" & pids+=($!)
fetch wine.tar.xz 65b8b5c9a3efce2c9048e3f1210d2e16800266fd641b4ed608a74332fad23a40 "$GH/Gcenx/macOS_Wine_builds/releases/download/11.23/wine-devel-11.23-macos-x64.tar.xz" & pids+=($!)
fetch mesa-win.7z fd4038ac84d1e95b72675178c9fe02b92ae5eb8b8683d3bfe64c21704944e97e "$GH/pal1000/mesa-dist-win/releases/download/26.3.3/mesa3d-26.3.3-release-mingw.7z" & pids+=($!)
fetch mesa.tar.xz 36d5dd6f96244ceb3ab27e93cd20da63c8c57800151d032955d4d7adc81df025 "https://archive.mesa3d.org/mesa-26.3.3.tar.xz" & pids+=($!)
fetch translator.tgz 8ddafd91be7e8028dd79472e91b6ea981c63131d4c7047a7f51457638a04cadc "$GH/KhronosGroup/SPIRV-LLVM-Translator/archive/refs/tags/v22.1.6.tar.gz" & pids+=($!)
fetch micromamba 0d6a447ffb45a422089b10da0ee284a975e3c511e8445d561ce527626c542324 "$GH/mamba-org/micromamba-releases/releases/download/2.10.0-1/micromamba-osx-64" & pids+=($!)
fetch llvm-mingw.tar.xz b4351e7d29b9b0a706802a29e9006b0c617e06608d8d781d521d463c783bf46c "$GH/mstorsjo/llvm-mingw/releases/download/20261215/llvm-mingw-20261215-ucrt-macos-universal.tar.xz" & pids+=($!)
fetch zlib.tgz bb329a0a2cd0274d05519d61c667c062e06990d72e125ee2dfa8de64f0119d16 "$GH/madler/zlib/releases/download/v1.3.2/zlib-1.3.2.tar.gz" & pids+=($!)
for p in "${pids[@]}"; do wait "$p" || die "a download failed"; done

echo "==> Unpacking"
for d in game wine mesa-win mesa translator llvm-mingw zlib; do rm -rf "${WORK:?}/$d"; mkdir "$WORK/$d"; done
ditto -xk "$WORK/dl/game.zip" "$WORK/game"
tar xf "$WORK/dl/wine.tar.xz" -C "$WORK/wine"
tar xf "$WORK/dl/mesa-win.7z" -C "$WORK/mesa-win"
tar xf "$WORK/dl/mesa.tar.xz" -C "$WORK/mesa" --strip-components 1
tar xf "$WORK/dl/translator.tgz" -C "$WORK/translator" --strip-components 1
tar xf "$WORK/dl/llvm-mingw.tar.xz" -C "$WORK/llvm-mingw" --strip-components 1
tar xf "$WORK/dl/zlib.tgz" -C "$WORK/zlib" --strip-components 1
patch -s -d "$WORK/mesa" -p1 < "$HERE/mesa-windows-shader-cache.patch"

echo "==> Installing the x86_64 build tools into $WORK (nothing is installed system-wide)"
chmod +x "$WORK/dl/micromamba"
export MAMBA_ROOT_PREFIX="$WORK/mamba"; ENVP="$WORK/env"
[ -x "$ENVP/bin/meson" ] || "$WORK/dl/micromamba" create -y -q --no-rc -p "$ENVP" -c conda-forge --platform osx-64 \
  python=3.12 meson=1.13.1 ninja=1.13.2 pkg-config=0.29.2 bison=3.8.2 flex=2.6.4 mako=1.4.3 pyyaml=6.0.5 packaging=26.4 \
  llvmdev=22.1.8 clangdev=22.1.8 libclc=22.1.8 libllvmspirv22=22.1.6 spirv-tools=2026.5 zlib=1.3.2 libxml2-devel=2.15.4 \
  > "$WORK/tools.log" 2>&1 || die "tool setup failed; see $WORK/tools.log"
# conda-forge ships the translator library without headers or a pkg-config file.
mkdir -p "$ENVP/include/LLVMSPIRVLib"; cp "$WORK"/translator/include/* "$ENVP/include/LLVMSPIRVLib/"
ln -sf libLLVMSPIRVLib.22.1.dylib "$ENVP/lib/libLLVMSPIRVLib.dylib"
printf 'prefix=%s\nName: LLVMSPIRVLib\nDescription: SPIR-V translator\nVersion: 22.1.6.0\nLibs: -L${prefix}/lib -lLLVMSPIRVLib\nCflags: -I${prefix}/include\n' "$ENVP" > "$ENVP/lib/pkgconfig/LLVMSPIRVLib.pc"

echo "==> Building the KosmicKrisp Vulkan driver"
(
  export SDKROOT PATH="$ENVP/bin:/usr/bin:/bin:/usr/sbin" PKG_CONFIG_PATH="$ENVP/lib/pkgconfig:$ENVP/share/pkgconfig"
  export CC="/usr/bin/clang -arch x86_64" CXX="/usr/bin/clang++ -arch x86_64" OBJC="/usr/bin/clang -arch x86_64" OBJCXX="/usr/bin/clang++ -arch x86_64"
  export LDFLAGS="-Wl,-rpath,$ENVP/lib"
  rm -rf "$WORK/build"
  arch -x86_64 "$ENVP/bin/python" "$ENVP/bin/meson" setup "$WORK/build" "$WORK/mesa" --buildtype=release -Db_ndebug=true \
    -Dvulkan-drivers=kosmickrisp -Dgallium-drivers= -Dopengl=false -Dglx=disabled -Degl=disabled -Dgbm=disabled \
    -Dgles1=disabled -Dgles2=disabled -Dplatforms=macos -Dllvm=enabled -Dshared-llvm=enabled -Dvideo-codecs= -Dzstd=disabled
  arch -x86_64 "$ENVP/bin/ninja" -C "$WORK/build" src/kosmickrisp/vulkan/libvulkan_kosmickrisp.dylib
) > "$WORK/driver.log" 2>&1 || die "driver build failed; see $WORK/driver.log"

echo "==> Building the OpenGL driver with a working shader cache"
(
  T="$WORK/llvm-mingw/bin/x86_64-w64-mingw32"
  cd "$WORK/zlib"
  for f in adler32 compress crc32 deflate gzclose gzlib gzread gzwrite infback inffast inflate inftrees trees uncompr zutil; do "$T-clang" -O2 -c $f.c -o $f.o; done
  "$T-ar" rcs libz.a ./*.o
  printf 'Name: zlib\nDescription: zlib\nVersion: 1.3.2\nLibs: -L%s -lz\nCflags: -I%s\n' "$WORK/zlib" "$WORK/zlib" > zlib.pc
  cat > "$WORK/cross.ini" <<C
[binaries]
c = '$T-clang'
cpp = '$T-clang++'
ar = '$T-ar'
strip = '$T-strip'
windres = '$T-windres'
pkg-config = '$ENVP/bin/pkg-config'
[properties]
pkg_config_libdir = '$WORK/zlib'
needs_exe_wrapper = true
[built-in options]
c_link_args = ['-static']
cpp_link_args = ['-static']
[host_machine]
system = 'windows'
cpu_family = 'x86_64'
cpu = 'x86_64'
endian = 'little'
C
  export SDKROOT PATH="$ENVP/bin:/usr/bin:/bin:/usr/sbin"
  rm -rf "$WORK/build-win"
  arch -x86_64 "$ENVP/bin/python" "$ENVP/bin/meson" setup "$WORK/build-win" "$WORK/mesa" --cross-file "$WORK/cross.ini" --buildtype=release -Db_ndebug=true \
    -Dgallium-drivers=zink -Dvulkan-drivers= -Dplatforms=windows -Dllvm=disabled -Dgles1=disabled -Dgles2=disabled -Degl=disabled \
    -Dshader-cache=enabled -Dzstd=disabled -Dvideo-codecs= -Dbuild-tests=false -Dspirv-tools=disabled
  arch -x86_64 "$ENVP/bin/ninja" -C "$WORK/build-win"
) > "$WORK/opengl.log" 2>&1 || die "OpenGL driver build failed; see $WORK/opengl.log"

echo "==> Assembling the app"
mkdir -p "$APP/Contents/MacOS" "$RES/driver/win" "$RES/driver/win-software" "$RES/licenses"
cp "$HERE/Info.plist" "$APP/Contents/Info.plist"
install -m 755 "$HERE/launcher.sh" "$APP/Contents/MacOS/ff6hd"
install -m 755 "$HERE/update.sh" "$RES/update.sh"
cp -R "$WORK/wine/Wine Devel.app/Contents/Resources/wine" "$RES/wine"
EXE="$(find "$WORK/game" -name ff6hd.exe -type f | head -1)"; [ -n "$EXE" ] || die "ff6hd.exe not found in the release"
cp -R "$(dirname "$EXE")" "$RES/game"; echo "$GAME_VERSION" > "$RES/game/VERSION"
cp "$WORK/build-win/src/gallium/targets/wgl/libgallium_wgl.dll" "$WORK/build-win/src/gallium/targets/libgl-gdi/opengl32.dll" "$RES/driver/win/"
cp "$WORK"/mesa-win/x64/{opengl32,libgallium_wgl}.dll "$RES/driver/win-software/"
cp -p "$RES"/driver/win/*.dll "$RES/game/"
DRV="$RES/driver/libvulkan_kosmickrisp.dylib"
cp "$WORK/build/src/kosmickrisp/vulkan/libvulkan_kosmickrisp.dylib" "$DRV"
cp -L "$ENVP/lib/libz.1.dylib" "$ENVP/lib/libSPIRV-Tools.dylib" "$RES/driver/"; chmod u+w "$RES"/driver/*.dylib
otool -l "$DRV" | awk '/LC_RPATH/{f=1} f&&/ path /{print $2;f=0}' | while read -r r; do install_name_tool -delete_rpath "$r" "$DRV" 2>/dev/null; done
install_name_tool -add_rpath @loader_path "$DRV" 2>/dev/null
for f in "$RES"/driver/*.dylib; do codesign -f -s - "$f" 2>/dev/null; done
echo '{"ICD":{"api_version":"1.4.0","library_path":"./libvulkan_kosmickrisp.dylib"},"file_format_version":"1.0.0"}' > "$RES/driver/icd.json"
cp "$WORK/mesa/docs/license.rst" "$RES/licenses/mesa-license.rst"
cat > "$RES/licenses/SOURCES.txt" <<'T'
Wine 11.23 (LGPL-2.1+): https://github.com/Gcenx/macOS_Wine_builds/releases/tag/11.23
Mesa 26.3.3 (mostly MIT): https://archive.mesa3d.org/mesa-26.3.3.tar.xz
Mesa Windows DLLs for software rendering: https://github.com/pal1000/mesa-dist-win/releases/tag/26.3.3
SPIRV-Tools (Apache-2.0) and zlib (zlib license): conda-forge packages
Game: https://github.com/saieno/FF6-HD2D, unmodified. See game/notices.
T
echo "==> Done: $APP"
