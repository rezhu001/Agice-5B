# 系统架构与恢复准备

## 为什么选择 Wi-Fi Direct

原型希望手机和中控之间的画面流量只经过一个无线链路。参考设备的 AX210 可以连接 5 GHz 网络，但普通热点模式受到内核、驱动和固件共同限制。增加可选的 cfg80211 功能之后，真正的 P2P Group Owner（组主）可以在符合条件时请求室内信道。即便内核接受请求，固件仍可能拒绝启动广播。

项目采用三层检查。

1. **平台**。针对当前 Radxa 内核配置和模块 ABI 构建。原版 5.10.66 和实验内核都显示相同版本号，必须核对实际配置。参见[平台说明](../platform/README.md)。
2. **无线进程**。用户态补丁检查真实 GO 类型、无线设备地区和工作频宽。它持有影响系统的室内声明套接字，地区或接口失效时终止会话。参见[构建说明](../wireless/README.md)。
3. **Android 服务**。init 启动监督脚本，脚本检查显式启用标志，再决定模式和回退顺序。组建立后启动 DHCP，并增加指向本地直连子网的策略路由。参见[部署步骤](../device/README.md)。

参考背景包括 [Linux Wireless 的 Intel 驱动文档](https://wireless.docs.kernel.org/en/latest/en/users/drivers/iwlwifi.html)、[Linux 5.10 频段准入源码](https://github.com/torvalds/linux/blob/v5.10/net/wireless/chan.c) 和[工信部关于相关频段无线电管理的通知](https://www.miit.gov.cn/jgsj/wgj/wjfb/art/2021/art_58b24430cb93476fb18a51fe7a350b61.html)。启用前请另行核对当前使用条件。项目不提供认证结论。

## 一次典型启动

```mermaid
sequenceDiagram
    participant A as Android init
    participant G as 组主服务
    participant R as 已授权接入点
    participant P as 手机
    A->>G: 系统启动完成，检查启用标志
    G->>R: 5 GHz 模式暂时关联信道 36
    G->>G: 建立组、校验频宽并提供 DHCP
    alt 独立运行成功
        G->>R: 断开关联
    else 断开导致组消失
        G->>R: 重试并保留关联
    end
    P->>G: 加入已保存的 Wi-Fi，获取地址
    G-->>P: 通过组接口传送画面
```

所有高频段尝试都失败且网卡仍可用时，服务会尝试 2.4 GHz。不支持 5 GHz 的系统可直接使用低频模式。手机是否自动选中无互联网的网络取决于手机系统、其他已保存网络和用户设置。投屏应用的自动启动需另行配置。

## 哪条路径承载哪些流量

| 接口 | 作用 | 核验方法 |
| --- | --- | --- |
| wlan0 | 建组所需的上游无线关联，可断开或保留。脚本不在它上面运行 DHCP 客户端 | `iw dev wlan0 link` |
| p2p-wlan0-0 | 手机直连，组主默认地址 192.168.77.1 | `iw dev p2p-wlan0-0 info` 和 `iw dev p2p-wlan0-0 station dump` |
| eth0 | 参考设备的互联网出口及管理通道 | `ip route get 223.5.5.5`，再用应用验证 DNS 和 HTTPS |

以太网既可连接路由器，也可连接已启用网络共享的电脑。若使用电脑共享，电脑必须持续联网。参考配置禁止 IPv4 转发。手机不能借此共享以太网。

## 改动启动链之前

先记录精确板型、固件版本、内核配置、模块版本、分区表、启动验证状态和可用的串口。用两种独立方式保留本机原始启动文件及校验值，其中一份放在板外。不要把备份放进 Git。确认不用 Android 或网络也能恢复，再考虑写入分区。

参考机的 UART 为 1500000、8N1。实测可中断 U-Boot，从 NVMe 的 ext4 文件系统读入内核、匹配的 ramdisk 和本机设备树，使用 booti 临时启动。设备树可能含序列号、随机种子和启动参数，切勿分发或跨板复用。内存地址、分区号、偏移、镜像格式和恢复命令都要以本机为准。

若只需要关闭热点，先执行设备端 disable。停用脚本不还原启动镜像。若已经替换 boot，重启仍使用替换后的内核。请按本机备份和厂商恢复流程处理。
