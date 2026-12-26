#!/usr/bin/env bash
# Fetch the Android Common Kernel and toolchains, apply local patches, and build.
set -euo pipefail

PROJECT_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
COMMON="$PROJECT_ROOT/common"
PREBUILTS="$PROJECT_ROOT/prebuilts"

VARIANT="${VARIANT:-bakasu}"
STAGE="${STAGE:-all}"
LTO_MODE="${LTO_MODE:-full}"
LOCALVERSION="${LOCALVERSION:--Zepharo-X1}"
JOBS="${JOBS:-$(nproc)}"
BUILD_JOBS="${BUILD_JOBS:-$(( JOBS > 2 ? JOBS - 1 : JOBS ))}"

for command in git curl tar make; do
  command -v "$command" >/dev/null 2>&1 || {
    echo "ERROR: Required command not found: $command" >&2
    exit 1
  }
done

rm -rf "$COMMON"
git clone --depth=1 --branch android17-6.18-lts --filter=blob:none --no-tags \
  https://android.googlesource.com/kernel/common "$COMMON"

patch_source="$PROJECT_ROOT/common-patches/qcom,bengal.h"
patch_target="$COMMON/include/dt-bindings/interconnect/qcom,bengal.h"
test -f "$patch_source" || {
  echo "ERROR: Missing common patch: $patch_source" >&2
  exit 1
}
mkdir -p "$(dirname "$patch_target")"
cp -f "$patch_source" "$patch_target"

mkdir -p "$PREBUILTS"

clang_dir="$PREBUILTS/clang-repo"
if [ ! -x "$clang_dir/clang-r584948c/bin/clang" ] ||
   [ ! -x "$clang_dir/clang-r584948c/bin/ld.lld" ]; then
  rm -rf "$clang_dir"
  git clone --depth=1 --branch main-kernel-2026 --filter=blob:none --sparse --no-tags \
    https://android.googlesource.com/platform/prebuilts/clang/host/linux-x86 \
    "$clang_dir"
  git -C "$clang_dir" sparse-checkout set --cone clang-r584948c
fi

kbt_dir="$PREBUILTS/kbt"
if [ ! -x "$kbt_dir/linux_musl-x86/bin/pahole" ] ||
   [ ! -x "$kbt_dir/linux_musl-x86/bin/mkfs.erofs" ]; then
  rm -rf "$kbt_dir"
  git clone --depth=1 --branch main-kernel-2026 --filter=blob:none --sparse --no-tags \
    https://android.googlesource.com/kernel/prebuilts/build-tools \
    "$kbt_dir"
  git -C "$kbt_dir" sparse-checkout set --cone linux_musl-x86
fi

make43_bin="$PREBUILTS/make43/bin"
mkdir -p "$make43_bin"
if [ ! -x "$make43_bin/make" ]; then
  if make --version | head -n1 | grep -q "GNU Make 4.3"; then
    ln -s "$(command -v make)" "$make43_bin/make"
  else
    rm -rf "$PREBUILTS/make-4.3"
    curl -sSL https://ftp.gnu.org/gnu/make/make-4.3.tar.gz |
      tar -xz -C "$PREBUILTS"
    (
      cd "$PREBUILTS/make-4.3"
      ./configure --prefix="$PREBUILTS/make43"
      make -j"$JOBS"
      make install
    )
    rm -rf "$PREBUILTS/make-4.3"
  fi
fi

WS_ROOT="$PROJECT_ROOT" \
CI_ROOT="$PROJECT_ROOT/ci" \
CLANG_BIN="$clang_dir/clang-r584948c/bin" \
KBUILD_TOOLS_BIN="$kbt_dir/linux_musl-x86/bin" \
MAKE43_BIN="$make43_bin" \
VARIANT="$VARIANT" \
STAGE="$STAGE" \
LTO_MODE="$LTO_MODE" \
LOCALVERSION="$LOCALVERSION" \
JOBS="$JOBS" \
BUILD_JOBS="$BUILD_JOBS" \
  bash "$PROJECT_ROOT/ci/scripts/build_all_ci.sh"
