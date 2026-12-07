#requires -Version 7.3
[CmdletBinding()]
param(
    [Parameter(Position=0)]
    [ValidateSet('status','disable','start-indoor-cn','start-24','latency')]
    [string]$Action='status',
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Target,
    [string]$Adb='adb',
    [ValidateRange(1,65535)][int]$ServerPort=5037,
    [string]$BoardDir='/data/local/rock5b-direct/go-lab'
)
$ErrorActionPreference='Stop'
$PSNativeCommandArgumentPassing='Standard'
. (Join-Path $PSScriptRoot 'Adb.ps1')
Assert-BoardPath $BoardDir
Connect-Agice

if ($Action -eq 'latency') {
    # A single client is required so the measurement cannot silently switch peers.
    $measure = @'
set -eu
i=p2p-wlan0-0
set -- $(iw dev "$i" station dump | awk '/^Station / {print $2}')
[ "$#" -eq 1 ] || { echo 'Connect exactly one client.' >&2; exit 3; }
addr=$(awk -v m="$1" 'tolower($2)==tolower(m) {print $3;exit}' go.leases)
echo "$addr" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' || {
    echo 'No IPv4 DHCP lease for this client.' >&2; exit 4
}
f=/sys/class/net/$i/statistics/tx_bytes
echo "start=$(cat "$f")"
ping -I "$i" -c 100 -i 0.2 -W 1 "$addr"
echo "end=$(cat "$f")"
'@
    $lines=Invoke-Board ("cd $BoardDir || exit 1" + [char]10 + ($measure -replace "\x0d",''))
    $lines | Where-Object { $_ -match 'statistics|transmitted|rtt|^start=|^end=' }
    $values=@($lines | ForEach-Object {
        if ($_ -match 'time=([0-9.]+) ms') {
            [double]::Parse($Matches[1],[cultureinfo]::InvariantCulture)
        }
    } | Sort-Object)
    $n=$values.Count
    if (!$n) { throw 'No usable ping replies.' }
    $median=($values[[math]::Floor(($n-1)/2)]+$values[[math]::Floor($n/2)])/2
    "Replies=$n/100  median=$median ms  P95=$($values[[math]::Ceiling($n*.95)-1]) ms"
    return
}
if ($Action -eq 'status') {
    Invoke-Board "cd $BoardDir && sh agice.sh status"
    return
}
Invoke-Board "cd $BoardDir && sh agice.sh disable"
for ($n=0; $n -lt 60; $n++) {
    $state=Invoke-Board 'getprop init.svc.agice-go'
    if ($state -eq 'stopped') { break }
    if (!$state) { throw 'Android init has no agice-go service. Check device installation.' }
    Start-Sleep 2
}
if ($n -eq 60) { throw 'Timed out waiting for the service to stop.' }
if ($Action -ne 'disable') {
    Invoke-Board "cd $BoardDir && sh agice.sh $Action"
    'Start requested. Run status after association and DHCP complete.'
}
