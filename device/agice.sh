#!/system/bin/sh
set -eu
umask 077
cd /data/local/rock5b-direct/go-lab
case "${1:-status}" in
 status)
   echo "service=$(getprop init.svc.agice-go)"
   if [ -f enabled ]; then echo 'autostart=yes'; else echo 'autostart=no'; fi
   if [ -f indoor-cn ]; then echo 'indoor-5GHz=enabled'; else echo 'indoor-5GHz=disabled'; fi
   echo 'Ethernet route:'
   ip -4 route get 223.5.5.5 || :
   echo 'Upstream Wi-Fi, then phone group:'
   iw dev wlan0 link | grep -E 'Not connected|freq:|bitrate' || :
   g=p2p-wlan0-0
   if [ -e "/sys/class/net/$g" ]; then
     iw dev "$g" info | grep -E 'type |channel ' || :
     ./cli -p "$PWD/ctrl" -s "$PWD" -i "$g" status | grep -E '^ssid=|^mode=|^freq=' || :
     ip -4 addr show dev "$g" | grep 'inet ' || :
     iw dev "$g" station dump | grep -E 'authorized:|signal:|bitrate|connected time' || :
   else
     echo 'No active group.'
   fi ;;
 stop|disable)
   touch halt-agice
   if [ "$1" = disable ]; then rm -f enabled indoor-cn; fi
   echo 'Stop requested. Wait for the service to exit.' ;;
 start-indoor-cn|start-24)
   [ "$(getprop init.svc.agice-go)" != running ] || { echo 'Stop first and wait for exit'; exit 3; }
   [ -s fixed.conf ] && [ -x cli ] && [ -x supp-stock ] || {
     echo 'Configure the group and install cli and supp-stock first.' >&2
     exit 1
   }
   if [ "$1" = start-indoor-cn ]; then
     [ -s upstream.conf ] && [ -s api66.sha256 ] && [ -x supp ] && [ -x supp-he ] || {
       echo 'Missing 5 GHz prerequisites. See device/README.md.' >&2
       exit 1
     }
     touch indoor-cn
   else
     rm -f indoor-cn
   fi
   touch enabled
   rm -f halt-agice
   setprop ctl.start agice-go ;;
 *) echo 'status | disable | stop | start-indoor-cn | start-24'; exit 2 ;;
esac
