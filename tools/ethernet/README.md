# Android 12 静态以太网工具

当手机直连 5B 投屏，而 5B 需要通过 RJ45 上网时，可以从 Android 以太网设置配置有线网关和 DNS。若目标固件没有可用的设置界面，这里提供一个可选的命令行工具。

工具通过反射访问 Android 12 的 `IEthernetManager` 隐藏接口。仅处理已有静态 IPv4 地址的接口，保留地址和前缀，只调整网关和 DNS。它不修改 Windows 共享、防火墙或板端转发。不同 ROM、权限策略和 Android 版本可能不兼容。若遇到找不到字段、方法或权限错误，请停止写入并先核对目标系统源码。

## 构建

在 Linux 或 WSL 中，从当前目录运行。需要 JDK 17、Android SDK Platform 和包含 [D8](https://developer.android.com/tools/d8) 的 Build Tools。路径和版本按已安装的 SDK 填写。`ANDROID_PLATFORM` 指定 D8 使用的库，默认是 `android-31`。最低运行 API 仍是 31。

```sh
export ANDROID_HOME="$HOME/Android/Sdk"
export ANDROID_PLATFORM=android-34
export BUILD_TOOLS_VERSION=34.0.0
sh build.sh
```

产物为 `build/agice-ethernet.jar`，其中包含 `classes.dex`。只在可信环境中自行构建。若从 WSL 复制到 Windows，请将文件放在当前目录下相同的相对路径。

## 部署

在 PowerShell 7.3 或更新版本运行。使用有线、USB 或其他独立管理连接，并提前确认可用的串口恢复途径。示例适用于首次安装。已有同名文件时先核对版本并保留原件。

```powershell
$board = Read-Host '输入 5B 的 ADB 序列号或网络端点'
$p = @{ Target = $board; Adb = 'adb'; ServerPort = 5037 }
$a = @('-P', $p.ServerPort, '-s', $board)
# 使用网络端点时先运行 adb connect，并在板上确认授权
if ($board -match ':') { & $p.Adb -P $p.ServerPort connect $board }
& $p.Adb @a push ./build/agice-ethernet.jar /data/local/tmp/agice-ethernet.jar
& $p.Adb @a shell "su 0 sh -c 'set -e; umask 077; d=/data/local/rock5b-direct/ethernet; mkdir -p `$d; test ! -e `$d/agice-ethernet.jar; cp /data/local/tmp/agice-ethernet.jar `$d/; chmod 600 `$d/agice-ethernet.jar; sha256sum `$d/agice-ethernet.jar'"
Get-FileHash ./build/agice-ethernet.jar -Algorithm SHA256
```

逐步检查命令是否成功，确认板端和电脑的哈希一致后再运行。确保板端目标目录及所有父目录仅由可信用户写入。若另选安装路径，调用脚本时用 `-Jar` 指定绝对路径。

## 查看、配置、恢复

1. 若通过 Windows 上网，先确认电脑能上网，并且共享的源接口和目标有线接口正确。记录共享前的设置。5B 的静态地址必须与有线网关处于同一子网，且不能与投屏网冲突。无需共享时可以直接使用有线网络的现有网关。
2. 先运行以下读取命令。记录原来的 `address`、`gateway` 和 `dns`，包括表示未设置的 `-`。工具不会自动备份。默认接口是 `eth0`，可用 `-Interface` 指定实际接口。

```powershell
./Ethernet.ps1 inspect @p
```

3. 仅当显示 `assignment=STATIC` 且确认目标地址正确时再写入。DNS 服务会接收板卡的域名查询，请选用受信任且能到达的服务器。多个 DNS 用英文逗号隔开，不加空格。

```powershell
$cidr = Read-Host '输入上一步的 address，含前缀长度'
$gateway = Read-Host '输入实际 IPv4 网关'
$dns = Read-Host '输入 DNS 列表'
./Ethernet.ps1 apply @p -ExpectedAddress $cidr -Gateway $gateway -Dns $dns
```

4. Android 可能短暂重建接口，导致 ADB 在返回结果前断线。重新连接并核对配置后再决定是否重试。选择自己允许访问且接受 HTTPS HEAD 的站点进行测试。该命令会触发 DNS 查询和网络请求。核对路由时可在板端使用 `ip route get` 加实际目标地址，确认出口为有线接口。

```powershell
./Ethernet.ps1 inspect @p
./Ethernet.ps1 https @p -TestHost (Read-Host '输入要测试的域名')
```

5. 回退时再次执行 `apply`，按记录填回原值。只有当原网关和 DNS 都为空时，才使用下面这条命令。还原电脑侧共享设置需要在 Windows 上单独操作。

```powershell
./Ethernet.ps1 apply @p -ExpectedAddress $cidr -Gateway '-' -Dns '-'
```

若有线连接失效，从串口进入 Android root shell。先读取配置，再将最后一行的三个占位值换为先前记录的实际值。

```sh
export CLASSPATH=/data/local/rock5b-direct/ethernet/agice-ethernet.jar
app_process /system/bin AgiceEthernet inspect eth0
app_process /system/bin AgiceEthernet apply eth0 EXPECTED_IP/PREFIX OLD_GATEWAY OLD_DNS
```

完成恢复后可以保留该文件。它不会安装开机服务。公开版支持自定义接口、网关和 DNS。原型在指定 ROCK 5B 固件上使用过相同的 Binder 接口，整理后的通用参数版本仍需目标机复测。
