#!/bin/sh
# Host-only tests. Never source or execute the real radio, module or network scripts.
set -eu
export LC_ALL=C
cd "$(dirname "$0")"
for f in *.sh; do sh -n "$f"; done
. ./config-lib.sh
fail() { echo "FAIL: $*" >&2; exit 1; }

key=1234567
if valid_passphrase; then fail short; fi
key='abcdefgh"'
if valid_passphrase; then fail quote; fi
key='abcdefgh\'
if valid_passphrase; then fail backslash; fi
key='abcdefgh
more'
if valid_passphrase; then fail multiline; fi
key=$(printf '%064d' 0)
if valid_passphrase; then fail long; fi
key=$(printf '%063d' 0)
valid_passphrase || fail boundary
key='test $ #'
group=$(group_config)
printf '%s\n' "$group" | grep -Fx ' psk="test $ #"' >/dev/null || fail literal
printf '%s\n' "$group" | grep -Fx ' mode=3' >/dev/null || fail mode
printf '%s\n' "$group" | grep -Fx ' disabled=2' >/dev/null || fail persistent
name='Lab 网络'
upstream=$(upstream_config)
printf '%s\n' "$upstream" | grep -Fx ' ssid=4c616220e7bd91e7bb9c' >/dev/null || fail utf8
printf '%s\n' "$upstream" | grep -Fx ' freq_list=5180' >/dev/null || fail frequency
name=$(printf '%033d' 0)
if upstream_config >/dev/null; then fail ssid_length; fi
name=''
if upstream_config >/dev/null; then fail empty; fi

# Rebind the supervisor to an isolated fixture. Stub all device actions.
tmp=$(mktemp -d)
cleanup() {
    for f in auto.sh settings cli supp-stock sleep api66.sh radio.sh fixed.conf upstream.conf \
        policy enabled indoor-cn loaded attempts halt-agice auto.log; do
        rm -f "$tmp/$f"
    done
    rmdir "$tmp"
}
trap cleanup EXIT
sed -e '1s|^#!/system/bin/sh$|#!/bin/sh|' \
    -e 's|^cd /data/local/rock5b-direct/go-lab$|cd .|' \
    -e 's|^export PATH=.*|export PATH="$PWD:$PATH"|' \
    -e 's|/dev/agice-api66|./loaded|g' \
    -e 's|/sys/class/net/p2p-wlan0-0|./fake-group|g' auto.sh >"$tmp/auto.sh"
if grep -Eq '/(data|sys|system|vendor)/' "$tmp/auto.sh"; then fail isolation; fi
(
    cd "$tmp"
    printf '#!/bin/sh\necho 0\n' >settings
    printf '#!/bin/sh\nexit 1\n' >cli
    printf '#!/bin/sh\nexit 0\n' >supp-stock
    printf '#!/bin/sh\n/bin/sleep 0.02\n' >sleep
    chmod +x settings cli supp-stock sleep
    echo 'exit 0' >api66.sh
    cat >radio.sh <<'SH'
echo "$1 $2" >>attempts
if [ "$1" = low ]; then touch halt-agice; fi
exit 22
SH
    echo dummy >fixed.conf
    echo dummy >upstream.conf
    echo adaptive >policy
    sh auto.sh
    [ ! -e attempts ] || fail default_off
    touch enabled
    sh auto.sh
    [ "$(cat attempts)" = 'low keep' ] || fail no_indoor
    rm halt-agice attempts
    touch indoor-cn
    sh auto.sh
    [ "$(cat attempts)" = 'he detach
he keep
vht detach
vht keep
low keep' ] || fail adaptive
)
echo 'Configuration and supervisor tests passed.'
