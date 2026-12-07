#!/system/bin/sh
# Boot-local replacement of Intel modules. No writes to partitions.
set -eu
umask 077
cd /data/local/rock5b-direct/go-lab
[ "$(id -u)" = 0 ]
[ "$(getprop ro.build.version.release)" = 12 ]
[ "$(uname -r)" = 5.10.66 ]
tr '\000' '\n' </proc/device-tree/compatible | grep -qx 'radxa,rock-5b'
[ "$(cat /sys/class/net/wlan0/device/vendor)" = 0x8086 ]
[ "$(cat /sys/class/net/wlan0/device/device)" = 0x2725 ]
for option in CFG80211_CERTIFICATION_ONUS CFG80211_REG_RELAX_NO_IR; do
    zcat /proc/config.gz | grep -qx "CONFIG_$option=y"
done

manifest() {
    sha256sum /proc/version api66/iwlwifi.ko api66/iwlmvm.ko \
        api66/iwlwifi-ty-a0-gf-a0-66.ucode api66/iwlwifi-ty-a0-gf-a0.pnvm
}
case "${1:-}" in
    approve-local-build)
        [ ! -e api66.sha256 ] || { echo 'Existing manifest found. Back it up and move it aside first.' >&2; exit 1; }
        manifest >api66.sha256.tmp
        mv api66.sha256.tmp api66.sha256
        echo 'Pinned this running kernel and local API 66 files. No modules changed.'
        exit ;;
    load) ;;
    *) echo 'Use configure.sh approve-api66 after verifying the build.' >&2; exit 2 ;;
esac
[ -f indoor-cn ]
[ "$(manifest)" = "$(cat api66.sha256)" ]
[ "$(settings get global wifi_on)" = 0 ]
[ ! -S ctrl/wlan0 ]
[ "$(iw dev | grep -c 'Interface ')" = 1 ]
iw dev wlan0 info | grep -q 'type managed'
iw dev wlan0 link | grep -q 'Not connected'
[ -d api66/intel ] || { echo 'Missing Intel Bluetooth firmware directory.' >&2; exit 1; }
path=/sys/module/firmware_class/parameters/path
[ "$(cat "$path")" = /vendor/etc/firmware ] || {
    echo 'Unexpected global firmware path. Leave it unchanged.' >&2
    exit 1
}
ip link set wlan0 down
rmmod iwlmvm
rmmod iwlwifi
trap 'printf %s /vendor/etc/firmware >"$path"' EXIT
printf %s "$PWD/api66" >"$path"
insmod api66/iwlwifi.ko
insmod api66/iwlmvm.ko
sleep 2
ip link set wlan0 up
# Keep API 66 discoverable for firmware restarts during this boot.
trap - EXIT
