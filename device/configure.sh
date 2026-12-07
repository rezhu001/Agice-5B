#!/system/bin/sh
set -eu
umask 077
export LC_ALL=C
cd /data/local/rock5b-direct/go-lab
[ "$(id -u)" = 0 ] || exit 1
[ "$(getprop init.svc.agice-go)" != running ] || { echo 'Disable agice-go first.' >&2; exit 1; }
. ./config-lib.sh

case "${1:-}" in
    group) dest=fixed.conf ;;
    upstream) dest=upstream.conf ;;
    approve-api66)
        # This is a local pin AFTER manual provenance/ABI checks, not a signature.
        sh api66.sh approve-local-build
        exit ;;
    *) echo 'Usage: configure.sh group | upstream | approve-api66' >&2; exit 2 ;;
esac

[ ! -e "$dest" ] || {
    echo "Refusing to overwrite $dest. Back it up outside the source tree and move it aside first." >&2
    exit 1
}
[ -t 0 ] || { echo 'Use an interactive terminal.' >&2; exit 1; }
tmp=$(mktemp "./$dest.XXXXXX")
tty_state=$(stty -g)
trap 'stty "$tty_state"; rm -f "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
if [ "$1" = upstream ]; then
    printf 'Authorized channel-36 WPA2 network name: '
    IFS= read -r name
fi
printf 'Passphrase (8-63 printable ASCII, no double quote or backslash): '
stty -echo
IFS= read -r key
printf '\nConfirm passphrase: '
IFS= read -r confirm
stty "$tty_state"
printf '\n'
[ "$key" = "$confirm" ] || { echo 'Passphrases differ.' >&2; exit 1; }
if [ "$1" = upstream ]; then
    upstream_config >"$tmp"
else
    group_config >"$tmp"
fi
unset key confirm
chmod 600 "$tmp"
mv "$tmp" "$dest"
echo "Saved private $dest. No radio was started."
