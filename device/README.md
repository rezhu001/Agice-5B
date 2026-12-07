# 板端服务与私有配置

适用于 Radxa ROCK 5B、Intel AX210 PCI ID 8086:2725、Android 12 厂商镜像、Linux 5.10.66。实机验证了持久组、手机回连、80 MHz 直连和同名 2.4 GHz 回退。**公开版改用手工录入获授权的上游网络，不读取 Android 的 Wi-Fi 凭据库。** 私有配置向导、跨板检查和 DHCP 选项经过发布调整，仍需在你的设备上验证。项目没有提供通用 Android 安装包，也不承诺其他板卡、系统或固件可用。

## 准备条件

- 先准备有线管理和独立串口恢复通道。保留自己的原始镜像与配置。这里不执行刷写、分区操作、系统解锁或 SELinux 策略变更。
- Android 需允许受信任的管理员安装 init 服务，在启动完成后执行板端脚本，并具备控制网卡、路由和 DHCP 的权限。参考系统已经有 AX210 基础驱动、`wlan0`、`iw`、`ip`、`dnsmasq` 和相应的 init/SELinux 集成。量产系统可能限制从 /data 执行程序。请在自己的系统构建中处理权限及文件标签，避免给普通应用开放 root 脚本的写权限。
- 关闭 Android 自带 Wi-Fi 和热点，确认网卡空闲。保留网线管理。确保 `192.168.77.0/24` 与策略路由优先级 `10500` 未被其他网络使用。服务要求 IPv4 转发处于关闭状态。
- 5 GHz 模式只供中国大陆室内测试，需遵守当地频谱、天线、功率和设备认证要求。室内声明影响整个系统，服务不能自动判断位置。**移到车内或离开室内前，应先停用服务或切换到当地允许的模式。** 保留驱动、内核及固件的信道校验。这里没有启用 DFS 或 160 MHz 广播。
- 无法满足 5 GHz 前提时，可先验证本地允许的 2.4 GHz 信道 6。该模式不需要上游网络、实验内核或切换 API 66 模块。

## 部署文件

运行目录固定为 `/data/local/rock5b-direct/go-lab`。以下示例用于全新安装。若该目录、同名 init 服务或已有配置存在，先停用并备份旧环境，逐项对照。不要把发行目录直接覆盖到正在运行的实机。

1. 在 Android root shell 中建立私有目录。核对路径没有符号链接，父目录由可信管理员控制。新建的 `rock5b-direct` 和 `go-lab` 均应为 root 所有、权限 0700。
2. 通过自己的受信任系统构建或受控传输，将本目录中的 `agice.sh`、`auto.sh`、`radio.sh`、`agice-net.sh`、`api66.sh`、`configure.sh`、`config-lib.sh` 和 `policy` 放入运行目录。脚本归 root，使用 LF 换行。用户态程序需有执行权限。不要在不可信用户可写的位置直接运行这些程序。
3. 将 `agice-go.rc` 纳入本机的 `/vendor/etc/init/`，使用与该镜像相容的标签、root 所有权和 0644 权限。按 Android 系统构建方式更新并重启，让 init 读取服务定义。缺少本地 `enabled` 文件时，启动入口立即退出。
4. 准备下表中的独立 ARM64 产物。项目不分发板端二进制、固件或口令。驱动文件必须与正在运行的内核 ABI 和板卡匹配。

| 运行目录内的相对路径 | 用途 |
|---|---|
| `cli` | wpa_cli 2.11 |
| `supp-stock` | 未修改的 wpa_supplicant 2.11，启用 nl80211、P2P、WPS、AP 和控制接口，用于 2.4 GHz |
| `supp`、`supp-he` | 使用本项目室内 GO 补丁的 Wi-Fi 5 和 Wi-Fi 6 两个构建，用于 5 GHz |
| `api66/iwlwifi.ko`、`api66/iwlmvm.ko` | 针对本机 5.10.66 内核构建的 Intel 模块 |
| `api66/iwlwifi-ty-a0-gf-a0-66.ucode`、`api66/iwlwifi-ty-a0-gf-a0.pnvm` | 从许可允许的上游渠道获取匹配的固件和 PNVM |
| `api66/intel/` | 原有 Intel 蓝牙固件目录，可链接到本机已核验的 `/vendor/etc/firmware/intel` |

5 GHz 加载脚本检查板型、PCI ID、系统版本、内核版本和 `/proc/config.gz` 中的 `CONFIG_CFG80211_CERTIFICATION_ONUS=y`、`CONFIG_CFG80211_REG_RELAX_NO_IR=y`。内核需提供可读配置。它只在本次启动中卸载旧 Intel 模块、切换全局固件搜索路径并加载新模块。其他依赖同一路径的设备也需要保留访问其固件的能力。若更换模块中途失败，网卡可能暂时不可用，应停用服务、检查日志、恢复正常启动，再处理兼容性。

## 首次配置

以下命令在 Android 交互式 root 终端中执行。请关闭终端录制和 shell 跟踪。向导关闭口令回显，要求输入 8 至 63 个可打印 ASCII 字符，双引号和反斜杠除外。建议为热点生成独立的强口令。向导拒绝覆盖已有配置。更换时先停用服务，将原文件移至代码树外的私有备份目录。

```sh
cd /data/local/rock5b-direct/go-lab
sh configure.sh group
sh agice.sh start-24
sh agice.sh status
```

手机从普通 Wi-Fi 列表连接 `Agice-5B`，保存口令并启用自动连接。提示该网络无互联网时选择保留连接。组地址为 `192.168.77.1`。公开版 DHCP 仅提供本地网段地址，不向手机通告默认网关和 DNS。手机是否同时走蜂窝数据取决于系统设置。不同 Android 版本识别纯局域网的行为可能不同。

如需 5 GHz，准备一个获准使用、支持 WPA2-PSK、在信道 36 上有覆盖的上游网络。在执行下一组命令前，先用 `sh agice.sh disable` 停止服务，等待 `getprop init.svc.agice-go` 返回 `stopped`。**先独立核验内核、两份模块和固件的来源、版本及完整性**。下方登记命令仅保存本地摘要，无法证明来源可信，也不能代替 ABI 检查。

```sh
sh configure.sh upstream
sh configure.sh approve-api66
sh agice.sh start-indoor-cn
sh agice.sh status
```

两个启动命令均会启用后续开机自启。`start-indoor-cn` 表示明确确认设备仍位于中国大陆室内，并且允许在后续每次开机沿用这一条件。环境改变前先 `disable`。如只需要 2.4 GHz，待服务停止后执行 `start-24`。

本地 `fixed.conf`、`upstream.conf` 以明文保存密钥，仅限 root 读取。切勿上传这些文件、配置副本、运行日志或 DHCP 租约。5 GHz 启动时会在 /dev 下短暂拼接配置。强制中断后如有残留，应在服务停止后安全处理。

## 运行与检查

`policy` 只包含一行策略名称，默认是 `adaptive`。可在停用服务后编辑。

| 策略 | 5 GHz 建组后的行为 |
|---|---|
| `adaptive` | 先断开上游。若组丢失，在相同无线规格下保留关联重试 |
| `keep` | 保留与上游的无线关联，不主动为 wlan0 配置 IPv4 地址或上网路由 |
| `detach` | 只尝试断开上游后独立运行 |

执行顺序为 HE80、VHT80、同名 2.4 GHz 备用组。两种 5 GHz 模式启动时都需要临时关联上游。实际设备曾在断开时触发 Intel 固件错误，自动回退仅在网卡可恢复时有效。备用组无人连接时约每五分钟尝试恢复高频段。已连接手机时不会仅为升级频段拆组。

- `sh agice.sh status` 检查组接口、手机认证和比特率。上游显示未连接在独立模式下是正常状态。
- `ip route get 192.168.77.10` 应显示 `p2p-wlan0-0`。用实际客户端地址检查时结果应相同。独立配置的有线互联网可另用 `ip route get 223.5.5.5` 检查。
- `sh agice.sh disable` 停止热点并清除室内和自启标志。停止服务不会卸载已加载的模块。若系统原有启动链未更改，停用后正常重启可回到厂商模块。此步骤不会还原内核。
- 出现问题时检查 `auto.log`、`radio-*.log`、`net.log` 和 `dhcp.log`。若异常退出遗留策略路由，先核对归属，再清理本服务的规则。脚本不会自动删除来源不明的规则。
- 在 Linux 上运行 `sh device/tests.sh` 可离线检查配置生成、口令边界及模拟的策略顺序。测试不会操作无线网卡、Android 或内核模块，不能代替实机验证。
