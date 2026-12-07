# 平台代码来源与许可

仓库顶层 MIT 许可覆盖本目录的原创脚本、说明和独立实现，以下文件和第三方依赖分别适用原有许可。

- `kernel/api66-port.patch` 基于 Linux 5.15.180 的 `drivers/net/wireless/intel/iwlwifi`，由本项目修改以适配 Radxa 5.10.66 和记录信道状态。上游相关文件标为 GPL-2.0 OR BSD-3-Clause，此补丁采用 GPL-2.0-only。补丁应用后保留各文件原始版权声明，包括 Intel Corporation、Intel Mobile Communications GmbH、Intel Deutschland GmbH 等。见 [GPL v2](licenses/GPL-2.0.txt)。
- `wifi-hal/rk_wifi_ctrl.cpp` 和 `wifi-hal/include/hardware_legacy/rk_wifi.h` 来自 [Rockchip Android Wi-Fi HAL](https://gitlab.com/rockchip_android_s/platform/frameworks/opt/net/wifi/-/tree/efdaad44b01b2c235eb5083540a895281e225d11/libwifi_hal)。版权归 Android Open Source Project。前者增加 Intel 设备识别并调整日志和编译依赖，后者保留上游接口。上述文件适用 [Apache 2.0](licenses/Apache-2.0.txt)。
- `bluetooth/bt_vendor_lib.h` 是 Android 蓝牙厂商接口头，保留 Broadcom Corporation 的版权声明，适用 [Apache 2.0](licenses/Apache-2.0.txt)。
- Rockchip 内核、外部 Linux 源码、Android 工具链、其余 Android 头文件和 Intel 固件需要自行取得，使用和再分发时请查看各自许可证。这里未分发其完整源码、构建后的模块、设备固件或启动镜像。
