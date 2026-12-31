# WinUpdateLock

> **Windows Update only when you ask.**
> 让 Windows 更新只在你点击的时候发生：默认永久锁定，想更新时一键解锁，更新完自动再锁。

WinUpdateLock 是一个用于 Windows 11 的更新控制器：

- **默认永久锁死** Windows 自动更新，重启后也不会自己恢复；
- 你**主动**选择“我要更新”时，临时解锁 Windows 更新，列出可用更新让你挑选，安装完成后**自动重新上锁**；
- 再次上锁前会动态备份原始状态，随时可以还原。

当前版本：**v0.1.0**（命令行菜单；GUI 在计划中）。实测环境：Windows 11 25H2 家庭中文版。

## 特性

- **硬锁**：禁用 wuauserv / UsoSvc / WaaSMedicSvc，禁用 UpdateOrchestrator / WindowsUpdate 更新任务，设置 Windows Update 策略，并通过服务注册表键的 ACL 阻止 SYSTEM 把服务改回“按需启动”
- **无后台常驻服务**：锁是系统配置层面的，不依赖开机自启的守护进程
- **动态备份与恢复**：首次上锁前自动记录服务启动类型、更新任务状态、策略值和三个服务键的 DACL，解锁时按备份还原
- **我要更新**：临时解锁 → 查询 Windows 更新 → 选择更新（功能升级默认隐藏）→ 下载、安装 → 自动重新上锁
- **状态查看与日志**：显示服务、任务、策略、ACL 和备份状态；日志写入 ProgramData
- **可回滚**：全部通过 Windows 自带机制（服务、计划任务、策略、注册表权限）实现，没有内核驱动

## 快速开始

1. 克隆或下载本仓库（建议下载 Release 压缩包，三个脚本必须放在同一个目录）：

        git clone https://github.com/xiyan1314/win-update-lock.git

2. 双击 **UpdateLock.cmd**（会请求管理员权限），或右键以管理员身份运行。菜单提供：
   - 1 = 锁定 Windows 更新（默认）
   - 2 = 我要更新…（解锁 → 选择更新 → 安装 → 自动再锁）
   - 3 = 永久解锁（恢复系统默认更新）
   - 4 = 查看状态
   - 5 = 帮助
3. 建议先选 1 上锁；第一次上锁会自动备份当前状态。

也可以从命令行运行（管理员 PowerShell）：

    powershell -NoProfile -ExecutionPolicy Bypass -File .\UpdateLock.ps1 -Action lock
    powershell -NoProfile -ExecutionPolicy Bypass -File .\UpdateLock.ps1 -Action status
    powershell -NoProfile -ExecutionPolicy Bypass -File .\UpdateLock.ps1 -Action update
    powershell -NoProfile -ExecutionPolicy Bypass -File .\UpdateLock.ps1 -Action unlock

### 更新流程参数

- -DryRun：只查询并列出可用更新，不下载、不安装（结束时仍会重新上锁）
- -IncludeFeatureUpdates：显示 Windows 大版本升级（例如 26H2），默认隐藏
- -NoPause：执行完命令后不等待按回车（适合脚本调用）

## “上锁”做了什么

| 对象 | 操作 |
|---|---|
| wuauserv（Windows 更新） | 停止，启动类型 Disabled，注册表 Start=4 |
| UsoSvc（更新 Orchestrator） | 停止，启动类型 Disabled，注册表 Start=4 |
| WaaSMedicSvc（更新医疗/自修复服务） | 停止，注册表 Start=4，SCM 标记 Disabled |
| UpdateOrchestrator / WindowsUpdate 计划任务 | 全部禁用（通过 SYSTEM 身份的临时任务执行，因为管理员会被拒绝） |
| Windows Update 策略 | DisableWindowsUpdateAccess=1，SetDisableUXWUAccess=1，NoAutoUpdate=1 |
| 服务注册表键 ACL | Owner=Administrators；对 SYSTEM 拒绝 SetValue / CreateSubKey / Delete / ChangePermissions / TakeOwnership；Administrators 仍保留完全控制 |

效果：设置里的 Windows 更新页面检查会报错，Windows Update COM 搜索失败，重启后依然保持锁定。

## “解锁”恢复什么

- 按 backup.json 还原三个服务的启动类型、更新任务状态、策略值和三个服务键的 DACL；
- 清除 Windows 的“暂停更新”设置，让更新功能真正可用；
- 如果备份缺失（例如这台机器之前被其他工具锁过），会按 Windows 默认值恢复并输出警告；
- 服务键 Owner 在解锁后保持 Administrators（Windows 不允许普通管理员把它改回 SYSTEM），但 SYSTEM 写权限已经恢复，不影响正常更新。

## 备份、日志与卸载

- 备份：C:\ProgramData\WinUpdateLock\backup.json
- 日志：C:\ProgramData\WinUpdateLock\update-lock.log
- 工具不安装服务、不写注册表自启动；删除程序文件即可卸载（建议先执行“永久解锁”）

## 风险与限制

- **长期不安装安全补丁有真实安全风险。** 这个工具的前提是你知道自己在做什么；请按需更新。
- 这是非微软支持的系统配置方式；Windows 大版本升级、修复安装或某些系统修复可能重置锁定，升级后请重新检查状态并按需再锁。
- 某些 OEM 驱动/固件安装器会临时修改 Windows 更新服务，锁定状态下它们可能记录错误或部分失败；装 OEM 驱动前建议先解锁。
- 不同 Windows 版本的更新服务/任务名称可能变化；v0.1 仅在一台 Windows 11 25H2 家庭版上实测过（见 docs/TESTING.md），其他版本欢迎反馈。
- 本项目只处理 Windows 更新，不涉及激活、绕过许可或破坏 Defender。

## 文件

- UpdateLock.ps1：主程序（Windows PowerShell 5.1+）
- SystemTaskAction.ps1：以 SYSTEM 身份启用/禁用受保护更新任务的辅助脚本
- UpdateLock.cmd：双击启动器
- docs/TESTING.md：v0.1 实测记录

三个脚本必须放在同一目录。

## 路线图

- [ ] GUI + 托盘图标
- [ ] 更新窗口期间保持“自动更新关闭”，只安装用户勾选的更新
- [ ] 只装安全更新预设 / 更新完成后自动重启选项
- [ ] 计划提醒与锁状态自检
- [ ] 代码签名发布、多语言（English）

## License

MIT。见 LICENSE。

---

**English summary**: WinUpdateLock hard-locks Windows Update by default (services, scheduled tasks, policies and registry ACLs), survives reboots, and lets you explicitly unlock, pick updates, install them, and automatically re-lock. Requires Windows PowerShell 5.1+ and administrator rights. Use at your own risk; updates are security-critical.
