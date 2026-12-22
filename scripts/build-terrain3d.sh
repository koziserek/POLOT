#!/usr/bin/env bash
# Fetch the Terrain3D plugin (https://github.com/TokisanGames/Terrain3D, MIT)
# at a pinned release and build its library for Linux x86-64, debug and
# release, into godot/addons/terrain_3d/ where its .gdextension expects it.
# Nothing of it is committed: run this once before opening a map that has a
# Terrain3D node in it, and again when the pin below changes.
#   scripts/build-terrain3d.sh [--windows | --macos]
# With --windows, its release library for 64-bit Windows instead, for the
# Windows build (scripts/build-release.sh --windows), put beside the Linux
# ones, built by MinGW's GCC. With --macos, the release library for macOS
# (Apple Silicon and Intel in one), which is not built but taken out of the
# plugin's own release, checked against its hash.
#
# The library is built by zig as the C/C++ compiler, against glibc 2.31 and
# with its C++ library linked in, as cargo-zigbuild builds ours for
# scripts/build-release.sh: one build serves the editor, the game run from
# here and the build handed out. Needs git and Nix (for scons, zig, python3).
# About 6 minutes on 8 cores the first time; seconds afterwards (zig keeps
# what it compiled in its cache).
set -euo pipefail

# v1.1.0-stable: supports Godot 4.5 to 4.8. Its godot-cpp is built against
# the 4.5 API, which later engines load (GDExtension is forward compatible).
TAG=v1.1.0-stable
REV=629bbd65526bbdc3d1aa371840c7028055c30b02
GODOT_CPP=60b5a4196de8442b43b32ba68ebe1e79cfcb762f
ROOT=$(cd "$(dirname "$0")/.." && pwd)
THIRD=${POLOT_THIRD_PARTY:-$ROOT/third_party}
RELEASE_SHA256=51b78bc758f5759cbc8eaaab14e5cf4e8661717e265fdd760f5abf945f15b243
SRC=$THIRD/terrain3d
ADDON=$ROOT/godot/addons/terrain_3d
JOBS=${JOBS:-8}

if [ "${1:-}" = --macos ]; then
    [ -d "$ADDON/bin" ] || { echo "Build the Linux libraries first (scripts/build-terrain3d.sh)"; exit 1; }
    ZIP=$THIRD/terrain3d-release/Terrain3D_$TAG.zip
    mkdir -p "$(dirname "$ZIP")"
    [ -s "$ZIP" ] || curl -fsSL -o "$ZIP" "https://github.com/TokisanGames/Terrain3D/releases/download/$TAG/Terrain3D_$TAG.zip"
    echo "$RELEASE_SHA256  $ZIP" | sha256sum -c --quiet || { echo "$ZIP is not the release expected"; exit 1; }
    UNPACKED=$(mktemp -d "$THIRD/terrain3d-release/unpacked.XXXXXX")
    trap 'rm -rf "$UNPACKED"' EXIT
    nix shell nixpkgs#unzip -c unzip -q "$ZIP" 'addons/terrain_3d/bin/libterrain.macos.release.framework/*' -d "$UNPACKED"
    # Its label says macOS 26, the one it was built on, but it uses nothing
    # newer than macOS 11 has: say so. (The app is signed after this.)
    nix shell nixpkgs#python3 -c python3 -I "$ROOT/scripts/macos_min_version.py" \
        "$UNPACKED/addons/terrain_3d/bin/libterrain.macos.release.framework/libterrain.macos.release" 11.0
    rm -rf "$ADDON/bin/libterrain.macos.release.framework"
    mv "$UNPACKED/addons/terrain_3d/bin/libterrain.macos.release.framework" "$ADDON/bin/"
    ls -l "$ADDON/bin/libterrain.macos.release.framework"
    exit 0
fi

if ! command -v scons >/dev/null || ! command -v zig >/dev/null; then
    command -v nix >/dev/null || { echo "Needs scons, zig and python3, or Nix to fetch them"; exit 1; }
    exec nix shell nixpkgs#scons nixpkgs#zig nixpkgs#python3 nixpkgs#git -c "$0" "$@"
fi

if [ ! -d "$SRC/.git" ]; then
    git init -q "$SRC"
    git -C "$SRC" remote add origin https://github.com/TokisanGames/Terrain3D.git
fi
if [ "$(git -C "$SRC" rev-parse -q --verify HEAD 2>/dev/null)" != "$REV" ]; then
    echo "== Fetching Terrain3D $TAG"
    git -C "$SRC" fetch -q --depth 1 origin "$REV"
    git -C "$SRC" checkout -q -f FETCH_HEAD
fi
git -C "$SRC" submodule update -q --init --depth 1
[ "$(git -C "$SRC/godot-cpp" rev-parse HEAD)" = "$GODOT_CPP" ] \
    || { echo "godot-cpp is not at $GODOT_CPP"; exit 1; }

# scons runs the compiler by the name "clang" (use_llvm) with an environment
# of its own: these two stand in for it, as zig aimed at glibc 2.31. zig
# knows no -march=x86-64 (it wants -mcpu), brings its own static libc++, and
# tells what it links by the file's ending, which scons gives as ".os".
# What zig links has no __cxa_finalize on unloading, so the destructors of
# its statics would be run at exit from a library Godot has already unloaded
# (a segfault as Godot quits): -z nodelete keeps it loaded until then.
WRAP=$SRC/.zig
mkdir -p "$WRAP/cache"
for tool in cc c++; do
    name=clang; [ $tool = c++ ] && name=clang++
    cat >"$WRAP/$name" <<EOF
#!/bin/sh
export ZIG_GLOBAL_CACHE_DIR="$WRAP/cache" ZIG_LOCAL_CACHE_DIR="$WRAP/cache"
link=1; for a; do [ "\$a" = -c ] && link=0; done
for a; do shift; case "\$a" in
	-march=x86-64) set -- "\$@" -mcpu=x86_64;;
	-static-libgcc|-static-libstdc++) ;;
	*.os) if [ \$link = 1 ]; then ln -f "\$a" "\$a.o"; set -- "\$@" "\$a.o"; else set -- "\$@" "\$a"; fi;;
	*) set -- "\$@" "\$a";;
esac; done
[ \$link = 1 ] && set -- "\$@" -Wl,-z,nodelete
exec "$(command -v zig)" $tool -target x86_64-linux-gnu.2.31 "\$@"
EOF
    chmod +x "$WRAP/$name"
done

cd "$SRC"
if [ "${1:-}" = --windows ]; then
    # MinGW's GCC, as godot-cpp is built with for Windows (built by zig the
    # library loads, but godot-cpp's engine classes go unregistered in it:
    # "Cannot find instance binding callbacks", and no terrain is drawn).
    # Nixpkgs' MinGW threads through mcfgthread, whose headers scons (which
    # keeps its own environment) does not see: wrappers add them, and link
    # everything in statically, so that the DLL needs only Windows' own.
    MINGW=$(nix build --no-link --print-out-paths nixpkgs#pkgsCross.mingw-msvcrt-x86_64.buildPackages.gcc | tail -1)/bin
    MCF=$(nix build --no-link --print-out-paths nixpkgs#pkgsCross.mingw-msvcrt-x86_64.windows.mcfgthreads.out | tail -1)
    MCF_DEV=$(nix build --no-link --print-out-paths nixpkgs#pkgsCross.mingw-msvcrt-x86_64.windows.mcfgthreads.dev | tail -1)
    WIN=$SRC/.mingw
    mkdir -p "$WIN"
    for tool in gcc g++; do
        cat >"$WIN/x86_64-w64-mingw32-$tool" <<EOF
#!/bin/sh
link=1; for a; do [ "\$a" = -c ] && link=0; done
[ \$link = 1 ] && exec "$MINGW/x86_64-w64-mingw32-$tool" -I"$MCF_DEV/include" "\$@" -L"$MCF/lib" -static
exec "$MINGW/x86_64-w64-mingw32-$tool" -I"$MCF_DEV/include" "\$@"
EOF
        chmod +x "$WIN/x86_64-w64-mingw32-$tool"
    done
    ln -sf "$MINGW/x86_64-w64-mingw32-ar" "$WIN/x86_64-w64-mingw32-gcc-ar"
    ln -sf "$MINGW/x86_64-w64-mingw32-ranlib" "$WIN/x86_64-w64-mingw32-ranlib"
    echo "== Building template_release for Windows"
    PATH="$WIN:$PATH" scons -j"$JOBS" platform=windows arch=x86_64 target=template_release use_mingw=yes lto=none \
        >"$SRC/build-windows.log" 2>&1 || { tail -30 "$SRC/build-windows.log"; exit 1; }
    [ -d "$ADDON/bin" ] || { echo "Build the Linux libraries first (scripts/build-terrain3d.sh)"; exit 1; }
    cp "$SRC/project/addons/terrain_3d/bin/libterrain.windows.release.x86_64.dll" "$ADDON/bin/"
    ls -l "$ADDON"/bin/libterrain.windows.release.x86_64.dll
    exit 0
fi
for target in template_debug template_release; do
    echo "== Building $target"
    PATH="$WRAP:$PATH" scons -j"$JOBS" platform=linux arch=x86_64 target=$target use_llvm=yes \
        >"$SRC/build-$target.log" 2>&1 || { tail -30 "$SRC/build-$target.log"; exit 1; }
done

# The whole addon as the release has it (its editor plugin, brushes, icons,
# shaders) with the libraries just built.
rm -rf "$ADDON"
mkdir -p "$(dirname "$ADDON")"
cp -r "$SRC/project/addons/terrain_3d" "$ADDON"
cp "$SRC/LICENSE.txt" "$ADDON/LICENSE.txt"
ls -l "$ADDON"/bin/libterrain.linux.*.x86_64.so
echo "== Done: $ADDON"
