#requires -Version 7.3
[CmdletBinding()]
param(
    [Parameter(Position=0)]
    [ValidateSet('inspect','apply','https')][string]$Action='inspect',
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Target,
    [string]$Adb='adb',
    [ValidateRange(1,65535)][int]$ServerPort=5037,
    [string]$Jar='/data/local/rock5b-direct/ethernet/agice-ethernet.jar',
    [ValidatePattern('^[A-Za-z0-9_.-]{1,15}$')][string]$Interface='eth0',
    [ValidatePattern('^[0-9.]+/[0-9]{1,2}$')][string]$ExpectedAddress,
    [ValidatePattern('^([0-9.]+|-)$')][string]$Gateway,
    [ValidatePattern('^([0-9.,]+|-)$')][string]$Dns,
    [ValidatePattern('^[A-Za-z0-9.-]+$')][string]$TestHost
)
$ErrorActionPreference='Stop'
$PSNativeCommandArgumentPassing='Standard'
. (Join-Path $PSScriptRoot '../Adb.ps1')
Assert-BoardPath $Jar
$base="CLASSPATH=$Jar app_process /system/bin AgiceEthernet"
switch ($Action) {
    'inspect' {
        Connect-Agice
        Invoke-Board "$base inspect $Interface && ip -4 route show table $Interface && cat /proc/sys/net/ipv4/ip_forward"
    }
    'https' {
        if (!$TestHost) { throw 'Supply -TestHost with a DNS host that accepts HTTPS HEAD.' }
        Connect-Agice
        Invoke-Board "$base https $TestHost"
    }
    'apply' {
        if (!$ExpectedAddress -or !$Gateway -or !$Dns) {
            throw 'Supply -ExpectedAddress, -Gateway and -Dns. A literal dash clears a field.'
        }
        Connect-Agice
        Write-Warning 'The Ethernet connection may drop. Reconnect and run inspect before retrying.'
        Invoke-Board "$base apply $Interface $ExpectedAddress $Gateway $Dns"
    }
}
