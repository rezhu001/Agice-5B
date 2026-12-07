#!/bin/sh
set -eu
cd "$(dirname "$0")"
: "${ANDROID_HOME:?Set ANDROID_HOME to the Android SDK directory}"
: "${BUILD_TOOLS_VERSION:?Set BUILD_TOOLS_VERSION to an installed version}"
d8="$ANDROID_HOME/build-tools/$BUILD_TOOLS_VERSION/d8"
lib="$ANDROID_HOME/platforms/${ANDROID_PLATFORM:-android-31}/android.jar"
out=build
mkdir -p "$out"
javac --release 8 -encoding UTF-8 -d "$out" AgiceEthernet.java
"$d8" --min-api 31 --lib "$lib" --output "$out/agice-ethernet.jar" "$out/AgiceEthernet.class"
jar tf "$out/agice-ethernet.jar" | grep -x classes.dex
