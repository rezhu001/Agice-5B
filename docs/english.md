# Agice-5B

Agice-5B turns a Radxa ROCK 5B running Android 12 into a Wi-Fi Direct Group Owner for a phone projection client. The prototype used the internal Intel AX210, a Xiaomi 14 and a separate Ethernet uplink. The phone joined from its ordinary Wi-Fi settings.

The project includes kernel and driver adaptations, a wpa_supplicant 2.11 patch, Android startup scripts, and optional PowerShell management tools. It grew out of a BMW E92 display project. Vehicle integration, a HUD, CarWith and CAN features remain outside the implemented feature set.

## Before building

- The tested 5 GHz path requires an authorized channel 36 access point during group creation. The service tries to disconnect afterwards. If the firmware loses the group, it can retry while retaining the association. Phone traffic stays on the group interface.
- The preferred mode is 802.11ax at 80 MHz. Fallbacks include 802.11ac and a 2.4 GHz group. The latter can start without an upstream access point.
- The 5 GHz implementation is specific to a confirmed indoor lab in mainland China. The indoor declaration is system-wide while held. Disable it before moving the unit outdoors or into a vehicle. Check local rules and hardware approval.
- This is experimental, privileged system software. Back up your own boot chain and verify independent recovery first. No universal image, credentials, proprietary firmware or projection app is included.
- The public scripts use explicit private configuration and additional checks. Prototype results do not establish a clean install on other boards.

## Navigation

Start with the [architecture](architecture.md), then read the [platform notes](../platform/README.md), [userspace build](../wireless/README.md), [device setup](../device/README.md) and [host tools](../tools/README.md). Detailed guides are in Chinese. Run `bash tests/check.sh` on Linux for offline checks.

See the [measurements](results.md), [security notes](../SECURITY.md) and [license map](../NOTICE.md). Original project code is MIT licensed. Upstream components retain their respective terms.
