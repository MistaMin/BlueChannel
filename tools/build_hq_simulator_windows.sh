#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Marcos Quirino Deida
# Reproducible shared simulator for Windows x64: the source, version and options of
# tools/build_hq_simulator_macos.sh. No project research inputs are used. Runs in an MSYS2 MINGW64
# shell with gcc, make, bison and flex, or on Linux with the mingw-w64 cross compiler (posix
# threads). Windows keeps the symbols of two DLLs apart by itself; here the DLL exports
# its interface (ngSpice_*, ngGet_*, ngCM_*) and nothing else, and brings its compiler run time along.
set -euo pipefail
cd "$(dirname "$0")/.."
version=47
sha=894e649651f1838a14095e5a5439e7d3aa63e87ede14d283173fda4fcdef675f
root="$PWD/build/deps"
prefix="$root/ngspice-windows-x86_64"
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
export SOURCE_DATE_EPOCH=0
export CFLAGS="-O2 -ffile-prefix-map=$sim_work=ngspice"
export CXXFLAGS="$CFLAGS"
unset CPPFLAGS LDFLAGS
host=()
tool=
if [ "$(uname -s)" = Linux ]; then
  tool=x86_64-w64-mingw32-
  host=(--host=x86_64-w64-mingw32 CC="${tool}gcc-posix" CXX="${tool}g++-posix")
fi
# The prefix only names where ngspice would look for its start-up scripts; there are none.
# FFTW, sndfile and samplerate would be used if this machine had them; a user's need not.
# The last two lines have answers that configure cannot find by itself, or takes from the build machine.
"$sim_work/ngspice-$version/configure" "${host[@]}" --prefix=/nonexistent/bluechannel --with-ngshared --disable-static \
  --enable-cider --disable-openmp --disable-klu --disable-osdi --with-readline=no --without-x --with-fftw3=no \
  ac_cv_lib_sndfile_sf_command=no ac_cv_lib_samplerate_src_process=no \
  ac_cv_header__proc_meminfo=no ac_cv_func_malloc_0_nonnull=yes ac_cv_func_realloc_0_nonnull=yes \
  lt_cv_deplibs_check_method=pass_all
# Build only library prerequisites. Optional external code-model modules are neither built nor installed.
for part in include/ngspice include/cppduals/duals misc maths frontend spicelib ciderlib \
            xspice/mif xspice/cm xspice/enh xspice/evt xspice/idn; do
  make -C "src/$part" -j"${JOBS:-8}"
done
# As on Linux: a solve does not depend on the start-up scripts of a user who has ngspice.
printf '#include <unistd.h>\n#define access(path, mode) (-1)\n' >> src/include/ngspice/config.h
{
  echo EXPORTS
  sed -n 's/^.*[* ]\(ngSpice_[A-Za-z_]*\) *(.*$/  \1/p' "$sim_work/ngspice-$version/src/include/ngspice/sharedspice.h" | sort -u
} > "$sim_work/exports.def"
# ngspice reads "10" as digits times pow(10, -n). MinGW's pow is a few units off in the last place there, so
# v(x) == 10 is false, and every switch contact of a circuit written like that stays open. Whole powers of ten
# come from the compiler's own constants instead; all other calls go on to MinGW's pow.
{
  echo 'double __real_pow(double, double);'
  echo 'static const double tens[] = {'
  for n in $(seq -60 60); do echo "1e$n,"; done
  echo '};'
  echo 'double __wrap_pow(double x, double y) {'
  echo '  if (x == 10.0 && y >= -60.0 && y <= 60.0 && y == (int) y) return tens[(int) y + 60];'
  echo '  return __real_pow(x, y);'
  echo '}'
} > "$sim_work/pow.c"
"${tool}gcc${tool:+-posix}" $CFLAGS -c -o "$sim_work/pow.o" "$sim_work/pow.c"
make -C src -j"${JOBS:-8}" libngspice.la \
  libngspice_la_LDFLAGS="-shared -avoid-version -no-undefined -Wc,-static -Wc,$sim_work/exports.def -Wl,--no-insert-timestamp -Wl,--wrap=pow -Wc,$sim_work/pow.o -Wl,-lpsapi,-lshlwapi"
mkdir -p "$prefix/lib" "$prefix/include/ngspice"
"${tool}strip" --strip-unneeded -o "$prefix/lib/ngspice.dll" src/.libs/libngspice.dll
cp "$sim_work/ngspice-$version/src/include/ngspice/sharedspice.h" "$prefix/include/ngspice/sharedspice.h"
cp "$sim_work/ngspice-$version/COPYING" "$prefix/COPYING"

# The DLL needs nothing but what Windows has, and exports nothing but its interface.
cd "$prefix/lib"
"${tool}objdump" -p ngspice.dll > "$sim_work/pe.txt"
grep 'DLL Name' "$sim_work/pe.txt"
if grep 'DLL Name' "$sim_work/pe.txt" | grep -viE 'kernel32|msvcrt|api-ms-win-crt|user32|shell32|advapi32|psapi|shlwapi|ws2_32'; then
  echo "Unexpected library" >&2; exit 1
fi
exports=$(sed -n '/^\[Ordinal.Name Pointer\] Table/,/^$/p' "$sim_work/pe.txt" | awk '/^\t\[/ { print $NF }')
grep -qx ngSpice_Init <<< "$exports" || { echo "The library does not export its interface" >&2; exit 1; }
if grep -vE '^ng(Spice|Get|CM)_' <<< "$exports"; then echo "Unexpected exports" >&2; exit 1; fi
ls -l ngspice.dll
echo "Windows simulator installed in $prefix"
