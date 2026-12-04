#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
#
# build-pc98.sh -- build this fork (qemu-system-i386, PC-98) standalone.
#
# Historically the fork was only ever built on one machine, with a pile of
# hand-arranged state outside the repository: a dpkg-extracted dependency
# prefix (~/qemu-deps) whose .pc files still said "prefix=/usr", plus a
# directory of hand-corrected .pc files (~/sasi-work/256c/pcfixed) that
# existed only to repair that prefix.  A fresh clone could not be built.
#
# This script removes that hidden state.  Given a fresh clone it:
#
#   1. Probes the dependencies with pkg-config (glib, gmodule, gio,
#      pixman, zlib, SDL2, slirp).  If the system already provides them,
#      it uses them and does nothing else.
#   2. Otherwise -- e.g. a machine without sudo, where the -dev packages
#      cannot be installed -- it bootstraps the same distribution
#      packages into <build>/deps using "apt-get download" and
#      "dpkg-deb -x" (no root required), repairs the two things the
#      hand-made prefix also needed (the static SDL2 archive is moved
#      aside so meson links SDL2 shared, and .so symlinks whose targets
#      are already installed system-wide are repointed at them), and
#      generates prefix-corrected .pc files under <build>/pcfixed from
#      the extracted ones.  It also
#      adds the extracted multiarch include directory to the compile
#      flags: Debian's SDL_config.h includes <SDL2/_real_SDL_config.h>
#      from there, which an installed system finds via the compiler's
#      default search path but an extracted prefix does not.  (The old
#      prefix papered over this with a hand-copied header; the flags
#      make that copy unnecessary.)
#   3. Finds a Python that can create a venv.  QEMU's configure needs
#      ensurepip; Debian/Ubuntu split it into python3-venv, so if the
#      system python3 cannot create a venv the script provisions
#      CPython 3.12 with uv into <build>/tool-python instead.
#   4. Runs configure with the fork's established flag set and builds
#      qemu-system-i386 with ninja (system ninja, or the bootstrapped
#      one from step 2).
#
# Prerequisites: a C compiler, python3, and -- only when the system lacks
# the packages above -- network access to the distribution archive and
# PyPI for the bootstrap downloads.  On a machine with sudo, installing
#   pkg-config ninja-build libglib2.0-dev libpixman-1-dev zlib1g-dev
#   libsdl2-dev libslirp-dev python3-venv
# system-wide makes the script take the fast path in step 1 instead.
#
# Usage: scripts/build-pc98.sh [build-dir]     (default: ./build)

set -eu

SRC=$(cd "$(dirname "$0")/.." && pwd)
BUILD=${1:-"$SRC/build"}
DEPS="$BUILD/deps"
PCFIXED="$BUILD/pcfixed"
MULTIARCH=$(gcc -print-multiarch 2>/dev/null || echo x86_64-linux-gnu)
mkdir -p "$BUILD/tmp"
export TMPDIR="$BUILD/tmp"

log() { printf '%s\n' "build-pc98: $*"; }
die() { printf '%s\n' "build-pc98: ERROR: $*" >&2; exit 1; }

command -v gcc >/dev/null 2>&1 || command -v cc >/dev/null 2>&1 || \
    die "no C compiler (gcc/cc) found"
command -v python3 >/dev/null 2>&1 || die "python3 not found"

REQUIRED_MODULES="glib-2.0 gmodule-2.0 gio-2.0 pixman-1 zlib sdl2 slirp"

pkg_config_ok() {
    for m in $REQUIRED_MODULES; do
        "$1" --exists "$m" 2>/dev/null || return 1
    done
    return 0
}

# Seed packages for the no-sudo bootstrap.  This mirrors the closure the
# old hand-made prefix provided (glib + its private pkg-config closure,
# pixman, zlib, SDL2, slirp, X11/xcb .pc files), plus the pkg-config and
# ninja binaries themselves.
SEED_PACKAGES="pkgconf pkg-config ninja-build libglib2.0-dev libpcre2-dev libsysprof-capture-4-dev libpixman-1-dev zlib1g-dev libsdl2-dev libslirp-dev libx11-dev libxext-dev libxcb1-dev"

bootstrap_deps() {
    command -v apt-get >/dev/null 2>&1 || \
        die "system lacks the build dependencies and apt-get is unavailable; please install: $SEED_PACKAGES"
    command -v dpkg-deb >/dev/null 2>&1 || die "dpkg-deb not available"
    log "system pkg-config cannot resolve all of: $REQUIRED_MODULES"
    log "bootstrapping distribution packages into $DEPS (no root needed)"
    mkdir -p "$BUILD/debs" "$DEPS"
    # Resolve the not-yet-installed dependency closure with apt itself:
    # a simulated install honours the live dpkg status, so only missing
    # packages are listed and alternatives are already resolved.  (The
    # closure must be status-based: resolving as if nothing were
    # installed would also extract the C library's own -dev package,
    # whose headers then shadow the system's and break the build.)
    pkgs=$(LC_ALL=C apt-get -s --no-install-recommends install $SEED_PACKAGES 2>/dev/null \
           | sed -n 's/^Inst \([^ ]*\).*/\1/p' | sort -u)
    [ -n "$pkgs" ] || die "apt simulation produced no package list"
    # Intentional word splitting: $pkgs is a package list.
    # shellcheck disable=SC2086
    (cd "$BUILD/debs" && apt-get download $pkgs)
    for d in "$BUILD"/debs/*.deb; do
        dpkg-deb -x "$d" "$DEPS"
    done
    # Two repairs the hand-made prefix also carried:
    # - Move the static SDL2 archive aside.  With it present, meson
    #   links SDL2 statically and demands its whole private closure
    #   (-ludev, -lasound, -lpulse, ...); the shared library is wanted.
    if [ -f "$DEPS/usr/lib/$MULTIARCH/libSDL2.a" ]; then
        mkdir -p "$DEPS/disabled"
        mv "$DEPS/usr/lib/$MULTIARCH/libSDL2.a" "$DEPS/disabled/"
        log "moved static libSDL2.a aside (shared SDL2 is used instead)"
    fi
    # - Repair dangling .so symlinks.  A -dev package's symlink may
    #   point at a runtime file that is already installed system-wide
    #   and was therefore not extracted; repoint such symlinks at the
    #   system copy so the linker can follow them.
    find "$DEPS/usr/lib" -type l | while read -r l; do
        [ -e "$l" ] && continue
        base=$(basename "$(readlink "$l")")
        for sysdir in "/usr/lib/$MULTIARCH" "/lib/$MULTIARCH" /usr/lib /lib; do
            if [ -e "$sysdir/$base" ]; then
                ln -sfn "$sysdir/$base" "$l"
                log "repointed dangling symlink ${l#$DEPS/} -> $sysdir/$base"
                break
            fi
        done
    done
    # Generate prefix-corrected .pc files.  The extracted packages still
    # carry prefix=/usr (and a few other absolute /usr paths), which is
    # exactly the mismatch the old hand-fixed pcfixed directory repaired.
    mkdir -p "$PCFIXED"
    find "$DEPS/usr" -name '*.pc' | while read -r pc; do
        sed -e "s|^prefix=/usr\$|prefix=$DEPS/usr|" \
            -e "s|=/usr/|=$DEPS/usr/|g" \
            "$pc" > "$PCFIXED/$(basename "$pc")"
    done
    log "bootstrapped $(ls "$BUILD"/debs/*.deb | wc -l) packages, generated $(ls "$PCFIXED" | wc -l) .pc files in $PCFIXED"
}

# --- pkg-config / libraries -------------------------------------------------
EXTRA_CFLAGS=""
if command -v pkg-config >/dev/null 2>&1 && pkg_config_ok pkg-config; then
    log "using system pkg-config and system libraries"
else
    bootstrap_deps
    export PKG_CONFIG="$DEPS/usr/bin/pkg-config"
    export PKG_CONFIG_PATH="$PCFIXED"
    export LD_LIBRARY_PATH="$DEPS/usr/lib/$MULTIARCH${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
    export PATH="$DEPS/usr/bin:$PATH"
    pkg_config_ok "$PKG_CONFIG" || \
        die "bootstrapped pkg-config still cannot resolve: $REQUIRED_MODULES"
    # Debian/Ubuntu keep some headers (e.g. SDL2/_real_SDL_config.h) in
    # the multiarch include directory, which the compiler searches by
    # default only for the real /usr.  Point it at the extracted copy.
    EXTRA_CFLAGS="--extra-cflags=-I$DEPS/usr/include/$MULTIARCH"
    log "using bootstrapped dependencies in $DEPS"
fi

command -v ninja >/dev/null 2>&1 || \
    die "ninja not found (install ninja-build, or let the bootstrap fetch it)"

# --- python -----------------------------------------------------------------
PYTHON=""
if python3 -m venv "$BUILD/.venv-probe" >/dev/null 2>&1; then
    rm -rf "$BUILD/.venv-probe"
    PYTHON=$(command -v python3)
    log "using system python3 ($($PYTHON --version 2>&1))"
elif command -v uv >/dev/null 2>&1; then
    export UV_PYTHON_INSTALL_DIR="$BUILD/tool-python"
    uv python install 3.12
    PYTHON=$(find "$UV_PYTHON_INSTALL_DIR" -maxdepth 4 -path '*/bin/python3.12' | head -1)
    [ -n "$PYTHON" ] || die "uv did not provision CPython 3.12"
    log "system python3 cannot create a venv (ensurepip missing); using $PYTHON"
else
    die "python3 cannot create a venv (ensurepip missing) and uv is not available; install python3-venv or uv"
fi

# --- configure + build --------------------------------------------------------
cd "$BUILD"
if [ ! -f build.ninja ]; then
    # Intentional word splitting: $EXTRA_CFLAGS is either empty or one
    # --extra-cflags=... flag.
    # shellcheck disable=SC2086
    "$SRC/configure" \
        --python="$PYTHON" \
        --target-list=i386-softmmu \
        --disable-docs --disable-gtk --disable-vnc --disable-curses \
        --disable-guest-agent --disable-tools --enable-sdl \
        $EXTRA_CFLAGS
fi
ninja qemu-system-i386
log "built $BUILD/qemu-system-i386"
"$BUILD/qemu-system-i386" --version | head -1
