# 测试记录

## v0.6.0（2026-12-31）

| 编号 | 测试 | 结果 |
|---|---|---|
| T30 | GUI 键盘快捷键 | 用真实按键注入：F1 打开快捷键帮助窗口；Ctrl+L 打开锁定确认窗口（点击“否”取消）；Ctrl+Shift+U 触发检查软件更新并显示“当前已是最新版本 v0.6.0”。Ctrl+E、Ctrl+U、F5 未逐一注入 |
| T31 | CLI 自身软件更新 | 隔离副本版本改为 0.4.1；checkupdate 报告发现 v0.5.0；updateapp 下载 GitHub 标签 v0.5.0、备份旧文件、覆盖并校验成功；副本版本变为 0.5.0；主仓库仍为 0.6.0 |
| T32 | GUI 自身软件更新 | 隔离副本版本 0.4.1；主窗口按 Ctrl+Shift+U 弹出“发现新版本 v0.5.0”确认框；点击“是”完成下载/安装并显示“已更新到 v0.5.0”；副本版本变为 0.5.0 |
| T33 | 卸载脚本隔离测试 | 隔离副本、隔离数据目录、临时桌面快捷方式、两个测试计划任务；带 -SkipWindowsUpdateRestore 和 -DataPath 运行后：计划任务删除、临时快捷方式删除、真实快捷方式保留、测试数据目录删除、程序目录在进程退出后删除；主 ProgramData 备份哈希不变；系统保持 Locked |
| T34 | 最终状态 | 机器仍为 Locked，三个服务 Stopped+Disabled，13 个更新任务禁用；无 WinUpdateLock 计划任务、无 GUI 进程、无更新模式标记 |
| T35 | 发布后自更新到最新标签 | 远端最新标签为 v0.6.0；隔离副本（版本 0.5.0、删除了 Uninstall 文件）运行 updateapp：下载 v0.6.0 标签包、备份、校验并覆盖成功；版本变为 0.6.0，并新增 Uninstall.cmd / Uninstall.ps1；主目录未受影响、仍为 0.6.0 |

### 过程记录与注意事项

- 第一次卸载隔离测试时，测试参数名 -DataDir 与 Core 的 $script:DataDir 同名，参数被覆盖，卸载脚本误删了真实的 C:\ProgramData\WinUpdateLock（其中包括备份和日志）；随后通过“永久解锁（按默认值恢复）→重新锁定”重建了备份。隔离测试参数已改名为 -DataPath，并重新测试通过。重建后的备份 CreatedAt 为 2026-12-31T19:21:28.0141265+08:00；系统始终处于锁定状态。
- T31/T32 测试时远端最新标签是 v0.5.0；v0.6.0 发布后已补充 T35 验证（升级到 v0.6.0 并添加卸载文件）。
- 卸载脚本的 Windows 更新恢复步骤（Invoke-Unlock）在隔离测试中被跳过；Invoke-Unlock 的逻辑已在更早的测试中验证。GUI 的卸载入口没有在真实安装上运行（会删除程序本身）。
- 软件更新没有发布签名校验；自更新会覆盖本地程序文件（.git 保留）。

## v0.5.0（2026-12-31）

### 问题（开发中修复）

- 第一次实现更新模式时，在启动 UsoSvc/wuauserv 之前禁用更新任务；服务启动后 Windows 又重新启用了 2 个更新任务
- 修复：先启动更新服务，再禁用所有已启用的更新任务；修复后验证 10 秒后和 COM 查询后仍保持 0/13 启用

### 测试项

| 编号 | 测试 | 结果 |
|---|---|---|
| T26 | 更新模式核心行为 | 从 Locked 进入更新模式：三个服务启动类型恢复、ACL 拒绝移除、标记存在；DisableWindowsUpdateAccess/SetDisableUXWUAccess 移除，NoAutoUpdate=1；13 个更新任务全部禁用（启动服务后仍为 0/13）；COM 查询成功（剩 2 个更新：Realtek Extension、Lenovo Ltd Firmware）；随后重新锁定，备份 SHA256 不变，标记移除，最终 Locked |
| T27 | CLI -Action update -DryRun（更新模式） | 查询并自动上锁完成，退出码 0；更新任务全部禁用；备份哈希不变；无更新模式标记、无守护任务；最终 Locked |
| T28 | GUI 更新查询 + 取消（更新模式） | 选择窗口约 32 秒出现；此时更新模式标记存在、13 个更新任务全部禁用、超时守护任务存在；点击取消并上锁约 50 秒后回到 Locked；备份哈希不变、标记移除、守护任务移除 |
| T29 | 更新模式下 1 分钟超时守护 | 进入更新模式并注册 1 分钟守护后结束进程；约 1 分钟后自动锁定；备份哈希不变；守护任务移除；锁定完成后标记移除；最终 Locked |

补充说明：

- Enter-UpdateMode 从正常 Unlocked 状态启动时，会先保存一份新的正常状态备份；从 Locked 状态启动时保留已有备份
- 更新模式仍以 Get-OverallState = Unlocked 对外显示，因为服务/ACL 已临时放开；自动更新由任务禁用和 NoAutoUpdate=1 保证关闭

### v0.5.0 测试未覆盖

- 尚未在新的更新模式下实际安装非 Defender 更新；Defender 定义更新安装是在 v0.4.1 的完整解锁流程中验证的
- 真实鼠标勾选更新列表的交互未人工点过（v0.4.1 通过临时自动选择开关验证）
- 从非管理员会话重复启动时的 UAC 流程未测试

## v0.4.1（2026-12-31）

验证“GUI 实际安装更新”时发现并修复了一个阻止安装的 bug。

### 问题（v0.4.0）

- GUI 选择更新时，如果**只勾选第一项**（索引 0），旧判断 if (-not $indices -or @($indices).Count -eq 0) 会把 @(0) 当成 false，错误进入“取消并上锁”分支，不启动安装任务
- 第一次验证 Defender 定义更新安装时，日志显示已选中更新但随即开始锁定，未安装任何更新；机器被正确锁回，无损坏

### 修复（v0.4.1）

- 改为：
  - 先处理 null：if ($null -eq $indices) { $indices = @() }
  - 再包成数组并进行 Count 判断：$indices = @($indices); if ($indices.Count -eq 0) { ... }
- 重新验证后安装成功，见 T25

| 编号 | 测试 | 结果 |
|---|---|---|
| T25 | GUI 实际下载并安装 Defender 定义更新 KB2267602（版本 1.469.52.0） | 使用临时自检开关在 GUI 中自动选择第 1 项更新（跳过人工勾选窗口）；GUI 后台任务实际调用 Windows Update COM；下载=成功，安装=成功，RebootRequired=False；安装后自动重新上锁，守护任务移除；Windows Defender 签名版本更新为 1.469.52.0；最终 WU 状态 Locked，无残留任务或 GUI 进程 |

验证方法说明：临时自检开关 WINUPDATELOCK_SELFTEST_DEFENDER 只用于本次测试，让 GUI 自动选中 Defender 更新，不修改 Windows Update 的安装逻辑；测试后已从发布代码移除。真实鼠标勾选更新操作本身未人工点过。

## v0.4.0（2026-12-31）

| 编号 | 测试 | 结果 |
|---|---|---|
| T19 | 核心超时守护（1 分钟测试值） | 解锁后注册 WinUpdateLock-AutoRelock（SYSTEM 一次性任务），到期自动执行；最终 WU 为 Locked；守护任务自动移除 |
| T20 | GUI 更新查询 + 强制结束后的自动上锁 | 以 WINUPDATELOCK_UPDATE_TIMEOUT_MINUTES=1 启动 GUI；点击“我要更新…”后选择窗口出现；查看守护任务已创建且约为 1 分钟后；强制结束 GUI 进程；约 40 秒后 Windows 更新被自动锁上，守护任务移除 |
| T21 | 单实例 | 第一个 GUI 最小化到托盘后启动第二个；第二个进程退出，第一个窗口恢复可见；只存在一个 GUI 窗口（新的窗口句柄、IsWindowVisible=True） |
| T22 | GUI 按钮函数路径 | 重构后“永久解锁”“锁定更新”按钮仍能正常执行；最终锁定，未残留守护任务 |
| T23 | CLI -Action update -DryRun（含守护任务注册/清理） | 列出 3 个更新、隐藏 1 个功能更新，自动重新上锁；退出码 0；无残留 WinUpdateLock 计划任务；状态 Locked |
| T24 | 托盘菜单项点击（临时测试开关，跳过确认框） | 程序化触发“永久解锁”菜单项的 Click（PerformClick）后进入 Unlocked；随后触发“锁定更新”菜单项的 Click 后回到 Locked；测试结果文件 OK；最终 Locked，无守护任务 |

说明：T20 使用环境变量把超时缩短到 1 分钟以验证机制；默认值仍是 30/120 分钟。T24 的临时测试开关未包含在发布版中；测试后已移除并重新通过 Parser 与 -SmokeTest。

### v0.4.0 复核结果（2026-12-31 18:42）

- 托盘菜单的“永久解锁”和“锁定更新”两个菜单项已通过程序化点击验证；解锁/锁定任务正常执行并回到 Locked
- 复核后机器保持 Locked；没有残留守护任务或 GUI 进程
- 真实鼠标右键点击托盘图标未验证：Windows 11 任务栏通知区没有通过 UI Automation 暴露托盘图标

### v0.4.0 测试未覆盖

- 托盘右键菜单的**菜单项点击**已通过程序化 PerformClick 验证（见 T24）；未做真实的鼠标右键点击。
- 从非管理员会话重复启动时的 UAC 流程未测试。
- 超时后选择窗口不会自动关闭；超时后点击“安装选中项”会重新解锁并安装（逻辑上支持，但未实际点击验证）。
- 实际下载并安装的完整 GUI 流程仍未测试（T23 只查询，不安装）。
- 守护任务依赖仓库路径的情况未做移动测试。

## v0.3.0（2026-12-31）

| 编号 | 测试 | 结果 |
|---|---|---|
| T14 | 语法检查（Core / GUI / CLI / helper） | 全部通过 |
| T15 | 自定义图标与托盘初始化 | GUI 正常启动并显示 v0.3.0，标题栏使用蓝色锁图标；NotifyIcon 初始化无异常；截图已更新为 docs/screenshot-gui.png |
| T16 | 最小化到托盘 | 对主窗口发送最小化后，窗口隐藏（IsWindowVisible=False），进程继续运行；恢复路径为双击托盘图标（Show-MainWindow） |
| T17 | 启动器 | 通过 cmd.exe 调用 UpdateLock.GUI.cmd 可正常打开 GUI；桌面快捷方式目标指向 UpdateLock.GUI.cmd，图标已改为 assets/win-updatelock.ico |
| T18 | 最终状态 | 机器仍处于 Locked：三个服务 Stopped+Disabled，13 个更新任务禁用，策略=1；无残留 WinUpdateLock 临时计划任务 |

### v0.3.0 测试未覆盖 / 已知问题

- 托盘图标的**双击恢复**和**右键菜单**由标准 WinForms NotifyIcon 事件实现，但本次没有自动化点击托盘图标（只验证了窗口隐藏、进程存活和图标初始化）。
- 托盘菜单没有实现“锁定/解锁”快捷操作，只提供状态显示、打开窗口和退出。
- 关闭窗口(X)会退出程序；程序不常驻后台；最小化才会进入托盘。
- 单实例尚未实现：如果启动第二个 GUI，会出现第二个托盘图标。
- GUI 内实际下载/安装路径仍未测试（与 v0.2 相同）。

## v0.2.0（2026-12-31）

环境同上（Windows 11 25H2 家庭中文版，Build 26200.10251，Windows PowerShell 5.1，管理员权限）。

| 编号 | 测试 | 结果 |
|---|---|---|
| T7 | 语法检查：UpdateLock.Core.ps1、UpdateLock.GUI.ps1、UpdateLock.ps1、SystemTaskAction.ps1 | 全部通过 Parser 检查 |
| T8 | GUI 启动（powershell.exe -STA） | WinForms 窗口正常显示，标题 WinUpdateLock；状态卡片显示“已锁定”，日志、版本号、GitHub 链接正常；首张截图见 docs/screenshot-gui.png |
| T9 | GUI 后台解锁（点击“永久解锁”→ 确认） | 界面不冻结；后台任务约 22 秒后完成，界面状态变为“未锁定”，出现“锁定更新”按钮；Windows 更新服务恢复运行；日志记录解锁 |
| T10 | GUI 后台锁定（点击“锁定更新”→ 确认） | 后台任务约 36 秒后完成，界面状态回到“已锁定”，wuauserv/UsoSvc/WaaSMedicSvc 均为 Stopped+Disabled；无残留临时任务 |
| T11 | GUI“我要更新”查询 + 取消（点击“我要更新…”→ 选择窗口出现 → 点击“取消并上锁”） | 选择窗口约 34 秒后出现，显示已隐藏 1 个功能更新/大版本升级，以及全选/清空/安装选中项/取消并上锁按钮；取消后约 34 秒自动重新上锁，界面状态回到“已锁定” |
| T12 | GUI 关闭正常 | 点击“退出”后进程正常结束；最终机器状态为 Locked |
| T13 | CLI 辅助命令/帮助 | 重构后 -Action status、-Action help、-Action lock 正常；帮助文本包含 GUI 启动方式 |

说明：T9–T11 的按钮点击通过 Win32 PostMessage 自动完成（包括确认对话框），属于自动化 UI 测试；测试结束时机器保持锁定。

### v0.2.0 测试未覆盖

- GUI 中“安装选中项”后的实际下载、安装完整路径没有执行（只验证到选择窗口和取消/上锁）；CLI 的 -DryRun 已在 v0.1 验证。
- 托盘图标未实现，因此未测试。
- 未测试强制结束 GUI 后的自动恢复/超时上锁（当前版本没有这个保护）。
- 未测试“我要更新”后真正安装需要在重启时暂存的更新；模式与 v0.1 相同，v0.1 曾验证过 COM 安装路径（见下）。

## v0.1.0（2026-12-31）

测试日期：2026-12-31  
环境：Windows 11 25H2 家庭中文版（Build 26200.10251），Windows PowerShell 5.1，管理员权限  
说明：测试在一台日常使用机器上进行，期间用“旧版切换脚本”把机器解锁后测试新版动态备份流程；测试结束后机器保持锁定状态。

## 测试项

| 编号 | 测试 | 结果 |
|---|---|---|
| T1 | PowerShell Parser 语法检查（UpdateLock.ps1、SystemTaskAction.ps1） | 通过，无解析错误 |
| T2 | 只读状态查询（-Action status） | 正确识别 Locked；显示三个服务、ACL、13 个任务、策略、备份状态 |
| T3 | 动态备份 + 上锁 | 首次上锁前生成 backup.json：3 个服务启动值与运行状态、3 个服务键 DACL、13 个任务状态、3 条策略原值。上锁后三服务 Stopped+Disabled、13 个任务禁用、策略=1、ACL 含 SYSTEM 拒绝规则 |
| T4 | 解锁 | 服务启动值/运行状态恢复为备份值（wuauserv Manual、UsoSvc Automatic、WaaSMedicSvc Manual）；任务恢复为备份状态；策略删除；ACL 拒绝移除；状态显示 Unlocked |
| T5 | 再次上锁 | 再次进入 Locked；备份被刷新为解锁态快照 |
| T6 | 我要更新（-Action update -DryRun） | 自动解锁 → 查询 Windows 更新 → 隐藏 1 个功能更新（26H2）→ 列出 3 个可用更新（Defender 定义、Realtek Extension、Lenovo Ltd Firmware）→ 不下载不安装 → 自动重新上锁；最终状态 Locked |

## 已知现象（非失败）

- WaaSMedicSvc 是受保护服务，SCM 的 Set-Service 会拒绝；程序通过注册表 Start=4 写入，状态显示 Disabled，功能正常。解锁时同理。
- StartOobeAppsScanAfterUpdate 任务在恢复时可能报“系统找不到指定的文件”；该任务状态仍按备份恢复，不影响 Windows 更新手动查询/安装。
- 解锁会清除 Windows 的“暂停更新”设置，这是为了让用户主动更新时不会被旧暂停状态挡住。
- 服务键 Owner 在解锁后保持 Administrators（管理员无法通过普通 API 把 Owner 改回 SYSTEM），但 SYSTEM 的 DACL 已恢复，不影响正常更新。
- 解锁/上锁时 Windows 服务停止较慢（UsoSvc 可能等待若干秒），属正常。

## 未测试 / 后续

- 没有通过 GUI（v0.1 尚未提供）。
- 没有在 v0.1 中实际执行“下载+安装”完整流程（仅 DryRun；下载/安装调用的同一套 Windows Update COM API 已在早前的手动测试中验证过）。
- v0.2.0 中 GUI 的安装流程也只验证到选择窗口（见上）。
- 没有在 v0.1 中再做一次“上锁 → 重启 → 状态”测试；上锁机制与早前经过重启验证的版本一致。
- 其他 Windows 版本（Windows 10、24H2、专业版/企业版、英文版）未测试。
