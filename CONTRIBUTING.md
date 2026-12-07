# 参与开发

先说明目标与复现环境，再提交小范围改动。请沿用对应目录的许可并标注新增上游来源。涉及地区、信道、DFS、功率或室内声明的修改，应说明实际使用条件和拒绝路径。不要提交伪造地区或跳过设备校验的修改。

## Git 提交信息

标题使用 `type(scope): 简短中文说明`。`type` 和 `scope` 均使用小写英文，每条提交聚焦一项变更。

- 常用类型为 `feat`、`fix`、`docs`、`refactor`、`test`、`chore`、`build`、`ci`、`perf` 和 `revert`。仓库初始化和维护用 `chore`，仅修改文档用 `docs`。
- 范围按实际模块选择，例如 `device`、`wireless`、`platform`、`tools`、`ethernet`、`tests`、`docs`。仓库级改动使用 `repo`。
- 涉及硬件、投屏链路、网络配置、停止或回退行为的提交必须补充正文，说明变更内容、原因或影响、测试环境与结果。只完成离线检查时注明实机验证状态。
- 有关联的 GitHub Issue 时可在末尾写 `Refs: #编号`。完成该 Issue 并希望合入后关闭时使用 `Closes: #编号`。

```text
fix(device): 修复热点回退后的路由清理
test(wireless): 覆盖上游不可用时的回退顺序
docs(repo): 统一 Git 提交信息规范
```

正文较长时可用 `git commit -F <消息文件>` 保留段落和列表格式。

## 验证与问题复现

在 Linux 仓库根目录运行 `bash tests/check.sh`。有 PowerShell 7.3 或更新版本时，请额外运行 `pwsh -NoProfile -File tools/tests/smoke.ps1`。修改编译脚本后，请记录所用工具链、源码版本和实际构建结果。仅通过模拟测试的功能，请明确标注尚未上板。

硬件问题建议提供下列信息。

- 板型、系统版本、内核 release、无线模块与固件版本
- 是否有授权的同信道上游，以及是否在断开上游时发生错误
- 启动阶段、实际信道和频宽、是否完成 DHCP 和手机授权
- 可复现步骤、预期结果、实际结果和经过脱敏的最少日志

提交前检查 `git diff --cached`，遵守[安全说明](SECURITY.md)。请勿提交个人凭据、原始镜像、固件或大体积构建产物。
