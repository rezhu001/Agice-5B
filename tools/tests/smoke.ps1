#requires -Version 7.3
# No device, network, credentials or third-party PowerShell modules needed.
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot
$hotspot=Join-Path $root 'Agice.ps1'
$ethernet=Join-Path $root 'ethernet/Ethernet.ps1'
$agiceTestCalls=[System.Collections.Generic.List[string]]::new()
function Invoke-FakeAdb {
    $global:LASTEXITCODE=0
    if (($args[0..1] -join ' ') -ne '-P 5040') { throw 'Wrong server port' }
    if ($args[2] -eq 'connect') { return }
    if (($args[2..3] -join ' ') -ne '-s test-board') { throw 'Wrong target' }
    if ($args[4] -eq 'get-state') { return 'device' }
    if ($args[4] -ne 'shell' -or $args.Count -ne 6) { throw 'Invalid invocation' }
    $cmd=$args[5]
    $agiceTestCalls.Add($cmd)
    if ($cmd -match 'getprop init.svc.agice-go') { return 'stopped' }
    if ($cmd -match 'ping -I') {
        foreach ($n in 1..100) { "reply time=$n.5 ms" }
    }
}
function Assert-Rejected([scriptblock]$Run) {
    $count=$agiceTestCalls.Count
    $rejected=$false
    try { & $Run } catch { $rejected=$true }
    if (!$rejected -or $count -ne $agiceTestCalls.Count) { throw 'Invalid input reached board' }
}
$opts=@{Target='test-board'; Adb='Invoke-FakeAdb'; ServerPort=5040}
& $hotspot status @opts -BoardDir /data/test
if ($agiceTestCalls[-1] -notmatch 'cd /data/test && sh agice.sh status') { throw 'Status path' }
& $hotspot start-24 @opts | Out-Null
if ($agiceTestCalls[-1] -notmatch 'agice.sh start-24') { throw 'Startup failed' }
$result=(& $hotspot latency @opts) -join ' '
if ($result -notmatch 'median=51 ms  P95=95.5 ms') { throw "Wrong statistics $result" }
& $ethernet inspect @opts -Jar /data/test/tool.jar
if ($agiceTestCalls[-1] -notmatch 'CLASSPATH=/data/test/tool.jar .* inspect eth0') { throw 'Inspect path' }
& $ethernet apply @opts -ExpectedAddress '192.0.2.2/24' -Gateway '192.0.2.1' -Dns '192.0.2.1' -WarningAction SilentlyContinue
if ($agiceTestCalls[-1] -notmatch 'apply eth0 192.0.2.2/24 192.0.2.1 192.0.2.1') { throw 'Apply command' }
& $ethernet apply @opts -ExpectedAddress '192.0.2.2/24' -Gateway '-' -Dns '-' -WarningAction SilentlyContinue
if ($agiceTestCalls[-1] -notmatch 'apply eth0 192.0.2.2/24 - -') { throw 'Clear command' }
Assert-Rejected { & $hotspot status @opts -BoardDir '/data/a;id' }
Assert-Rejected { & $ethernet inspect @opts -Jar '/data/../tmp/file.jar' }
Assert-Rejected { & $ethernet apply @opts }
Assert-Rejected { & $ethernet https @opts -TestHost 'example.org;id' }
'PowerShell smoke checks passed.'
