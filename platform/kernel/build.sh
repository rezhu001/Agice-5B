#!/usr/bin/env bash
# Out-of-tree builds. Never flashes a device. Use a fresh WORK for each variant.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
: "${KERNEL_SRC:?Set KERNEL_SRC to the extracted Radxa 5.10.66 kernel tree}"
: "${CLANG_DIR:?Set CLANG_DIR to the unpacked Android clang-r416183b directory}"
: "${STOCK_CONFIG:?Set STOCK_CONFIG to the plain-text config from your board}"
export PATH="$CLANG_DIR/bin:$PATH"
export KCONFIG_NOTIMESTAMP=1
export KBUILD_BUILD_USER=rock5b-go-test KBUILD_BUILD_HOST=radxa-lab
# Keep the kernel release consistent when building from a clean source archive.
export LOCALVERSION=
src=$(realpath "$KERNEL_SRC")
config=$(realpath "$STOCK_CONFIG")
work=$(realpath -m "${WORK:-$here/work}")
jobs=${JOBS:-$(nproc)}
kmake() {
  make -C "$src" O="$work/build" ARCH=arm64 LLVM=1 LLVM_IAS=1 \
    CROSS_COMPILE=aarch64-linux-gnu- "$@"
}
case "${1:-}" in
  kernel)
    mkdir -p "$work"
    mkdir "$work/build"
    cp "$config" "$work/build/.config"
    "$src/scripts/config" --file "$work/build/.config" \
      -e CFG80211_CERTIFICATION_ONUS -e CFG80211_REG_RELAX_NO_IR
    kmake olddefconfig
    for k in CFG80211_CERTIFICATION_ONUS CFG80211_REG_RELAX_NO_IR; do
      grep -qx "CONFIG_$k=y" "$work/build/.config"
    done
    kmake -j"$jobs" Image modules
    test -s "$work/build/Module.symvers"
    cat "$work/build/include/config/kernel.release"
    ;;
  wifi66|wifi59)
    test -s "$work/build/Module.symvers"
    dst="$work/$1"
    mkdir "$dst"
    if [ "$1" = wifi66 ]; then
      : "${LINUX_TAR:?Set LINUX_TAR to linux-5.15.180.tar.xz}"
      echo "f51f68b8bbe60aca5e1ff3781f7e5d2ca6a31dd299c8446c39bf880bfff1cd39  $LINUX_TAR" | sha256sum -c -
      tar -xf "$LINUX_TAR" -C "$dst" --strip-components=6 \
        linux-5.15.180/drivers/net/wireless/intel/iwlwifi
      patch --batch --fuzz=0 -p1 -d "$dst" < "$here/api66-port.patch"
    else
      cp -a "$src/drivers/net/wireless/intel/iwlwifi/." "$dst/"
    fi
    kmake -j"$jobs" M="$dst" CONFIG_IWLWIFI=m CONFIG_IWLMVM=m \
      CONFIG_IWLWIFI_OPMODE_MODULAR=y \
      KCFLAGS="-I$dst -DCONFIG_IWLWIFI_MODULE=1 -DCONFIG_IWLMVM_MODULE=1 -DCONFIG_IWLWIFI_OPMODE_MODULAR=1" modules
    ;;
  bluetooth)
    test -s "$work/build/Module.symvers"
    : "${LINUX_511:?Set LINUX_511 to an extracted Linux v5.11 tree}"
    dst="$work/bluetooth"
    mkdir "$dst"
    cp "$LINUX_511/drivers/bluetooth/"{btusb.c,btintel.c,btintel.h} "$dst/"
    cp "$src/drivers/bluetooth/"{btrtl.h,btbcm.h} "$dst/"
    (cd "$dst" && sha256sum -c "$here/bluetooth.sha256")
    printf '%s\n' 'obj-m += btintel.o' 'obj-m += btusb.o' >"$dst/Makefile"
    kmake -j"$jobs" M="$dst" CONFIG_BT_INTEL=m CONFIG_BT_HCIBTUSB=m \
      KCFLAGS="-DCONFIG_BT_INTEL_MODULE=1 -DCONFIG_BT_HCIBTUSB_MODULE=1" modules
    ;;
  *) echo 'Usage: bash build.sh kernel|wifi59|wifi66|bluetooth' >&2; exit 2 ;;
esac
