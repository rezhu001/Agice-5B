#!/system/bin/sh
set -eu
export PATH=/system/bin:/vendor/bin
umask 077
cd /data/local/rock5b-direct/go-lab
[ -f enabled ] && [ ! -f halt-agice ] || exit 0
[ -s fixed.conf ] && [ -x cli ] && [ -x supp-stock ] || exit 1
exec >auto.log 2>&1
echo "START $(date)"
[ "$(settings get global wifi_on)" = 0 ] || { echo "Android Wi-Fi is active. Refusing to take it over."; exit 1; }
# A process killed by init may leave its socket files. Only remove known
# sockets if no owner replies and no group exists, in this private directory.
stale(){
  [ ! -e /sys/class/net/p2p-wlan0-0 ] || return 1
  if ./cli -p "$PWD/ctrl" -s "$PWD" -i wlan0 ping 2>/dev/null | grep -q PONG; then return 1; fi
  for n in wlan0 p2p-dev-wlan0 p2p-wlan0-0; do
    if [ -S "ctrl/$n" ]; then rm -f "ctrl/$n"; fi
  done
}
stale
fast=0
if [ -f indoor-cn ] && [ -s upstream.conf ]; then
  if [ ! -f /dev/agice-api66 ]; then
    if sh api66.sh load; then
      touch /dev/agice-api66
    else
      echo "API 66 unavailable. Keep the fallback if wlan0 is usable."
    fi
  fi
  if [ -f /dev/agice-api66 ]; then fast=1; fi
fi
child=
stop_child(){
  if [ -n "$child" ]; then
    kill "$child" 2>/dev/null || :
    wait "$child" 2>/dev/null || :
    child=
  fi
}
trap stop_child EXIT
trap 'exit 0' TERM INT HUP
enabled(){ [ -f enabled ] && [ ! -f halt-agice ]; }
run(){
  echo "TRY $1 ${2:-keep} $(date)"
  sh radio.sh "$1" "${2:-keep}" &
  child=$!
  n=0
  while kill -0 "$child" 2>/dev/null; do
    enabled || exit 0
    sleep 3
    n=$((n+1))
    if [ "$1" = low ] && [ "$fast" = 1 ] && [ -f indoor-cn ] && [ "$n" -ge 100 ]; then
      # Only retry the faster band when the fallback group has no client.
      if iw dev p2p-wlan0-0 station dump >stations.tmp 2>/dev/null && [ ! -s stations.tmp ]; then
        echo "Idle fallback. Retrying 5 GHz."
        stop_child
        return 0
      fi
      n=0
    fi
  done
  rc=0; wait "$child" || rc=$?; child=
  echo "EXIT $1 rc=$rc $(date)"
}
while enabled; do
  if [ "$fast" = 1 ] && [ -f indoor-cn ]; then
    policy=$(cat policy 2>/dev/null || echo keep)
    case "$policy" in
      keep) paths="keep" ;;
      adaptive) paths="detach keep" ;;
      detach) paths="detach" ;;
      *) echo 'Unknown upstream policy'; exit 2 ;;
    esac
    for mode in he vht; do
      if [ "$mode" = he ] && [ -f prefer-vht ]; then continue; fi
      for path in $paths; do
        run "$mode" "$path"
        enabled || exit 0
        sleep 3
      done
    done
  fi
  run low
  sleep 5
done
