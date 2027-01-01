# 真实管理员 VM 验收记录（v0.12.1 / v0.12.2） / Real administrator VM acceptance

日期：2027-01-01

## v0.12.2 首次使用闭环验收 / First-run onboarding acceptance

环境：同一台 VMware 17.6.3 临时 VM（Windows 11 Pro 26H2 build 26300.9457 en-US，BIOS/MBR，Windows 在 D:，UAC 默认开启）；每轮重置 `clean-tools` 快照。界面语言为 en-US，所以首次设置/摘要/跳过窗口为英文；855/855 英文资源覆盖通过。UAC 为真实提示，由主机键盘输入（Left+Enter）在 VMware 窗口批准；首次设置、摘要、跳过提示为真实 WinForms 窗口，由 VM 内高完整性 UI 自动化点击（不是产品桩，也不是人工点击）；T155 另用 VM 内输入验证 Enter 键盘路径。启动入口为友好入口 `1-一键安装并启动.cmd`（run-firstrun 记录 LAUNCHING_FRIENDLY_ENTRY）。T150-T152 使用 47-file 中间构建；T154/T155 使用最终 63-file 构建（SHA-256 E712816FBC91FFFEC51595A548A59EA045C5FD406C42A17875875B64E59465AB）；docs/screenshot-vm-firstrun-setup.png / -done.png 为最终构建截图。

- **T150 默认首次设置（全选，真实 VM，47-file 中间构建）**：真实 UAC 后部署到 `D:\Program Files\WinUpdateLock`；运行时 GUI 弹出首次设置窗口，三项默认已勾选（`docs/screenshot-vm-firstrun-setup.png`）；点击 Get started 后后台依次创建当前用户桌面快捷方式、启用登录启动、锁定 Windows 更新；完成后弹出摘要（`docs/screenshot-vm-firstrun-done.png`：Windows Update: locked / Desktop shortcut: created / Start at sign-in: enabled / You can change all of these options later in Settings...）。
  - 状态（`v0122-run2-verified.txt`）：manifest v0.12.2 / 47 files；health Healthy=True、ManifestValid=True；overallState=Locked；backupExists=True；桌面 `WinUpdateLock.lnk` 指向运行目录；`WinUpdateLock-Startup` 为 wuladmin/Highest 且指向运行目录 GUI；settingsExists=False；无 Reminder/AutoRelock（未进入更新会话）。
  - 从绿色包卸载：退出码 0；恢复 Windows 更新；删除 Startup 任务、桌面快捷方式、数据目录（含 backup.json）与运行目录；绿色包保留（`v0122-run2-uninstall.log`）。
- **T151 跳过首次设置（真实 VM）**：全新首装后首次设置窗口三项默认勾选，点击 Skip setup；弹出提示（`docs/screenshot-vm-firstrun-skip.png`：First-run setup was skipped. Click "Lock Update" on the main window; you can enable the desktop shortcut and start at sign-in in Settings...），点 OK。状态（`v0122-skip-verified.txt`）：runtime 健康、overallState=Unlocked、backupExists=False、settingsExists=False、WinUpdateLock-Startup MISSING、无桌面快捷方式；卸载清理运行目录与数据（`v0122-skip-uninstall.log`）。
- **T152 旧版 v0.11.2 升级回归（真实 VM）**：重置快照后创建真实旧任务/旧式 ASCII 快捷方式/旧 marker；经友好入口运行新包并通过真实 UAC；只显示普通迁移提示（`docs/screenshot-vm-upgrade-v0122.png`：deployed + green package may be moved/deleted + migrated old scheduled tasks and desktop shortcuts），**未出现首次设置窗口**；AutoRelock/Reminder/Startup 全部迁移到受信任绝对 PowerShell + 运行目录，旧快捷方式重写为运行目录，old marker 保留；overallState=Unlocked、backupExists=False（旧版未锁定，不在升级时强制锁定）。卸载清理干净（`v0122-old2-*.txt/log`）。
- **T154 升级/跳过门槛修复（最终构建）**：审查发现原门槛可能把“已安装但未配置”或“已跳过”的升级误判为全新首装；修复为部署前捕获运行目录与数据目录/指针是否存在。实测：v0.12.1 干净安装但不配置（Unlocked、无 backup/settings/Startup/快捷方式）→ 运行 v0.12.2 包：只显示普通部署提示，**未弹首次设置**；状态 63-file manifest、Unlocked、无 backup/Startup/快捷方式。仅创建 `D:\ProgramData\WinUpdateLock\old-install-marker.txt`（无运行目录）→ 运行 v0.12.2 包：只显示普通部署提示，**未弹首次设置**，oldMarker 保留、Unlocked、无 backup/Startup/快捷方式。因此已跳过安装（运行目录已存在）在后续升级也不会重弹。证据：`v0122-v0121-unconfigured.txt`、`v0122-upgrade-unconfigured-verified.txt`、`v0122-upgrade-unconfigured.png`、`v0122-marker-create.txt`、`v0122-marker2-verified.txt`、`v0122-marker-only.png`。
- **T155 最终构建键盘路径**：最终构建干净首装；真实 UAC 后首次设置窗口初始焦点在 Get started；通过 VM 内输入发送 Enter（未鼠标点击）即执行默认三项；锁定完成后摘要窗口再发送 Enter 即 OK。状态（`v0122-final-verified2.txt`）：63-file manifest、health Healthy=True、overallState=Locked、backupExists=True、桌面快捷方式与 WinUpdateLock-Startup 指向运行目录；卸载清理任务/快捷方式/数据/运行目录（`v0122-final-uninstall.log`）。证据：docs/screenshot-vm-firstrun-setup.png、screenshot-vm-firstrun-done.png（最终构建）、`v0122-final-enter-test.log`、`v0122-final-verified2.txt`。
- **测试编排事件**：一次旧版升级尝试与测试用一次性计划任务的 +10 分钟触发重叠，出现并发首装保护报错“Exit WinUpdateLock first... (PID 3540)”；重置快照并只保留一个首装任务后 T152 通过。T154 的 v0.12.1→v0.12.2 首次尝试也遇到残留 v0.12.1/0.12.2 包 GUI 进程；清理进程后复验通过。属于测试脚本重复触发/残留，不是产品缺陷；产品对并发首装按设计拒绝并明确提示。

证据：docs/screenshot-vm-firstrun-setup.png、screenshot-vm-firstrun-done.png（最终构建）、screenshot-vm-firstrun-skip.png、screenshot-vm-upgrade-v0122.png；本目录 v0122-run2-verified.txt、v0122-run2-ui-auto.log（含一次窗口查找未命中后于 19:18 成功；实际点击在 19:18 段）、v0122-run2-uninstall.log、v0122-firstrun.log、v0122-skip-verified.txt、v0122-ui-skip.log、v0122-skip-uninstall.log、v0122-old2-state.txt、v0122-old2-verified.txt、v0122-old2-firstrun.log、v0122-old2-uninstall.log、v0122-after-onboard.txt、v0122-v0121-unconfigured.txt、v0122-upgrade-unconfigured-verified.txt、v0122-upgrade-unconfigured.png、v0122-marker-create.txt、v0122-marker2-verified.txt、v0122-marker-only.png、v0122-final-enter-test.log、v0122-final-verified2.txt、v0122-final-uninstall.log、v0122-install-v0121.log、v0122-kill-gui.log。

## v0.12.1 真实管理员 VM 验收 / v0.12.1 acceptance

## 环境 / Environment

- 宿主机：Windows 11 25H2，VMware Workstation 17.6.3（临时启用 VMAuthdService，验收后恢复为 Disabled）。
- 新建 VM：4 vCPU / 4 GB RAM / 80 GB 虚拟盘，NAT 网络，BIOS/MBR，SATA 系统盘与 Windows 安装 ISO。
- 客户机：Windows 11 Pro 26H2（build 26300.9457），en-US，全新安装；本地管理员 wuladmin，自动登录。
- UAC：保持默认（EnableLUA=1，ConsentPromptBehaviorAdmin=5，PromptOnSecureDesktop=1）；UAC 提示由用户在 VMware 窗口中点击批准。
- 说明：26H2 ISO 在该版本 VMware 的 EFI 下 CD 引导超时，因此改用 BIOS/MBR；Windows 安装在 D:（C: 为 500 MB 引导分区），受保护运行目录经受信任 Program Files 解析为 D:\Program Files\WinUpdateLock，数据目录为 D:\ProgramData\WinUpdateLock。这也验证了运行目录不是硬编码 C:。
- 测试包：干净首装使用含 Settings OK 的 v0.12.1 中间构建（SHA-256 DA897BEAA53834FCDAF9C789E0E2EAC719490B0EB368F0E7E3572E100426FC84）；旧版升级/启动器/运行目录卸载使用加入 ASCII 快捷方式修复的下一构建（SHA-256 FA683C1EF12768EEEE9F1AC9D67D73E60BFE9D15EAD24769B96968FCEB6C19C0）；最终发布构建仅在此基础上增加文档/4 张截图/验收日志（manifest 从 27 files 增至 45 files，见 docs/TESTING.md T148）。

## 场景 A：干净首装 / Clean first install

1. 中等完整性进程（whoami 显示 Administrators 为 deny-only、Mandatory Label=Medium）运行 UpdateLock.GUI.cmd（测试包 DA897BEA…），触发真实 UAC 提示（Windows PowerShell / Verified publisher: Microsoft Windows）；截图：docs/screenshot-vm-uac.png。
2. 用户在 UAC 中点击 Yes 后，高完整性入口部署运行目录，显示部署成功提示（docs/screenshot-vm-deploy-notice.png：Protected runtime files deployed to D:\Program Files\WinUpdateLock）。
3. 部署结果（clean-verified.txt）：runtime owner=BUILTIN\Administrators，reparse=False；ACL：SYSTEM FullControl、Administrators FullControl、Users ReadAndExecute；manifest v0.12.1 / 27 files；Get-UpdateRuntimeInstalledInfo Healthy=True、Version=0.12.1、ManifestValid=True；无持久任务（干净首装、未启用登录启动/提醒/守护）；数据目录存在。
4. 运行时 GUI 从受保护运行目录启动，设置窗口主按钮显示为 OK（docs/screenshot-vm-settings-ok.png）。
5. 从绿色包运行卸载器：退出码 0；Windows Update 恢复（无备份，按默认值）；删除数据目录与受保护运行目录；绿色包保留；无失败项（uninstall-clean.log）。

## 场景 B：旧版 v0.11.2 升级 / Old v0.11.2 upgrade

1. 用旧版 v0.11.2 Core 在旧 clone（C:\WUL\old-extract\WinUpdateLock-old）创建真实旧状态（old-state2.txt）：WinUpdateLock-AutoRelock（SYSTEM；Execute=powershell.exe；旧 WorkingDirectory；旧 CLI autolock）；WinUpdateLock-Reminder（wuladmin/Highest；裸 powershell；旧脚本路径）；WinUpdateLock-Startup（wuladmin/Highest；裸 powershell；旧 GUI 路径）；旧数据目录 marker（old-install-marker.txt）；旧版硬编码中文快捷方式名 Windows更新开关.lnk 在 en-US ANSI 代码页下无法保存，因此用等价的旧式 ASCII 快捷方式 WinUpdateLock.lnk（旧目标/参数/图标/描述）作为旧版快捷方式替身；旧版该限制保留为旧版已知问题。
2. 新绿色包（FA683C1E…）经中等完整性任务触发真实 UAC（用户点击 Yes）；部署运行目录并迁移（old-verified.txt）：运行目录 owner/ACL/manifest/health 同上，Healthy=True；三个任务全部改为受信任绝对路径 D:\WINDOWS\system32\WindowsPowerShell\v1.0\powershell.exe，动作指向 D:\Program Files\WinUpdateLock\...，WorkingDirectory 为运行目录；Principal 与 Trigger 保留（AutoRelock 原触发时间 20:44:51、Reminder 09:30、Startup 登录触发）；旧快捷方式重写为运行目录，图标迁移到数据目录；旧数据 marker 保留；旧 clone 仍存在但不再被持久任务引用；成功提示包含 Migrated old scheduled tasks and desktop shortcuts to the protected runtime directory.（docs/screenshot-vm-migration-notice.png）。
3. 在英文 Windows 上调用运行目录的 Set-UpdateDesktopLauncher -Location currentUser：移除并重新保存已有迁移 ASCII 快捷方式，成功生成 ASCII WinUpdateLock.lnk（目标/参数/工作目录/图标正确，owned=True，无中文名文件）；见 launcher-test.log。这是本次 VM 验收发现并修复的英文 Windows 快捷方式问题。无快捷方式时的全新创建路径由代码检查与隔离测试覆盖，未在该英文 VM 中单独执行。
4. 从运行目录运行 Uninstall.ps1 -Force：退出码 0；删除 Reminder/Startup、取消 AutoRelock、删除快捷方式、数据目录，并在进程退出后删除运行目录（inline EncodedCommand）；绿色包保留；uninstall-runtime.log 确认无残留任务/快捷方式/运行目录。

## 本次发现与修复 / Findings fixed

- 英文/非中文 ANSI 代码页快捷方式创建失败：旧版与 v0.12.1 初版均硬编码 Windows更新开关.lnk；在 en-US VM 上 WScript.Shell 报 Unable to save shortcut "...Windows????.lnk"。修复：新装/保存优先使用 ASCII WinUpdateLock.lnk，同时识别并迁移旧 Windows更新开关.lnk；设置位置检测和卸载兼容两种名称；实测英文 Windows 上创建/迁移成功。旧版 v0.11.2 自身仍无法在英文 Windows 创建中文名快捷方式（已记录为旧版限制）。
- 设置主按钮：保存 → 确定（英文 OK）；行为不变（保存并关闭；Enter 确认；取消/Esc 取消）。隔离 GUI 测试确认 zh-CN 显示“确定”、en-US 显示“OK”，点击后保存 CloseToTray=true 并关闭；真实 VM 截图确认运行时设置窗口显示 OK。
- 未发现部署/迁移/卸载/ACL/manifest/健康检查的阻塞问题；VM 中运行目录位于 D: 时路径解析、任务动作、快捷方式与卸载均正常。

## 未覆盖 / Not covered in this VM

- 代码签名、自更新发布签名校验（仍延后；自更新仅做隔离 0.12.0→0.12.1 测试）。
- 标准用户输入管理员凭据的 UAC 流程、多管理员/多用户任务名冲突。
- 旧 v0.11.x 通过 tag 源码自动更新的真实旧客户端路径；旧版卸载器不识别运行目录。
- 中文区域设置下旧中文名快捷方式的真实创建/迁移（仅隔离归属/迁移测试覆盖；英文 VM 无法创建该名称）。
- Windows Update 锁定/更新模式/安装流程在 VM 中未执行（卸载走的是无备份/默认值恢复路径）。
- Startup/Reminder 任务迁移后的真实触发执行（已验证动作、主体、触发器和路径）。
- 自更新联网下载、真实重启与多显示器/DPI 组合。
- 旧版 v0.11.2 的 AutoRelock 任务未在 VM 中实际触发；仅验证迁移后的定义与路径。

## 证据文件 / Evidence

- 截图：docs/screenshot-vm-uac.png、docs/screenshot-vm-deploy-notice.png、docs/screenshot-vm-settings-ok.png、docs/screenshot-vm-migration-notice.png
- 状态/日志（本目录）：clean-verified.txt、old-state2.txt、old-verified.txt、firstrun-clean.log、firstrun-old.log、launcher-test.log、uninstall-clean.log、uninstall-runtime.log、uac-test.log、uac-elevated.txt
- 本目录日志均在 2027-01-01 的临时 VMware VM 中生成；宿主机自身未执行产品部署或计划任务写入（仅临时启动 VMAuthdService 并已恢复）。
