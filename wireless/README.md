# 构建 Wi-Fi Direct 用户态程序

目标是 Android 12 上的 ARM64 独立进程。开发机使用 Ubuntu 24.04 x86_64、Android NDK 25.1.8937393 的 clang/LLD，以及 Ubuntu Noble ARM64 的静态库。此处采用 Linux GNU 用户态 ABI，程序直接和内核通信。请勿覆盖 Android 系统的 wpa_supplicant。

## 从仓库根目录构建

先安装 NDK 并确保源码和构建目录路径不含空格。以下命令在 Ubuntu 执行。

```sh
sudo apt install build-essential curl patch file python3 gpgv ubuntu-keyring dpkg xz-utils
export ANDROID_NDK_HOME="$HOME/Android/Sdk/ndk/25.1.8937393"
bash wireless/sysroot.sh
bash wireless/build.sh
```

第一个脚本用 Ubuntu 签名和 SHA-256 验证软件包索引及每个依赖。第二个脚本验证 [wpa_supplicant 2.11 源码](https://w1.fi/releases/wpa_supplicant-2.11.tar.gz) 的 SHA-256，分别解包编译。默认目录为 `build/wireless`，可设置 `BUILD_DIR`。已有匹配工具链的用户可通过 `ARM64_SYSROOT` 指定现有依赖目录并跳过第一个脚本。完整缓存 InRelease、Packages.xz、debs 和源码包后可用 `OFFLINE=1 bash wireless/sysroot.sh` 校验并重建依赖。

| build/wireless/bin 下的文件 | 用途 |
|---|---|
| cli | 本地控制套接字客户端 |
| supp-stock | 未打补丁的 2.11，用于 2.4 GHz 备用组 |
| supp | 打补丁的 802.11ac 组主 |
| supp-he | 在相同补丁上额外启用 802.11ax |

在参考构建环境中，公开脚本生成的四个文件均与实机使用的二进制 SHA-256 一致。工具链和依赖版本变化可能改变哈希。打包分发静态链接的二进制前，需另外核对 OpenSSL、libnl、glibc 等依赖的再分发要求。

## 补丁的适用范围

[用户态补丁](indoor.patch) 让专用建组程序考虑满足条件的室内 P2P-GO 候选信道。它先检查临时 GO、无线地区和内核信道准入，再校验真正的组主接口与频宽。内核和 AX210 固件仍可拒绝请求。补丁保留雷达及禁用信道检查，限制在 36、40、44、48，默认部署仅请求主信道 36、80 MHz。

程序仅在明确的中国大陆室内配置下声明室内环境。声明随套接字存活，影响整个系统。不要用于车内、室外或其他监管地区。若环境不匹配，请停用室内模式。相关背景可查阅 [Linux cfg80211 信道检查](https://github.com/torvalds/linux/blob/v5.10/net/wireless/chan.c)、[Intel 无线驱动](https://github.com/torvalds/linux/blob/v5.15/drivers/net/wireless/intel/iwlwifi/iwl-nvm-parse.c) 和 [上游许可证](LICENSE.hostap)。

设备端接入和私有配置见 [device](../device/README.md)。
