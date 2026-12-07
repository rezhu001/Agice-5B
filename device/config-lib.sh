# Sourced by configure.sh and tests.sh. Keep credentials in shell variables.
# LC_ALL=C makes shell lengths byte counts. Reject characters that could
# escape the one-line wpa_supplicant quoted passphrase representation.
valid_passphrase() {
    [ "${#key}" -ge 8 ] && [ "${#key}" -le 63 ] || return 1
    case "$key" in *[![:print:]]*|*'"'*|*'\'*) return 1 ;; esac
}

group_config() {
    valid_passphrase || return 1
    cat <<'CONF'
ctrl_interface=/data/local/rock5b-direct/go-lab/ctrl
device_name=Agice-5B
device_type=1-0050F204-1
p2p_no_group_iface=0
network={
 ssid="Agice-5B"
CONF
    printf ' psk="%s"\n' "$key"
    cat <<'CONF'
 proto=RSN
 key_mgmt=WPA-PSK
 pairwise=CCMP
 group=CCMP
 mode=3
 disabled=2
}
CONF
}

upstream_config() {
    valid_passphrase || return 1
    [ -n "$name" ] && [ "${#name}" -le 32 ] || return 1
    # Hex encoding preserves UTF-8 names, spaces and punctuation.
    hex=$(printf '%s' "$name" | od -An -tx1 | tr -d ' \n')
    [ "${#hex}" -eq "$((2 * ${#name}))" ] || return 1
    printf 'network={\n ssid=%s\n psk="%s"\n' "$hex" "$key"
    cat <<'CONF'
 key_mgmt=WPA-PSK
 scan_freq=5180
 freq_list=5180
}
CONF
}
