# Shared by Agice.ps1 and ethernet/Ethernet.ps1.
# Caller supplies $Adb, $ServerPort and $Target. Only an explicit target is used.
function Connect-Agice {
    if ($Target -match '^[a-zA-Z0-9_.-]+:[0-9]{1,5}$') {
        & $Adb -P $ServerPort connect $Target | Out-Host
        if ($LASTEXITCODE) { throw 'ADB connect failed.' }
    }
    $state = & $Adb -P $ServerPort -s $Target get-state
    if ($LASTEXITCODE -or $state -ne 'device') {
        throw 'Board unavailable. Check the endpoint, cable and ADB authorization.'
    }
}

function Assert-BoardPath([string]$Path) {
    if ($Path -cnotmatch '^/[A-Za-z0-9._/-]+$' -or $Path -match '(^|/)\.\.?(/|$)') {
        throw 'Use an absolute Android path with simple directory names.'
    }
}

function Invoke-Board([string]$Command) {
    $quoted = "'" + $Command.Replace("'", "'\''") + "'"
    & $Adb -P $ServerPort -s $Target shell "su 0 sh -c $quoted"
    if ($LASTEXITCODE) {
        throw "Board command failed (exit $LASTEXITCODE). Check device permissions and service state."
    }
}
