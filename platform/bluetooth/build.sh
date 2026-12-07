#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
ndk_root="${ANDROID_NDK_HOME:?Set ANDROID_NDK_HOME to the Android NDK directory}"
cc="$ndk_root/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android32-clang"
"$cc" -std=gnu11 -O2 -fPIC -fvisibility=hidden -fstack-protector-strong \
    -Wall -Wextra -Werror -shared vendor.c transport.c \
    -Wl,-soname,libbt-vendor.so,-z,relro,-z,now,-z,noexecstack,--no-undefined \
    -llog -o libbt-vendor.so
