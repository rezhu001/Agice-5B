# Agice-5B

**用 Radxa ROCK 5B 和内置 Intel AX210 建立手机投屏专网。** Android 开机后自动建立 Wi-Fi Direct 群组，手机通过普通 Wi-Fi 列表加入。投屏流量在手机和板卡之间直传，板卡通过 RJ45 上网。

[English overview](docs/english.md) · [部署指南](device/README.md) · [驱动与内核](platform/README.md) · [实测数据](docs/results.md) · [故障排查](docs/troubleshooting.md)

这个项目起源于为 BMW E92 双驼峰中控制作一台外挂主机的尝试。当前开源的是已经在室内工作台验证过的无线连接、系统适配和管理工具。车载安装、HUD 光学结构、CarWith、小爱同学、CAN 和摄像头集成都还没有实现。

## 实机表现

| 项目 | 参考机结果 |
| --- | --- |
| 主板与系统 | ROCK 5B，RK3588，16 GB，NVMe 启动，Radxa Android 12，Linux 5.10.66 |
| 无线与手机 | 内置 AX210，小米 14，WPA2，实际协商 Wi-Fi 6、80 MHz |
| 启动 | 正常重启后自动广播固定名称，手机曾成功自动回连 |
| 网络分工 | 手机直连板卡，板卡默认互联网出口为以太网，默认不向手机共享互联网 |
| 动态投屏 | 一次持续传输窗口的网络往返中位数为 3.31 ms，P95 为 26.3 ms，低流量时延迟可显著升高 |

以上是特定硬件和环境下的测量。网络往返只覆盖投屏延迟的一部分。公开版把私有配置改成了交互式初始化，并增加了部署检查，尚未在第二块空白板上完整复装。

## 网络结构

```mermaid
flowchart LR
    phone["手机 · 投屏客户端"] <-->|"本地 Wi-Fi 直连"| go["AX210 · P2P-GO"]
    go --- board["ROCK 5B · Android 12"]
    board -->|"eth0 / RJ45"| gateway["路由器或共享网络的电脑"]
    gateway --> internet["互联网"]
    ap["已有的信道 36 接入点"] -. "5 GHz 建组时临时关联，必要时保留" .-> go
```

**最重要的限制**是 AX210 在参考环境下无法从未关联状态直接启动 5 GHz 组。程序先关联一个已授权的同信道接入点，建立手机直连组后尝试断开。若固件在断开时重置，服务会保留关联重试。即使保留关联，投屏仍走独立的组接口，两个接口共用同一块无线电。

默认的 `adaptive` 顺序如下。

1. Wi-Fi 6，80 MHz，先试断开上游，失败后保留关联。
2. Wi-Fi 5，80 MHz，同样按上述顺序尝试。
3. 同名 2.4 GHz 备用组。没有可用的信道 36 接入点时，可直接选择此模式。

> [!IMPORTANT]
> 5 GHz 路径只针对已确认的中国大陆室内工作台。程序的室内声明影响整台设备，无法自动识别车辆、室外环境或所在地区。移到车上或离开室内之前，请停用室内模式。请遵守使用地的频谱、设备和发射条件。项目没有车规认证。

## 从哪里开始

这是面向有 Android 系统开发经验的实验项目。需要 root、匹配当前板卡的内核和模块、独立恢复通道，以及一台用于交叉编译的 Linux 电脑。请先确认是 **ROCK 5B**，其他型号和 Android 固件尚未验证。

| 阶段 | 说明 |
| --- | --- |
| 1. 了解限制并备份 | 阅读[架构与恢复准备](docs/architecture.md)，确认串口能进入引导程序，保存自己板卡的原始启动镜像 |
| 2. 检查板级支持 | 阅读[平台适配](platform/README.md)，核对内核配置、AX210 驱动、固件和 Android 服务 |
| 3. 构建建组程序 | 按[无线用户态构建说明](wireless/README.md)生成三个 supplicant 版本和控制工具 |
| 4. 配置设备 | 按[设备部署指南](device/README.md)创建私有凭据，先验证 2.4 GHz，再按需启用室内模式 |
| 5. 管理和测速 | 使用[PowerShell 工具](tools/README.md)查看状态、测速或配置独立以太网出口 |

仅准备评估源码时，可以在 Linux 上运行以下离线检查。它们不会连接板卡或刷写任何分区。

```sh
git clone https://github.com/rezhu001/Agice-5B.git
cd Agice-5B
bash tests/check.sh
```

仓库没有通用刷机镜像、Intel 固件、私有密码或手机端 APK。Android 投屏客户端需另行选择，参考链路使用 [scrcpy](https://github.com/Genymobile/scrcpy) 协议。组主默认地址为 `192.168.77.1`，只有在板端已安全配置并授权 ADB 时才可使用 TCP 5555。

## 参与开发

欢迎提交可复现的兼容性记录。请提供板型、内核版本、固件版本、工作频段、失败阶段和脱敏日志。请先阅读[贡献指南](CONTRIBUTING.md)和[安全说明](SECURITY.md)。

原创代码使用 [MIT License](LICENSE)。Linux 驱动补丁、Android 衍生代码和 hostap 代码保留各自许可，详见[第三方许可说明](NOTICE.md)。
