#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Marcos Quirino Deida
# Reproducible shared simulator for Linux: the source, version and options of
# tools/build_hq_simulator_macos.sh. No project research inputs are used, and nothing is taken from
# an installed ngspice. Needs a C and C++ compiler, make, bison, flex, curl and binutils.
#
# macOS keeps the symbols of two libraries apart by itself. ELF does not, so here the library
#  - exports the ngSpice_* calls and nothing else, and binds its own symbols inside itself,
#  - has an soname of its own, so that no program asking for libngspice.so.0 is given this one,
#  - keeps no symbol unique in the process, so that every private copy has data of its own.
set -euo pipefail
cd "$(dirname "$0")/.."
version=47
sha=894e649651f1838a14095e5a5439e7d3aa63e87ede14d283173fda4fcdef675f
root="$PWD/build/deps"
prefix="$root/ngspice-linux-$(uname -m)"
mkdir -p "$root"
archive="$root/ngspice-$version.tar.gz"
if [ ! -f "$archive" ]; then
  curl -fL --retry 2 "https://downloads.sourceforge.net/project/ngspice/ng-spice-rework/$version/ngspice-$version.tar.gz" -o "$archive"
fi
actual=$(sha256sum "$archive" | cut -d ' ' -f 1)
[ "$actual" = "$sha" ] || { echo "Simulator source checksum mismatch" >&2; exit 1; }
# Autotools rejects source directories containing spaces; use a private temporary build directory.
sim_work=$(mktemp -d "${TMPDIR:-/tmp}/bluechannel-ngspice.XXXXXX")
trap 'rm -rf "$sim_work"' EXIT
tar -xzf "$archive" -C "$sim_work"
mkdir "$sim_work/compile"
cd "$sim_work/compile"
# One build is like another: no build path and no build time in the library.
export SOURCE_DATE_EPOCH=0
export CFLAGS="-O2 -ffile-prefix-map=$sim_work=ngspice"
export CXXFLAGS="$CFLAGS -fno-gnu-unique"
unset CPPFLAGS LDFLAGS
# The prefix only names where ngspice would look for its start-up scripts; there are none.
# FFTW, sndfile and samplerate would be used if this machine had them; a user's need not.
"$sim_work/ngspice-$version/configure" --prefix=/nonexistent/bluechannel --with-ngshared --disable-static \
  --enable-cider --disable-openmp --disable-klu --disable-osdi --with-readline=no --without-x --with-fftw3=no \
  ac_cv_lib_sndfile_sf_command=no ac_cv_lib_samplerate_src_process=no
sed -i 's/^soname_spec=.*/soname_spec=libngspice-bluechannel.so/' libtool
# Build only library prerequisites. Optional external code-model modules are neither built nor installed.
for part in include/ngspice include/cppduals/duals misc maths frontend spicelib ciderlib \
            xspice/mif xspice/cm xspice/enh xspice/evt xspice/idn; do
  make -C "src/$part" -j"${JOBS:-8}"
done
# The library's interface (sharedspice.c, compiled below) finds no start-up script, so a solve does not depend
# on the ~/.spiceinit of a user who has ngspice. (Its own call for this, ngSpice_nospiceinit, crashes in 47.)
printf '#include <unistd.h>\n#define access(path, mode) (-1)\n' >> src/include/ngspice/config.h
echo '{ global: ngSpice_*; local: *; };' > "$sim_work/exports.map"
make -C src -j"${JOBS:-8}" libngspice.la \
  libngspice_la_LDFLAGS="-shared -lstdc++ -avoid-version -Wl,--version-script=$sim_work/exports.map"
mkdir -p "$prefix/lib" "$prefix/include/ngspice"
strip --strip-unneeded -o "$prefix/lib/libngspice.so" src/.libs/libngspice.so
cp "$sim_work/ngspice-$version/src/include/ngspice/sharedspice.h" "$prefix/include/ngspice/sharedspice.h"
cp "$sim_work/ngspice-$version/COPYING" "$prefix/COPYING"

# What the notes above promise, and that the library needs nothing but the C and C++ run time.
cd "$prefix/lib"
readelf -d libngspice.so | grep -E 'NEEDED|SONAME|RPATH|RUNPATH'
readelf -d libngspice.so | grep -q 'soname: \[libngspice-bluechannel.so\]' || { echo "Unexpected soname" >&2; exit 1; }
needed=$(readelf -d libngspice.so | sed -n 's/.*(NEEDED).*\[\(.*\)\].*/\1/p' |
  grep -vxE 'libc\.so\.6|libm\.so\.6|libstdc\+\+\.so\.6|libgcc_s\.so\.1|ld-linux.*' || true)
[ -z "$needed" ] || { echo "Unexpected library: $needed" >&2; exit 1; }
extra=$(nm -D --defined-only libngspice.so | awk '{print $NF}' | grep -v '^ngSpice_' || true)
[ -z "$extra" ] || { echo "Unexpected exports: $extra" >&2; exit 1; }
if readelf -sW libngspice.so | grep -q ' UNIQUE '; then echo "The library has process-wide symbols" >&2; exit 1; fi
if strings -a libngspice.so | grep -F "$sim_work"; then echo "The library names its build directory" >&2; exit 1; fi
ls -l libngspice.so
echo "Linux simulator installed in $prefix"
