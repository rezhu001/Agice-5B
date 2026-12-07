#!/system/bin/sh
set -eu
umask 077
cd /data/local/rock5b-direct/go-lab
export PATH=/system/bin:/vendor/bin
mode=$1
g=p2p-wlan0-0
c(){ ./cli -p "$PWD/ctrl" -s "$PWD" -i "$@"; }
[ ! -S ctrl/wlan0 ] || exit 12
[ "$(settings get global wifi_on)" = 0 ] || exit 13
[ "$(iw dev | grep -c 'Interface ')" = 1 ] || exit 14
iw dev wlan0 info | grep -q 'type managed'
iw dev wlan0 link | grep -q 'Not connected'
mkdir -p ctrl
chmod 700 ctrl
tmp=$(mktemp -d /dev/agice.XXXXXX)
t=$tmp/join.conf
probe=0
finish(){
  if [ -n "${dh:-}" ]; then kill "$dh" 2>/dev/null || :; wait "$dh" 2>/dev/null || :; fi
  if [ -n "${sp:-}" ]; then kill "$sp" 2>/dev/null || :; wait "$sp" 2>/dev/null || :; fi
  if [ "$probe" = 1 ]; then iw dev r5go del 2>/dev/null || :; fi
  rm -f "$t"; rmdir "$tmp" || :
}
trap finish EXIT
trap 'exit 0' INT TERM HUP
ip link set wlan0 up
export OPENSSL_CONF=/dev/null
case "$mode" in
  he|vht)
    [ -f indoor-cn ] || exit 15
    [ -s upstream.conf ] || exit 16
    cat fixed.conf upstream.conf >"$t"
    timeout 20 iw dev wlan0 scan passive >/dev/null
    sleep 1
    iw dev wlan0 interface add r5go type __p2pgo
    probe=1
    ip link set r5go up
    export R5_FREQ=5180 R5_WIDTH=80 ROCK5B_INDOOR_CN=1
    bin=./supp; opt='freq=5180 ht40 vht max_oper_chwidth=80'
    if [ "$mode" = he ]; then bin=./supp-he; opt="$opt he"; fi ;;
  low)
    cp fixed.conf "$t"
    bin=./supp-stock; opt='freq=2437' ;;
  *) exit 2 ;;
esac
"$bin" -Dnl80211 -i wlan0 -c "$t" >"radio-$mode.log" 2>&1 &
sp=$!
n=0
while :; do
  id=$(c p2p-dev-wlan0 list_networks 2>/dev/null | awk '$1 ~ /^[0-9]+$/ && $2=="Agice-5B" && /P2P-PERSISTENT/{print $1;exit}')
  [ -z "$id" ] || break
  n=$((n+1)); [ "$n" -lt 10 ] && kill -0 "$sp" || exit 20
  sleep 1
done
rm -f "$t"
if [ "$mode" != low ]; then
  n=0
  until c wlan0 status | grep -q '^wpa_state=COMPLETED'; do
    n=$((n+1)); [ "$n" -lt 30 ] && kill -0 "$sp" || exit 21
    sleep 1
  done
  iw dev wlan0 link | grep -q 'freq: 5180'
fi
c p2p-dev-wlan0 p2p_group_add persistent="$id" $opt | grep -q '^OK'
sleep 3
iw dev "$g" info | grep -q 'type P2P-GO'
c "$g" status | grep -q '^ssid=Agice-5B$'
sh agice-net.sh >net.log 2>&1 &
dh=$!
sleep 2
kill -0 "$dh"
ip route get 192.168.77.10 | grep -q "dev $g"
if [ "$mode" != low ]; then
  iw dev "$g" info | grep -q 'channel 36 (5180 MHz), width: 80 MHz'
  if [ "${2:-keep}" = detach ]; then
    sleep 12
    c wlan0 disconnect | grep -q '^OK'
    sleep 8
    iw dev wlan0 link | grep -q 'Not connected'
  else
    # No DHCP or default route on wlan0. Keep this association on channel 36.
    [ -z "$(ip -4 -o addr show dev wlan0 scope global)" ]
    iw dev wlan0 link | grep -q 'freq: 5180'
  fi
  kill -0 "$sp" && kill -0 "$dh" || exit 23
  iw dev "$g" info | grep -q 'channel 36 (5180 MHz), width: 80 MHz'
fi
echo "READY $mode $(date)"
while kill -0 "$sp" && kill -0 "$dh" && [ -d "/sys/class/net/$g" ]; do
  [ "$mode" = low ] || [ -f indoor-cn ] || exit 0
  [ "$(cat /proc/sys/net/ipv4/ip_forward)" = 0 ] || exit 0
  [ ! -f halt-agice ] || exit 0
  sleep 2
done
exit 22
