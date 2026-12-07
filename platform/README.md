# ROCK 5B 平台适配

目标为 Radxa ROCK 5B、Intel AX210 和 2022-11-03 的 Radxa Android 12 rkr10 userdebug 镜像。已测试的无线设备 PCI ID 为 `8086:2725`，蓝牙 USB ID 为 `8087:0032`。这些是硬件型号。平台脚本只在开发机生成文件，不会刷写设备。

| 目录 | 用途 |
|---|---|
| [kernel](kernel/) | 配置并构建 5.10.66 内核、两套 Intel 无线模块和可选蓝牙模块。包含离线 boot v2 校验及打包工具 |
| [wifi-hal](wifi-hal/) | 可选 Android 原生 Wi-Fi 适配库，用于先建立并保存上游网络配置 |
| [bluetooth](bluetooth/) | 可选 Android 蓝牙 H4 与内核 HCI 用户通道桥接库 |
| [licenses](licenses/) | 第三方许可全文，归属见 [NOTICE.md](NOTICE.md) |

若板上已有匹配内核和模块，可直接按仓库顶层说明部署用户态程序。自行编译时，先备份当前系统、验证独立恢复通道，并确认你能合法修改目标镜像。测试板原厂系统的 SELinux 为 permissive。这里没有调整 SELinux 或验证 enforcing 设备的策略。不要直接覆盖其他 Android 镜像的 HAL。

## 1. 准备内核和工具链

在 x86-64 Linux 使用干净的工作目录，路径不要含空格。参考 [Radxa 的 rkr10 清单](https://github.com/radxa/manifests/blob/311e7a1f4818a9cd8e5f47bc7fb20410c447558d/Android12_Radxa_rk10.xml)。取得 [Rockchip 内核](https://gitlab.com/rockchip_android_s/rk/kernel/-/tree/ec5301f81c970d5ac07912e38e649f6081eb7873) 的指定提交并解包。编译器使用 Android Clang `r416183b`、版本 12.0.5、build 7284624，取自匹配 Android 源码的 `prebuilts/clang/host/linux-x86`。还需 make、AArch64 交叉 binutils、flex、bison、bc、Perl、Python 3、libelf、OpenSSL 开发包、patch、tar 和 xz。

从相同版本板卡取得未修改的内核配置。在 Linux 主机连接好目标 ADB 后执行 `adb exec-out cat /proc/config.gz > stock.config.gz` 和 `gzip -dc stock.config.gz > stock.config`。用绝对路径设置以下变量。在仓库的 `platform` 目录运行命令。

```bash
export KERNEL_SRC=/path/to/radxa-kernel
export CLANG_DIR=/path/to/clang-r416183b
export STOCK_CONFIG=/path/to/stock.config
export WORK=/path/to/new-build
export JOBS=8
bash kernel/build.sh kernel
```

脚本基于板端配置打开 `CFG80211_CERTIFICATION_ONUS` 与 `CFG80211_REG_RELAX_NO_IR`，由内核和固件在满足条件时决定真实 P2P-GO 能否建组。部署者需确保实际地区、使用场所和设备符合要求。保持 DFS、功率、设备区域与信道准入检查。用 `diff -u "$STOCK_CONFIG" "$WORK/build/.config"` 检查最终差异。确认内核 release 为 5.10.66，检查 `Module.symvers` 和目标模块的符号版本。只运行 modules_prepare 无法生成完整的符号版本表。

新脚本使用统一的输出目录编译。原实机的外部模块使用同版本原配置构建的符号表，后续在仅变更上述配置的实验内核中动态加载。自行构建后仍需核对 ABI。脚本为每个目标新建输出子目录，重复构建请使用独立工作目录。

## 2. 无线模块和固件

先让系统在常规启动时识别 AX210 并生成 wlan0，再接入热点服务。若厂商镜像没有自动加载匹配模块，可参考[基础 init 片段](kernel/rock5b-ax210.rc.example)核对本机固件路径和加载顺序。片段没有打开网络 ADB，也不配置以太网。已有相同服务时不要重复加载。

```bash
bash kernel/build.sh wifi59
export LINUX_TAR=/path/to/linux-5.15.180.tar.xz
bash kernel/build.sh wifi66
```

- `wifi59` 使用匹配 Radxa 树中的 Intel 驱动，生成基础模块。实机在启动早期已有 `iwlwifi.ko`、`mvm/iwlmvm.ko` 与 `iwlwifi-ty-a0-gf-a0-59.ucode`，按此顺序加载两个模块，固件放在 `/vendor/etc/firmware`。若系统已经提供兼容驱动，不要重复加载。启动服务依赖已有的 wlan0。
- `wifi66` 校验 [Linux 5.15.180 压缩包](https://cdn.kernel.org/pub/linux/kernel/v5.x/linux-5.15.180.tar.xz)，提取 Intel 驱动并应用 [兼容补丁](kernel/api66-port.patch)。它适配旧版 mac80211、cfg80211 与 RTNL 接口，含 TWT、测距、断线处理、密钥统计等差异，并记录低频段区域标志。不要据此推定全部 5.15 功能可用。
- 从 `$WORK/wifi66` 将 `iwlwifi.ko` 和 `mvm/iwlmvm.ko` 以文件名平放到设备服务目录的 `api66/`。可以先用同一工具链的 `llvm-strip --strip-debug` 处理本地副本，再核对最终文件。另行取得下表中的固件，按各自许可使用。核对解压后的原始字节。

| 文件 | 来源 | SHA-256 |
|---|---|---|
| iwlwifi-ty-a0-gf-a0-66.ucode | Ubuntu linux-firmware 的 Intel Wi-Fi 文件 | `cc3e18861bbba5f9683f4b923b5aa6b2e2b54ca53915168acdd9059f1ca1ab71` |
| iwlwifi-ty-a0-gf-a0.pnvm | [linux-firmware 20220310](https://kernel.googlesource.com/pub/scm/linux/kernel/git/firmware/linux-firmware/+/refs/tags/20220310/iwlwifi-ty-a0-gf-a0.pnvm) | `e12786255afc2662570c1513ba07f652f5dda283abc5db4f83a60ddebc6298e2` |

模块切换会改变全局固件查找目录。按设备脚本要求提供 `api66/intel/`，实机使用指向现有 `/vendor/etc/firmware/intel` 的链接，避免蓝牙再次上传固件时找不到文件。最后按顶层部署文档核验本机模块与固件。

## 3. 离线构建 boot 候选文件

[kernel/boot_v2.py](kernel/boot_v2.py) 只接受已验证型号的原始 40 MiB boot 分区普通文件，拒绝其他原始哈希、布局和内核长度。输入文件由使用者自行从匹配系统备份。输出文件必须尚不存在。

```bash
python3 kernel/boot_v2.py original.img candidate.img --build-from-image "$WORK/build/arch/arm64/boot/Image"
python3 kernel/boot_v2.py original.img candidate.img
```

工具核对 Android v2 ID、ARM64 头、实验构建标记和其他载荷。若校验失败，停止并核对源镜像、工具链、配置和签名要求。不要把候选文件作为整盘镜像写入 SSD。本仓库没有提供通用刷机程序，其他板卡的布局和恢复方式可能不同。

## 4. 可选的 Android Wi-Fi HAL

设置 `ANDROID_NDK_HOME` 指向 Android NDK 25.1.8937393。使用 [匹配的 libhardware_legacy](https://gitlab.com/rockchip_android_s/platform/hardware/libhardware_legacy/-/tree/2cf8cd39787a1135ef28f5c0ecc5ce1865297af5/include/hardware_legacy) 头文件。实际使用的 `wifi_hal.h` 的 SHA-256 为 `4732b779109fc796629303393321f9ac3c927f1eb879638d570eb9cd1a764213`，需要同目录的依赖头文件。

```bash
export WIFI_LEGACY_INCLUDE=/path/to/libhardware_legacy/include
bash wifi-hal/build.sh
```

输出为 `wifi-hal/librkwifi-ctrl.so`。基础版添加 AX210 识别、接口和能力回调，扫描与认证继续由 Android 服务负责。在匹配的 Rockchip 栈中，实机为原有 wpa_config.txt 追加以下设备段，并保留其他内容。HAL 替换前需备份原件、核对路径、ABI、权限与 SELinux 标签。

```ini
[AX210]
/vendor/bin/hw/wpa_supplicant
-O/data/vendor/wifi/wpa/sockets
-g@android:wpa_wlan0
```

可在单独副本运行 `COUNTRY_CALLBACK=1 bash wifi-hal/build.sh` 启用实验区域回调。它提交 Android 的真实区域提示，检查全局与网卡区域是否一致。独立验证工具为 `country-check /absolute/path/to/librkwifi-ctrl.so CC`，其中 CC 必须符合设备实际所在地。即使验证失败，全局提示也可能发生变化。这个变体只经过独立回调测试，未验证整套 Android 服务的时序。热点服务本身不要求替换此回调。

## 5. 可选的蓝牙适配

```bash
export LINUX_511=/path/to/linux-5.11
bash kernel/build.sh bluetooth
bash bluetooth/build.sh
```

取 [Linux v5.11 蓝牙驱动](https://github.com/torvalds/linux/tree/v5.11/drivers/bluetooth) 和相同 Radxa 源码中的两个辅助头文件。脚本先核对五个文件的哈希，再生成 `btintel.ko`、`btusb.ko`。Android 用户态库 `bluetooth/libbt-vendor.so` 将 H4 字节流桥接到 HCI 用户通道，并按控制器回执串行提交命令。实机在 `/vendor/lib64` 使用此库。参考 [init 片段](bluetooth/rock5b-ax210-bluetooth.rc) 核对模块位置与加载顺序。

测试使用 Ubuntu 的 `linux-firmware-intel-wireless` 包 `20240318.git3b128b60-0ubuntu3.1` 中的 `intel/ibt-0041-0041.sfi` 和同名 `.ddc`。确认文件适合实际控制器。通过 `dumpsys bluetooth_manager`、设置中的开关和配对扫描验证。未测试所有音频协议与长期休眠恢复。
