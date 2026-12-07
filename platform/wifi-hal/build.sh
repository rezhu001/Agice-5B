#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")"
ndk=${ANDROID_NDK_HOME:-$HOME/Android/Sdk/ndk/25.1.8937393}
legacy=${WIFI_LEGACY_INCLUDE:?Point WIFI_LEGACY_INCLUDE at the Android include directory containing hardware_legacy/wifi_hal.h}
test -r "$legacy/hardware_legacy/wifi_hal.h"
tools="$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin"
extra=()
if [[ ${COUNTRY_CALLBACK:-0} == 1 ]]; then
  extra=(-DAGICE_COUNTRY_CALLBACK country.cpp)
fi
"$tools/aarch64-linux-android32-clang++" -Wall -Wextra -O2 -fPIC -shared -fno-rtti -fno-exceptions -nostdlib++ -include stddef.h -Iinclude -I"$legacy" -Wl,-z,relro,-z,now,-z,noexecstack,--no-undefined,-soname,librkwifi-ctrl.so rk_wifi_ctrl.cpp ax210_legacy_hal.cpp "${extra[@]}" -llog -o librkwifi-ctrl.so
"$tools/llvm-strip" --strip-unneeded librkwifi-ctrl.so
"$tools/aarch64-linux-android32-clang++" -Wall -Wextra -O2 -fno-rtti -fno-exceptions -nostdlib++ -include stddef.h -Iinclude -I"$legacy" country_check.cpp -ldl -o country-check
