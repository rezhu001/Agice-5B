#!/system/bin/sh
set -eu
umask 077
cd /data/local/rock5b-direct/go-lab
i=p2p-wlan0-0
iw dev "$i" info | grep -q 'type P2P-GO'
iw dev "$i" info | grep -Eq 'channel 36 \(5180 MHz\), width: 80 MHz|channel 6 \(2437 MHz\)'
[ "$(cat /proc/sys/net/ipv4/ip_forward)" = 0 ]
if ip rule | grep -q '^10500:'; then
  echo 'Projection network cannot start because policy routing priority 10500 is in use.' >&2
  exit 3
fi
if ip route show table all | grep -q '192.168.77\.'; then
  echo 'Projection network cannot start because the 192.168.77.0/24 subnet already has a route.' >&2
  exit 3
fi
ip addr add 192.168.77.1/24 dev "$i"
cleanup(){
  if [ -n "${pid:-}" ]; then kill "$pid" 2>/dev/null || :; fi
  if [ "${rule:-0}" = 1 ]; then ip rule del pref 10500 to 192.168.77.0/24 lookup main || :; fi
  ip addr del 192.168.77.1/24 dev "$i" 2>/dev/null || :
}
trap cleanup EXIT
trap 'exit 0' HUP INT TERM
ip rule add pref 10500 to 192.168.77.0/24 lookup main
rule=1
touch go.leases
chmod 600 go.leases
dnsmasq -d -C /dev/null --port=0 --no-resolv --no-hosts --interface="$i" --bind-interfaces --except-interface=lo --dhcp-range=192.168.77.10,192.168.77.30,255.255.255.0,1h --dhcp-option=3 --dhcp-option=6 --dhcp-leasefile="$PWD/go.leases" --pid-file="$PWD/dns.pid" >dhcp.log 2>&1 &
pid=$!
while kill -0 "$pid" 2>/dev/null && [ -d "/sys/class/net/$i" ]; do sleep 2; done
