#!/usr/bin/env bash
# Build the three tested variants in fresh, independent source trees.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out=${BUILD_DIR:-"$here/../build/wireless"}
mkdir -p "$out"
cd "$out"
out=$PWD
ndk=${ANDROID_NDK_HOME:-"$HOME/Android/Sdk/ndk/25.1.8937393"}
export PATH="$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin:$PATH"
test -x "$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/clang" || {
    echo 'Set ANDROID_NDK_HOME to the Linux x86_64 NDK directory.' >&2
    exit 1
}
src=wpa_supplicant-2.11
hash=912ea06f74e30a8e36fbb68064d6cdff218d8d591db0fc5d75dee6c81ac7fc0a
if [ ! -f "$src.tar.gz" ]; then
    curl -fLsS --retry 2 "https://w1.fi/releases/$src.tar.gz" -o "$src.tar.gz.part"
    mv "$src.tar.gz.part" "$src.tar.gz"
fi
printf '%s  %s\n' "$hash" "$src.tar.gz" | sha256sum -c -
sys=${ARM64_SYSROOT:-"$out/sysroot"}
test -f "$sys/usr/include/libnl3/netlink/netlink.h" || {
    echo 'Run wireless/sysroot.sh or set ARM64_SYSROOT first.' >&2
    exit 1
}
sys=$(cd "$sys" && pwd)
export CC="clang --target=aarch64-linux-gnu --sysroot=$sys --gcc-toolchain=$sys/usr -fuse-ld=lld -Wno-unused-command-line-argument"
export CFLAGS="-O2 -I$sys/usr/include/aarch64-linux-gnu"
export LDFLAGS="-static -L$sys/usr/lib/aarch64-linux-gnu -L$sys/usr/lib/gcc/aarch64-linux-gnu/13"
job=$(mktemp -d "$out/compile.XXXXXX")
mkdir -p "$job/bin"
for variant in supp-stock supp supp-he; do
    tree="$job/$variant"
    mkdir "$tree"
    tar -xzf "$src.tar.gz" -C "$tree" --strip-components=1
    if [ "$variant" != supp-stock ]; then
        patch --batch -d "$tree" -p1 < "$here/indoor.patch"
    fi
    w="$tree/wpa_supplicant"
    cp "$here/supplicant.config" "$w/.config"
    echo "LIBNL_INC=$sys/usr/include/libnl3" >> "$w/.config"
    if [ "$variant" = supp-he ]; then
        echo CONFIG_IEEE80211AX=y >> "$w/.config"
    fi
    make -C "$w" -j"${JOBS:-4}" wpa_supplicant wpa_cli
    llvm-strip -o "$job/bin/$variant" "$w/wpa_supplicant"
    if [ "$variant" = supp-stock ]; then
        llvm-strip -o "$job/bin/cli" "$w/wpa_cli"
    fi
done
mkdir -p "$out/bin"
for f in cli supp-stock supp supp-he; do
    file "$job/bin/$f" | grep 'ARM aarch64.*statically linked'
    install -m 755 "$job/bin/$f" "$out/bin/$f"
done
(cd "$out/bin" && sha256sum cli supp-stock supp supp-he)
