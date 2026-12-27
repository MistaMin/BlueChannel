#!/bin/sh
# SPDX-License-Identifier: MIT
# Builds Blue Channel's Linux plug-ins (CLAP, LV2, VST3) with OpenPluginSDK's
# scripts/build_plugin_linux.sh. Nothing is installed. The macOS script is build.sh.
#
#   scripts/build_linux.sh [--hq] [--formats LIST] [--out DIR] [--work-dir DIR] [--jobs N]
#
# --hq builds HQ Mode's offline component solver in and puts the shared ngspice library that
# tools/build_hq_simulator_linux.sh makes, with its licence notices, beside every plug-in
# (docs/HQ_MODE.md). A CLAP is one file on Linux: its library is in the folder "Blue Channel HQ",
# which goes where the CLAP goes. A plug-in without its library exports HQ as Standard at 16x.
#
# Where things are found (set the variable, or keep the checkout in a Dependencies or SDKs folder
# beside or above this repository):
#   OPENPLUGIN_SDK   OpenPluginSDK checkout
#   VST3_SDK
#   BLUECHANNEL_NGSPICE_INCLUDE, BLUECHANNEL_NGSPICE_LIBRARY, BLUECHANNEL_HQ_NOTICES   for --hq;
#     default: ../build/deps/ngspice-linux-<machine>
set -eu

here="$(cd "$(dirname "$0")/.." && pwd)"
root="$(cd "$here/.." && pwd)"

find_dir() { # env value, then candidate names
  if [ -n "$1" ] && [ -d "$1" ]; then echo "$1"; return 0; fi
  shift
  for name in "$@"; do
    for base in "$root/.." "$root/../.." "$root/../Dependencies" "$root/../../Dependencies" "$root/../SDKs" "$root/../../SDKs" "$HOME/Dependencies" "$HOME/SDKs"; do
      [ -d "$base/$name" ] && { (cd "$base/$name" && pwd); return 0; }
    done
  done
  return 1
}

hq=0
formats=clap,lv2,vst3
out="$here/dist"
work="$here/target/bundles"
jobs="$(nproc)"
while [ $# -gt 0 ]; do
  case "$1" in
    --hq) hq=1; shift ;;
    --formats) formats="$2"; shift 2 ;;
    --out) out="$2"; shift 2 ;;
    --work-dir) work="$2"; shift 2 ;;
    --jobs) jobs="$2"; shift 2 ;;
    -h|--help) sed -n 3,19p "$0"; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done

SDK="$(find_dir "${OPENPLUGIN_SDK:-}" OpenPluginSDK)" || { echo "OpenPluginSDK not found; set OPENPLUGIN_SDK" >&2; exit 1; }
VST3="$(find_dir "${VST3_SDK:-}" vst3sdk)" || { echo "VST3 SDK not found; set VST3_SDK" >&2; exit 1; }

# Cargo takes the SDK's crates from Git at the revision in Cargo.toml; the VST3 shell is built
# from this checkout. The two must be the same revision.
rev="$(sed -n 's/^openplugin = .*rev = "\([0-9a-f]*\)".*/\1/p' "$here/Cargo.toml" | head -n 1)"
[ -n "$rev" ] || { echo "no OpenPluginSDK revision in $here/Cargo.toml" >&2; exit 1; }
have="$(git -C "$SDK" rev-parse HEAD)"
[ "$have" = "$rev" ] || { echo "$SDK is at $have, but Cargo.toml pins $rev; check out that revision" >&2; exit 1; }

if [ "$hq" = 1 ]; then
  deps="$root/build/deps/ngspice-linux-$(uname -m)"
  BLUECHANNEL_NGSPICE_INCLUDE="${BLUECHANNEL_NGSPICE_INCLUDE:-$deps/include}"
  BLUECHANNEL_NGSPICE_LIBRARY="${BLUECHANNEL_NGSPICE_LIBRARY:-$deps/lib/libngspice.so}"
  BLUECHANNEL_HQ_NOTICES="${BLUECHANNEL_HQ_NOTICES:-$deps/COPYING}"
  BLUECHANNEL_HQ_PACKAGED=1
  export BLUECHANNEL_NGSPICE_INCLUDE BLUECHANNEL_NGSPICE_LIBRARY BLUECHANNEL_HQ_PACKAGED
  for f in "$BLUECHANNEL_NGSPICE_INCLUDE/ngspice/sharedspice.h" "$BLUECHANNEL_NGSPICE_LIBRARY" "$BLUECHANNEL_HQ_NOTICES"; do
    [ -f "$f" ] || { echo "--hq: $f is missing (run tools/build_hq_simulator_linux.sh)" >&2; exit 1; }
  done
  set -- --features hq
else
  set --
fi

# The script checks its own output: exported entry points, linked libraries, no build path.
# The model is C++, so the C++ runtime is a library the plug-ins may need.
cd "$here"
"$SDK/scripts/build_plugin_linux.sh" --manifest-path "$here/Cargo.toml" --name "Blue Channel" \
  --manufacturer OpenGrid --version "$(cat "$root/VERSION")" --ttl-bin lv2_ttl --formats "$formats" \
  --editor --tail --strip --allow-lib libstdc++.so.6 --vst3-sdk "$VST3" --jobs "$jobs" \
  --out "$out" --work-dir "$work" "$@"

# The solver's folder beside the CLAP is this script's, not the SDK's: none is left from a build before.
rm -rf "$out/Blue Channel HQ"
if [ "$hq" = 1 ]; then
  add_solver() { # folder of the library, folder of the notices
    mkdir -p "$1" "$2"
    cp -L "$BLUECHANNEL_NGSPICE_LIBRARY" "$1/$(basename "$BLUECHANNEL_NGSPICE_LIBRARY")"
    cp "$BLUECHANNEL_HQ_NOTICES" "$2/ngspice-COPYING.txt"
    cp "$root/NGSPICE_SOURCE_NOTICE.txt" "$2/"
    echo "HQ solver added: $1"
  }
  [ ! -f "$out/Blue Channel.clap" ] || add_solver "$out/Blue Channel HQ" "$out/Blue Channel HQ"
  [ ! -d "$out/BlueChannel.lv2" ] || add_solver "$out/BlueChannel.lv2" "$out/BlueChannel.lv2/ThirdParty"
  for binaries in "$out/Blue Channel.vst3/Contents"/*-linux; do
    [ ! -d "$binaries" ] || add_solver "$binaries" "$out/Blue Channel.vst3/Contents/Resources/ThirdParty"
  done
fi
echo "plug-ins: $out"
