# 测试记录

## v0.12.3（Ed25519 自更新清单签名，2027-01-02）

| 编号 | 测试 | 结果 |
|---|---|---|
| T156 | 内嵌 Ed25519 验签器（RFC 8032 + 拒绝场景） | 在 Windows PowerShell 5.1/.NET Framework 下加载 `UpdateLock.Core.ps1` 的内嵌验签器。RFC 8032 TEST 1/2/3（空消息、1 字节、2 字节）全部通过；篡改签名、错误消息、错误公钥均拒绝；S≥L 拒绝；小阶公钥（identity）、小阶 R、非规范 y≥p 公钥、非法 hex、过短公钥均拒绝。结果：`RFC_ALL_OK=True`、`SMALL_ORDER_ALL_OK=True`。验证逻辑为无外部依赖的 C# `WulEd25519.Verifier`，仅首次验签时 Add-Type，初始化/编译失败时更新失败关闭。证据：`wul-v0123-evidence/T156-rfc-core.txt`、`T156-smallorder.txt`（临时测试脚本，位于 `%TEMP%`）。 |
| T157 | 清单构建/签名/验证工具（`tools/update_signing.py`） | 39/39 通过：19 项（主/备密钥对应公钥 hex 与 Core 内置一致；`build-manifest` 字段与确定性；主/备签名/验证；错误密钥/交叉验证/篡改/keyId 不匹配、非法 version/tag/repository/zip 名拒绝）+ 20 项加固（keygen 目录 ACL 仅当前用户/SYSTEM/Administrators、无 Users/Everyone；拒绝已存在/非空目录与仓库内目录；生成密钥可签/验；重复 JSON key、多余字段、bool format、尾随换行/空白 signature/keyId、非法 JSON/公钥、sign-manifest 非法/重复字段清单均拒绝）。私钥只在仓库外使用，未打印/未入库。证据：`wul-v0123-evidence/T157-signing-tool.txt`、`T157-signing-tool-final.txt`（实际 v0.12.3 zip）、`T157-hardening.txt`。 |
| T158 | 客户端验签/选择/绑定/拒绝矩阵（本地夹具） | 43 项通过（`RESULT pass=43 fail=0`）：本地已签名清单（v0.12.3、fixture zip）经主/备密钥均可接受；`Get-AppUpdateInfo` 在 mock 网络下返回签名标记/keyId/资产字段；缺失清单资产、缺失签名资产、zip URL 不匹配、资产 state 非 uploaded、Release 大小与清单不一致、签名篡改、错误密钥、未知 keyId、信封畸形/多余字段/错误 algo/format/签名长度、清单 schema（format/algorithm/repo/version/tag/assetName/assetUrl/assetSize/SHA-256、额外/缺失字段、类型错误、大小写字段名）、ExpectedAssetSize 不匹配、重复最高 Release、无合规 Release 全部拒绝；最新 Release 缺签名时不回退到旧的合规 Release；无更新/当前版本更高时不读取签名清单。另有 14 项安装入口测试（`RESULT pass=14 fail=0`）：SignatureVerified 缺失/false、未知/空 keyId、错误 repo/tag/assetName/URL/SHA-256（小写）、size=0/超限、非法版本，都在 `Initialize-AppData`/下载之前拒绝；主/备有效签名信息通过验证并到达初始化阶段。证据：`wul-v0123-evidence/T158-helper-tests.txt`、`T158-invoke-refusal.txt`。 |
| T160 | v0.12.3 静态/本地化/密钥卫生 | 8 个产品脚本 Parser 0 错误；BOM 约定保持（Core/GUI/CLI/Runtime/Reminder/Uninstall 有 BOM；Localization/SystemTaskAction 无 BOM）；T() 字面量 876 与 `locales/en-US.json` 876 完全一致（missing=0 extra=0）；Core 版本 0.12.3、GUI 头 0.12.3；未新增 `UpdateLock.Ed25519.ps1` 或其他运行时文件名；工作树无 `*.pem`/私钥文件、无 `BEGIN ... PRIVATE KEY` 内容命中、git 跟踪无密钥路径；`tools/update_signing.py` py_compile 通过。构建包检查 15/15：最终构建 78 payload + manifest = 79 归档文件；无 `tools/`/`.git`/`docs/UPDATE_SIGNING.md`/私钥/`__pycache__`/`UpdateLock.Ed25519.ps1`，zip SHA-256 与 .sha256 一致，release-manifest 哈希与归档一致，四资产存在；最终 SHA/Release 细节见 T159。证据：`wul-v0123-evidence/T160-static.txt`、`T160-final.txt`。 |
| T161 | 更新说明标题解析回归（全角括号，既有缺陷） | 复核发现 `Get-AppReleaseNotes` 的标题正则只接受空白/行尾，`## v0.12.3（2027-01-02，…）` 这类全角左括号标题会读取失败（v0.12.2 已有同样问题，导致更新通知/CLI 显示“无法读取更新说明”）。修复为接受空白、全角 `（`、半角 `(` 或行尾，并保留版本边界。本地 CHANGELOG mock 4/4：v0.12.3 说明读取成功（含 Ed25519、仅本版本）；v0.12.2 说明读取成功（不含 v0.12.3）；`## v0.12.30` 不会被当作 v0.12.3（正确拒绝）；不存在的 v9.9.9 拒绝（`T161_OK=True`）。证据：`wul-v0123-evidence/T161-release-notes.txt`。 |
| T159 | v0.12.3 最终构建与发布资产验证 | **待发布后补记**（最终构建计数/SHA-256、tag/commit、Release id、4 资产重新下载、主/备验签、v0.12.3 临时副本更新、旧 v0.12.2 自更新兼容与白名单、无私钥进入资产）。 |

### 备注（v0.12.3）

- 环境：Windows 11 25H2 家庭中文版（64 位），Windows PowerShell 5.1.26100.10248，.NET Framework 4.0.30319；Python `cryptography`（仅构建期签名工具使用）；未使用 OpenSSL 作为客户端验签依赖。
- **本轮没有真实 VM 验收**：临时 VM/ISO 已按用户要求清理，未重建；T156-T158、T160-T161 在宿主机完成，T159 的发布前本地临时副本测试已完成、发布后真实 Release 复核待补记（测试结束清理 `%TEMP%` 临时文件）。真实管理员首装/UAC/Program Files/ACL、Windows Update 引擎、标准用户/多用户、中文区域界面等未在本轮复验；v0.12.2 的 VM 验收记录（T143-T155）仅继续证明 v0.12.2 及之前的行为。
- T158 的安装入口测试与 T159 的发布前本地临时副本更新测试使用测试桩替换 `Test-IsAdministrator` 与 `Initialize-AppData`（或旧版的等价函数）、数据目录指向临时目录；下载/验签/校验/解压/备份/复制/回滚代码为真实 Core 代码，但**不是真实 UAC 提权安装到 Program Files**。不要将其表述为真实管理员安装测试。
- 密钥：主/备私钥保存在仓库外目录（ACL 限当前用户/SYSTEM/Administrators），本文件和所有证据不含私钥内容或 token；公钥 hex 为公开信息。发布者仍需将私钥离线备份；没有私钥口令加密/在线吊销列表（见 docs/UPDATE_SIGNING.md）。
- 兼容性：验签器内嵌 `UpdateLock.Core.ps1` 而不是新增脚本，旧 v0.12.2 的 payload 白名单无需新增文件名；同版本旧客户端在 T159 预发布/发布后测试中验证可接受 v0.12.3 包（Release zip + .sha256 + manifest）。从 ≤v0.12.2 首次升级到 v0.12.3 不验签（TOFU）；v0.12.3 成功安装后，后续更新才强制验证签名清单。绿色包本体仍未做 Authenticode 代码签名；自更新清单签名不验证首装包。
- 独立审查：`crypto-reviewer` 只读安全审查无阻塞发现；加固前与复检的验签器 201/201、解析 75/75、发布绑定 31/31 + 14/14、工具 40/40 通过。非阻塞建议已处理：keygen 改为新建目录、按当前用户 SID（`whoami /user`）收紧 ACL、失败关闭；初版因 `whoami` 文本编码导致 icacls 失败的实现已修复，并用 `Get-Acl` 实测仅当前用户/SYSTEM/Administrators；工具严格 JSON 重复键/尾随空白/类型、sign-manifest 签前 schema 校验；Core 要求 zip 资产 `state=uploaded`、签名 hex 用 `\z` 锚点并移除空白容忍。`update-flow-reviewer` 只读集成审查无安全/完整性阻塞：确认签名先于解析/下载、无标签回退、大小/SHA 先于解压、旧 v0.12.2 白名单接受 79 归档、876 资源与发布包新鲜；另发现上述更新说明标题解析既有缺陷与两处文档不准确（Release body 不使用、T159 状态），均已修复（T161、docs/UPDATE_SIGNING.md）。发布前本地安装测试（新 v0.12.3 临时副本 + 旧 v0.12.2 updater）通过，计入 T159 预发布部分。
- 信任边界：GitHub 账户/Release 资产被篡改但未持有私钥时，v0.12.3+ 客户端拒绝未签名/不匹配的更新；Release 正文/CHANGELOG 只是未签名的展示内容；删除/替换较新 Release 可造成不更新/拒绝，但无法让 v0.12.3+ 信任未签名包。持有主/备私钥者可签出客户端接受的新版本，这是密钥管理的边界。

## v0.12.2（首次设置引导 + 友好入口，2027-01-01）

| 编号 | 测试 | 结果 |
|---|---|---|
| T149 | 首次设置动作助手 Invoke-UpdateFirstRunActions 隔离桩测试 | 临时副本 + 覆写 Invoke-Lock/Enable-UpdateStartup/Test-UpdateStartupEnabled/Set-UpdateDesktopLauncher/Get-UpdateDesktopLauncherPath/Get-OverallState；三例全过（ALL_OK=True）：①全选成功：Locked=True、DesktopCreated=True 且路径返回、StartupEnabled=True、无错误；②三个动作分别抛错：Locked=False、DesktopCreated=False、StartupEnabled=False，三个 Error 字段均记录对应异常；③全不选：不调用任何动作，状态查询仍执行。未改真实系统。 |
| T150 | 真实管理员 VM 首次设置默认路径（onboarding + 摘要 + 锁定/快捷方式/登录启动 + 卸载） | 见 docs/vm-acceptance/README.md 的 v0.12.2 节。VMware 17.6.3 新建 Win11 Pro 26H2 build 26300.9457 en-US，BIOS/MBR，Windows 在 D:；UAC 默认开启。经友好入口 `1-一键安装并启动.cmd` 启动（run-firstrun 记录 LAUNCHING_FRIENDLY_ENTRY）。真实 UAC 提示由主机键盘（Left+Enter）在 VMware 窗口批准；部署后运行时 GUI 弹出首次设置窗口，默认三项均勾选（截图 docs/screenshot-vm-firstrun-setup.png），VM 内高完整性 UI 自动化点击 Get started；锁定完成后弹出完成摘要（截图 docs/screenshot-vm-firstrun-done.png），点击 OK。验证：manifest v0.12.2 / 47 files、health Healthy=True、overallState=Locked、backupExists=True、桌面 WinUpdateLock.lnk 指向 D:\Program Files\WinUpdateLock、WinUpdateLock-Startup 任务指向运行目录、settingsExists=False；从绿色包卸载退出码 0，任务/快捷方式/数据/运行目录删除，绿色包保留。证据：docs/vm-acceptance/v0122-run2-verified.txt、v0122-run2-ui-auto.log、v0122-run2-uninstall.log、v0122-firstrun.log。 |
| T151 | 真实管理员 VM 首次设置跳过路径 | 同一 VM 再次干净首装；首次设置窗口默认三项均勾选，点击 Skip setup；弹出提示“First-run setup was skipped...”并可点 OK（截图 docs/screenshot-vm-firstrun-skip.png）。验证：runtime 健康、overallState=Unlocked、backupExists=False、settingsExists=False、WinUpdateLock-Startup MISSING、无桌面快捷方式；从绿色包卸载退出码 0，运行目录/数据删除。证据：docs/vm-acceptance/v0122-skip-verified.txt、v0122-ui-skip.log、v0122-skip-uninstall.log。 |
| T152 | 真实管理员 VM 旧版 v0.11.2 升级回归（不得弹首次设置） | 重置 clean-tools 快照后，用旧 v0.11.2 Core 创建旧 AutoRelock/Reminder/Startup 任务、旧式 ASCII 快捷方式与 ProgramData marker（旧版硬编码中文快捷方式名在 en-US 仍不可保存，沿用等价 ASCII 替身）。经友好入口运行新包并通过真实 UAC；显示普通迁移提示（截图 docs/screenshot-vm-upgrade-v0122.png），**未出现首次设置窗口**；三个任务迁移到受信任绝对 PowerShell + 运行目录动作/WorkingDirectory（Principal/Trigger 保留），快捷方式重写为运行目录，old marker 保留，overallState=Unlocked、backupExists=False；卸载清理任务/快捷方式/数据/运行目录。证据：docs/vm-acceptance/v0122-old2-state.txt、v0122-old2-verified.txt、v0122-old2-firstrun.log、v0122-old2-uninstall.log。 |
| T154 | 首次设置触发门槛修复（已有安装/跳过后升级不得重弹） | 复核发现原门槛只看迁移/backup/settings/Startup/启动器，会把“已安装但未配置”或“已跳过”的升级误判为全新首装；修复为在部署前捕获受保护运行目录与数据目录/指针是否存在，二者任一已存在即不弹首次设置（并保留原有迁移/警告/错误/backup/settings/Startup/启动器检查）。真实 VM 复验（最终构建 E712816F…）：①v0.12.1 干净安装但不配置（Unlocked、无 backup/settings/Startup/快捷方式）→ 运行 v0.12.2 包：只显示普通部署提示，**未弹首次设置**；状态 manifest v0.12.2/63 files、overallState=Unlocked、无 backup/Startup/快捷方式。②仅创建 D:\ProgramData\WinUpdateLock\old-install-marker.txt（无运行目录）→ 运行 v0.12.2 包：只显示普通部署提示，**未弹首次设置**；oldMarker 保留、overallState=Unlocked、无 backup/Startup/快捷方式。因此已跳过安装（运行目录已存在）在后续升级也不会重弹。证据：v0122-v0121-unconfigured.txt、v0122-upgrade-unconfigured-verified.txt、v0122-upgrade-unconfigured.png、v0122-marker-create.txt、v0122-marker2-verified.txt、v0122-marker-only.png。 |
| T155 | 最终构建首次设置键盘路径（Enter 接受默认、摘要 Enter OK） | 最终构建 E712816F… 干净首装；真实 UAC 由主机键盘批准后，首次设置窗口初始焦点在 Get started；通过 VM 内高完整性输入发送 Enter（未鼠标点击）即开始默认动作（锁定+桌面快捷方式+登录启动）；锁定完成后摘要窗口再发送 Enter 即点 OK。状态（v0122-final-verified2.txt）：manifest v0.12.2/63 files、health Healthy=True、overallState=Locked、backupExists=True、WinUpdateLock-Startup 指向运行目录、桌面 WinUpdateLock.lnk 指向运行目录；卸载退出码 0 并清理任务/快捷方式/数据/运行目录。证据：docs/screenshot-vm-firstrun-setup.png、docs/screenshot-vm-firstrun-done.png（均为最终构建 E712816F… 截图）、v0122-final-enter-test.log、v0122-final-verified2.txt、v0122-final-uninstall.log。 |
| T153 | v0.12.2 最终构建与发布资产验证 | 最终构建（文档冻结后重跑）：77 payload + manifest = 78 归档文件，8,602,845 bytes，SHA-256 D66AE484D1AB560E12DD12AC007247187E00E46C832B3A1202B150F4754967A7；manifest v0.12.2 / 77 files，全部 manifest 文件在 git 跟踪。发布：GitHub Release id 506421574，tag v0.12.2（annotated 9baf8d914c797afa0a0e68a917339269556d80e4 → commit 7cab4a72ac4c6b989ffd566e3a642fa8516ca9e0），发布时 main=7cab4a7，draft=False、prerelease=False；资产 WinUpdateLock-v0.12.2-portable.zip（8,602,845 bytes）与 .sha256（102 bytes）均上传；从发布页下载复算 SHA-256 一致，.sha256 内容一致；Release 正文含资产哈希；topics 保持。最终发布构建相对 T154/T155 的 63-file 构建（E712816F…）只增加文档/截图/验收日志，运行时代码相同。标签/Release 资产保持 7cab4a7；T153 在发布后补记到 main。 |

### 备注（v0.12.2）

- 首次设置仅在“部署前既没有受保护运行目录、也没有程序数据目录/指针，且刚完成部署、没有迁移任务/快捷方式、没有错误/警告、没有 backup.json、没有 settings.json、没有 Startup 任务、没有桌面启动器”的全新首次安装时出现。已有安装（含 v0.12.1 未配置、跳过首次设置）与旧版数据升级不会弹；T152/T154 验证。原实现仅检查迁移/backup/settings/Startup/启动器，已由 T154 修复为部署前状态门槛。
- 首次设置窗口在部署完成并已由 UAC 提权后出现；勾选后点 Get started，程序在后台任务中依次创建当前用户桌面快捷方式、启用登录启动、调用 Invoke-Lock；完成后显示摘要。选择 Skip setup 或关闭窗口则不执行任何操作，并显示“已跳过”提示；主界面仍可手动锁定，设置中仍可单独开启快捷方式/登录启动。
- 桌面快捷方式当前用户；登录启动为 wuladmin/Highest 的 WinUpdateLock-Startup；锁定备份在 D:\ProgramData\WinUpdateLock\backup.json。T150 中 summary 显示 Windows Update: locked / Desktop shortcut: created / Start at sign-in: enabled；T151 中 Unlocked 且无 backup/快捷方式/Startup。
- 真实 VM 的界面语言为 en-US，首次设置/摘要/跳过提示截图均为英文；855/855 英文资源覆盖通过，中文文案由资源与静态检查覆盖（未在中文区域实机点选）。UAC 提示由主机键盘输入批准；T150/T151/T152 的首次设置/摘要/跳过窗口由 VM 内高完整性 UI 自动化点击（非人工点击），T155 进一步验证最终构建的 Enter 键盘路径（初始焦点 Get started；摘要 Enter 确认）；均为真实 UAC 与真实窗口，不是桩。
- 测试编排事件：一次旧版升级尝试与测试用一次性计划任务的 +10 分钟触发重叠，出现并发首装保护报错“Exit WinUpdateLock first... (PID 3540)”；重置快照并只保留一个首装任务后 T152 通过。这是测试脚本重复触发，不是产品缺陷；产品对并发首装按设计拒绝并给出明确提示。T154 的 v0.12.1→v0.12.2 首次尝试也遇到残留 v0.12.1/0.12.2 包 GUI 进程；清理进程后复验通过（并发保护正常）。
- 友好入口：`1-一键安装并启动.cmd` 在 en-US VM 上多次启动成功（调用 `UpdateLock.GUI.cmd`）；`0-先看我.txt` 与入口文件随运行目录部署（manifest 47 files）。
- 未覆盖：首次设置中文区域实机点选、标准用户 UAC、多用户、旧 tag 自动更新真实客户端、自更新联网、Windows Update 引擎/任务真实触发、中文区域旧快捷方式实机、多显示器/DPI；代码签名仍未提供。旧 v0.11.2 在英文 Windows 不能创建其中文名快捷方式仍为旧版限制。

## v0.12.1（设置 OK + 真实管理员 VM 验收，2027-01-01）

| 编号 | 测试 | 结果 |
|---|---|---|
| T142 | 设置主按钮“保存→确定/OK”隔离 GUI 测试 | 临时 GUI 副本（真实 Settings 窗口，注入定时器；管理员检查替换；运行时部署准备替换为无操作桩；登录启动/启动器/提醒副作用替换为日志桩）。zh-CN：SettingsSave 按钮 Text=确定、AcceptButton.Name=SettingsSave、AcceptButton 类型 WulUi.FlatButton；点击后 CloseToTray 保存为 True、对话框关闭（SETTINGS_RETURNED）、settings.json 与内存一致。en-US：Text=OK，同样保存并关闭。采用 PerformClick，非物理鼠标；Enter=AcceptButton、Esc=Cancel 的映射由 WinForms 对话框与代码检查覆盖。 |
| T143 | 真实管理员 Windows 11 VM 干净首装（UAC / Program Files / ACL / 健康） | 见 docs/vm-acceptance/README.md。VMware Workstation 17.6.3 新建 Windows 11 Pro 26H2 build 26300.9457 en-US VM（BIOS/MBR，Windows 安装于 D:；26H2 ISO 在该 VMware EFI 下引导超时，改用 BIOS）。UAC 默认开启。中等完整性进程（Administrators deny-only、Medium）运行 UpdateLock.GUI.cmd，触发真实 UAC 提示（docs/screenshot-vm-uac.png，用户点击 Yes）；高完整性入口部署到 D:\Program Files\WinUpdateLock。结果：owner Administrators、reparse=False；ACL SYSTEM/Administrators FullControl、Users ReadAndExecute；测试构建 manifest v0.12.1 / 27 files；Get-UpdateRuntimeInstalledInfo Healthy=True、Version=0.12.1、ManifestValid=True（最终发布构建加入 docs/验收日志后 manifest 为 45 files，见 T148）；成功提示显示（docs/screenshot-vm-deploy-notice.png）；运行时 GUI 与设置窗口显示 OK（docs/screenshot-vm-settings-ok.png）；数据目录 D:\ProgramData\WinUpdateLock 存在。证据：docs/vm-acceptance/clean-verified.txt、firstrun-clean.log。 |
| T144 | 真实 VM 从绿色包卸载 | 在 T143 干净部署后，从解压包运行 Uninstall.ps1 -Force（高完整性）：退出码 0；Windows Update 按默认值恢复（无备份）；删除数据目录与运行目录；无失败项；绿色包保留；runtimeAfterWait=False、dataAfterWait=False、packageStillExists=True。证据：docs/vm-acceptance/uninstall-clean.log。 |
| T145 | 真实 VM 旧版 v0.11.2 升级与迁移 | 用旧版 v0.11.2 Core 创建真实旧任务/数据/快捷方式（AutoRelock SYSTEM、Reminder/Startup wuladmin Highest、旧路径；ProgramData marker）。旧版硬编码中文快捷方式名在 en-US 无法保存，因此用等价旧式 ASCII WinUpdateLock.lnk 替身（旧目标/参数/图标/描述）。新绿色包经中等完整性任务触发真实 UAC（用户点击 Yes）；部署并迁移。结果（docs/vm-acceptance/old-verified.txt）：runtime owner/ACL/manifest/health 通过；三个任务 Execute 均为 D:\WINDOWS\system32\WindowsPowerShell\v1.0\powershell.exe，动作/WorkingDirectory 指向运行目录，Principal 与 Trigger 保留（AutoRelock 20:44:51、Reminder 09:30、Startup 登录触发）；旧快捷方式重写为运行目录并迁移图标；old-install-marker 保留；旧 clone 仍在但不再被任务引用；迁移成功提示（docs/screenshot-vm-migration-notice.png）。旧版中文快捷方式限制属于旧版已知问题。证据：old-state2.txt、old-verified.txt、firstrun-old.log。 |
| T146 | 英文 Windows 快捷方式兼容缺陷发现与修复 | 真实 VM 中发现旧版与 v0.12.1 初版硬编码 Windows更新开关.lnk，en-US WScript.Shell 报 Unable to save shortcut "...Windows????.lnk"。修复：新装/保存优先 ASCII WinUpdateLock.lnk；仍识别并迁移旧中文名；设置位置检测与卸载兼容两种名称；Get-UpdateDesktopLauncherPath 在旧文件存在且无新文件时返回旧路径、Set-UpdateDesktopLauncher 清理两种 owned 名称。验证：英文 VM 运行时 Core 调用 Set-UpdateDesktopLauncher -Location currentUser，在已有迁移 ASCII 快捷方式上执行移除并重新保存（不是从零创建）成功生成 ASCII WinUpdateLock.lnk（目标/参数/工作目录/图标正确，owned=True，legacy 中文文件不存在）；旧式 ASCII 快捷方式经新包迁移重写成功；无快捷方式时的全新创建路径由代码检查与隔离测试覆盖，未在本次英文 VM 中单独执行。隔离归属测试覆盖中文/ASCII 名称与描述。证据：docs/vm-acceptance/launcher-test.log。 |
| T147 | 真实 VM 运行目录自身卸载（inline 清理） | 在 T145 旧版升级后的运行目录运行 Uninstall.ps1 -Force：退出码 0；删除 WinUpdateLock-Reminder、WinUpdateLock-Startup，取消 WinUpdateLock-AutoRelock 守护，删除 WinUpdateLock.lnk、数据目录；进程退出后 inline EncodedCommand 删除 D:\Program Files\WinUpdateLock；runtimeAfterWait=False、shortcut=False、四个任务均 False；绿色包保留。证据：docs/vm-acceptance/uninstall-runtime.log。 |
| T148 | v0.12.1 最终构建与发布资产验证 | 最终构建 45 个 payload + manifest = 46 个归档文件，2,979,925 bytes，SHA-256 3A45E9594498DC29A2DD550FA4BECC6322BA477F3A0E165981109BFEA9396622；manifest v0.12.1 / 45 files，全部 manifest 文件在 git 跟踪（含 docs/vm-acceptance 日志；.gitignore 添加了该目录日志例外）。发布：GitHub Release id 506379723，tag v0.12.1（annotated f005132d58af61a17e86952e5000ff8565a2dd23 → commit b3baf04e074262696f9c5b4dabb76259e8a5ea48），发布时 main=b3baf04，draft=False、prerelease=False；资产 WinUpdateLock-v0.12.1-portable.zip（2,979,925 bytes）与 .sha256（102 bytes）均上传；从发布页公开下载复算 SHA-256 一致，.sha256 资产内容一致；Release 正文含资产哈希；topics 保持。最终构建相对 VM 中间构建（manifest 27 files）只增加文档/截图/验收日志，运行时代码与 VM 验收的 v0.12.1 相同。标签/Release 资产保持 b3baf04；T148 与发布状态在发布后补记到 main。 |

### 备注（v0.12.1）

- T143-T147 是真实管理员 Windows 11 VM 验收：VMware Workstation 17.6.3，4 vCPU/4GB，Windows 11 Pro 26H2 en-US，UAC 默认开启；UAC 由用户在 VMware 窗口中点击批准（不是脚本绕过）。宿主机只临时启动 VMware Authorization Service，验收后恢复为 Disabled；宿主机自身未部署产品、未写任务。
- VM 限制：26H2 ISO 在该 VMware 的 EFI 下 CD 引导超时，使用 BIOS/MBR；Windows 安装在 D:（C: 为引导分区），因此 Program Files 解析为 D:\Program Files\WinUpdateLock、ProgramData 为 D:\ProgramData\WinUpdateLock；这也验证了非 C: 系统的受信任 Program Files 解析。干净首装使用含 Settings OK 的 v0.12.1 中间构建 SHA-256 DA897BEAA53834FCDAF9C789E0E2EAC719490B0EB368F0E7E3572E100426FC84；旧版升级、启动器测试与运行目录卸载使用加入 ASCII 快捷方式修复的下一构建 SHA-256 FA683C1EF12768EEEE9F1AC9D67D73E60BFE9D15EAD24769B96968FCEB6C19C0；最终发布构建仅增加文档/截图。
- 未在 VM 中执行：代码签名/自更新签名验证、标准用户代输管理员凭据、多管理员/多用户、旧 v0.11.x tag 自动更新真实客户端、中文区域下旧中文快捷方式实际创建/迁移（仅隔离测试）、Windows Update 锁定/更新/安装流程、Startup/Reminder 迁移后真实触发执行、自更新联网下载与重启、多显示器/DPI。旧版 v0.11.2 在英文 Windows 无法创建其硬编码中文名快捷方式，已记录为旧版限制；新版本已修复新装/保存的 ASCII 兼容并保留旧名识别。
- T148（最终 v0.12.1 构建/发布资产验证）已记录如上；VM 验收使用 27-file manifest 的中间构建，最终发布构建 manifest 为 45 files（增加 docs/截图/验收日志），发布资产已验证；Runtime 代码与验收构建相同。
- T153（v0.12.2）最终发布构建为 77-file manifest；T154/T155 使用 63-file 构建 E712816F…，发布构建仅增加文档/截图/日志，运行时代码相同；T153 已在发布后补记到 main。

## v0.12.0（绿色便携版，2027-01-01）

| 编号 | 测试 | 结果 |
|---|---|---|
| T131 | v0.12.0 静态与构建校验 | Windows PowerShell 5.1：8 个产品脚本（Core/GUI/CLI/Reminder/Uninstall/Runtime + Localization/SystemTaskAction）Parser 0 错误；6 个中文脚本单 BOM，Localization/SystemTaskAction 无 BOM；T() 与 locales/en-US.json 821/821，missing=0、extra=0；Core 版本 0.12.0；README/CHANGELOG/TESTING 为 CRLF、无 BOM；tools/build-green-release.ps1 生成/校验 release-manifest.json 与绿色 zip。构建脚本生成/校验通过；最终归档在文档冻结后重新构建，SHA-256 记录在发布资产同名 .sha256 文件中。 |
| T132 | 受保护运行目录部署、重复启动与不降级 | 临时包/运行目录/ProgramData；ACL/owner/mutex/进程检查与迁移替换为桩（部署、清单和 health 逻辑为真实代码）。首次调用：Deployed=True、RuntimeVersion=0.12.0、运行目录含 UpdateLock.Core.ps1/UpdateLock.Runtime.ps1/release-manifest.json/README.en.md、Errors=0；第二次：Deployed=False、UsedExisting=True，未覆盖。另用 0.12.1 运行目录 + 0.12.0 包测试：Deployed=False、UsedExisting=True、UsedNewerRuntime=True、RuntimeVersion=0.12.1，核心版本保持 0.12.1（不降级）。未修改真实 Program Files/ACL。 |
| T133 | 旧任务与快捷方式迁移/失败回退 | 临时 Core + 假 Task Scheduler/快捷方式桩。旧 Startup（PowerShell -File 旧路径 + 额外 notepad 动作）、Reminder（直接 Execute 旧脚本）、AutoRelock（旧路径 CLI）均迁移到运行目录，额外动作保留；已迁移但 WorkingDirectory 仍旧时被修复；Set 失败时删除旧任务并产生警告（无错误）；Set+Unregister 均失败时产生错误并保留任务；Get-ScheduledTask 返回 Access denied 记错误，NotFound 跳过；迁移后读回验证动作。快捷方式归属辅助函数验证：仅目标/参数引用 UpdateLock.GUI 但名称/描述/图标均不属于本程序时返回 False，描述或名称命中且引用正确时返回 True，无引用时返回 False。未注册真实任务或改真实快捷方式。后续补测：归属函数对名为 Windows更新开关.lnk 且引用正确时返回 True、无关名称/描述/图标返回 False；Expand-UpdateArchiveSafely 对 ../evil.txt 抛出“包含不安全路径”且未在目标目录外写出文件，正常 zip 可解压。 |
| T134 | 运行中 WinUpdateLock 进程检测 | 临时启动 powershell.exe -File 假 UpdateLock.GUI.ps1、powershell.exe -File 未命名脚本、cmd.exe /c 假 Uninstall.cmd；Get-UpdateRunningAppProcesses 返回 GUI 与 cmd 两项，未返回无关脚本，也未返回当前测试进程；cmd Uninstall.cmd 被识别。测试后结束临时进程；未触碰真实任务。 |
| T135 | 迁移待重试标记、入口准备与通知门控 | 临时运行目录 + 假 Sync：注入迁移错误后 Set-UpdateRuntimeMigrationPending 写入标记；Invoke-UpdateRuntimeEntryPreparation（AppRoot=运行时）重试迁移仍失败，返回 Errors 且标记保留；改为成功后再次调用返回 Errors=0、标记清除、迁移计数保留。通知：已部署 + Errors 时包含“不要删除绿色包/重新运行”，不含“可以移动或删除”；迁移成功时才包含可删除与已迁移提示。 |
| T136 | 卸载直接删除运行目录与失败保留 | 临时包 + 运行目录 + ProgramData，隔离卸载器桩（管理员/任务/快捷方式/恢复跳过）。场景1（无任务、-KeepData）：退出码 0，运行目录被直接删除并验证，数据目录保留，绿色包目录保留，%TEMP% 未产生 WinUpdateLock-uninstall-* 清理脚本。场景2（任务卸载失败）：退出码 1，运行目录与数据目录均保留，失败明细列出，绿色包保留。场景3（从运行目录自身运行 Uninstall.ps1）：退出码 0，退出时运行目录仍存在，随后内联 EncodedCommand 约 3-10 秒内将其删除，数据目录按 -KeepData 保留，未产生 WinUpdateLock-uninstall-* 临时脚本。未使用真实任务/快捷方式/UAC。 |
| T137 | 0.12.0→0.12.1 Release 资产自更新 | 从 0.12.0 绿色 zip 解压作为运行目录；用 0.12.1 目标绿色 zip/.sha256 与假 GitHub API/Invoke-WebRequest 桩；真实 Invoke-AppUpdate、Expand-UpdateArchiveSafely、manifest/expected-version、备份、payload 复制与 runtime health 代码。结果：Installed=True、NewVersion=0.12.1、Source=release-asset，先后请求资产 zip 与 .sha256；运行目录 Core=0.12.1、release-manifest Version=0.12.1、健康检查通过、备份目录生成。未验证 GUI 进程内更新/重启与失败回滚。 |
| T138 | 绿色 zip 构建与自校验 | build-green-release.ps1 生成 release-manifest.json（27 个 payload 文件）与 WinUpdateLock-v0.12.0-portable.zip（28 个归档文件，含 manifest），顶层单文件夹 WinUpdateLock-v0.12.0；解压后逐个 canonical SHA-256 与 manifest 对照通过，无多余文件、无 .git/tools/dist；生成同名 .sha256。最终归档在文档冻结后重新构建，SHA-256 见发布资产同名 .sha256 文件。 |
| T139 | 独立审查、设计审计与残余记录 | 三位独立子代理：code-review 完成只读设计/实现审计（首次运行 UAC 信任、自更新架构、卸载 TEMP 脚本、事务/并发、任务迁移、主版本 tag 过渡、构建/双语等）；bug-hunter 完成威胁模型、9 条安全不变量、威胁目录与 P0 测试矩阵；feature-review 完成完整 README.en.md 并复更。已按报告修复：强制 manifest + canonical 哈希 + stage/runtime 校验；可信 Program Files 根；部署锁/操作锁与迁移同锁、pending 标记与启动阻断、通知门控；任务查询/WorkingDirectory/Execute/读回验证与失败回退删除；进程检测覆盖 GUI/CLI/cmd Uninstall、限制祖先排除；Reminder 守卫；autolock 优先健康 runtime + 受保护部署/应急回退；Uninstall 去掉 %TEMP% 提权脚本、包路径直接删除验证、失败保留数据/运行目录；自更新改 Release 资产/校验/受保护临时目录/回滚；SystemTaskAction 明确 DataDir 例外。残余：首次运行 UAC 仍执行未签名包代码（无代码签名）；标准用户 UAC 归属管理员账户且任务名为全机固定名；旧 v0.11.x 仍会看到 v0.12.0 tag 并可能覆盖旧 clone（未用实际旧客户端验证）；自更新在运行 GUI 中替换文件并需重启（非原子切换/无签名）；Startup/Reminder 不取部署锁的极短替换窗口；直接启动 runtime 不做全量健康扫描；真实管理员/UAC、Program Files 首装/ACL、任务注册迁移未在干净管理员 VM 验收。最终复验：bug-hunter 发现 PSModulePath/系统路径高项，按 T141 修复后复验为 RESOLVED（无剩余阻塞）；code-review 复验发现 explorer.exe 误用 System32（该目录不存在 explorer.exe），已改为 GetFolderPath(Windows) 并重新构建；最终 manifest/BUILD 见 T138 与发布资产。 |
| T140 | 发布资产与仓库标签验证 | 2027-01-01 发布后验证（发布时 tag v0.12.0 / main commit 9757f89；本行在发布后补记到 main，标签与发布资产仍对应 9757f89）：GitHub Release id 506314482，tag v0.12.0（annotated tag be79fe3 → commit 9757f89），draft=False、prerelease=False；资产 WinUpdateLock-v0.12.0-portable.zip（736409 bytes）与 .sha256（102 bytes）均为 uploaded；从发布页公开下载 zip 复算 SHA-256=0305C9A5CCF4D21EFEDD182C366BAC2100126B115C568E782AFBD74B3511FA15，与 .sha256 资产及本地一致；发布正文含双语文档与资产哈希；GitHub topics 已设置（windows-update, windows-11, windows, powershell, winforms, portable, portable-app, security, privacy, system-administration, desktop-app, localization, chinese, english）；描述与 homepage 已更新指向 Releases。未执行真实 UAC/Program Files 首装。 |
| T141 | 提权链模块/系统路径环境加固（PSModulePath 劫持） | 新鲜 Windows PowerShell 5.1：把含假 ScheduledTasks 模块的临时目录置于 PSModulePath 首位。未加载 Core 的对照进程自动加载假模块并写标记（CONTROL_MARKER=True）；加载 Core 后 PSModulePath 被收紧为 System32\WindowsPowerShell\v1.0\Modules 与 Program Files\WindowsPowerShell\Modules，假模块未加载、无标记（CORE_MARKER=False），Get-ScheduledTask 仍从系统模块加载。静态检索产品 .ps1 不再使用 $env:SystemRoot/$env:ProgramFiles；PowerShellExePath、schtasks、cmd、shutdown 使用 Environment.SystemDirectory；explorer 使用 GetFolderPath(Windows)（System32 下不存在 explorer.exe）；.cmd 启动器在启动 PowerShell 前写入系统 PSModulePath（并保留 Core 再次收紧）。未执行真实 UAC；.cmd 初始启动仍使用 %SystemRoot%，若以管理员身份直接运行 .cmd 且持久用户环境已被篡改，属于 UAC 同用户信任边界；已写入 README/README.en 限制。 |

### 备注（v0.12.0）

- 全部新测试使用临时副本、临时 ProgramData/运行目录和桩；没有修改真实 C:\Program Files、真实计划任务、真实快捷方式、真实 Windows 更新状态或执行真实 UAC/UAC 提权。真实管理员/UAC、Program Files 首装/ACL、真实任务迁移、旧 v0.11.x 自更新/卸载和多用户场景仍需在一次性管理员 VM 验收。
- 首次运行信任：v0.12.0 绿色包未签名；release-manifest/哈希校验针对包内完整性，不是发布者认证。该限制已写入 README/README.en/RELEASE_NOTES；代码签名与自更新签名校验延后。
- 旧 v0.11.x 客户端仍会查询 tags 并看到 v0.12.0；其源码包更新可能写入旧 clone，之后重启会由新入口部署/迁移。推荐直接下载绿色包；旧版本升级前的风险窗口未被新版消除。未在本轮用真实 v0.11.2/v0.11.3 客户端执行完整自动更新测试。
- 运行时部署/迁移失败会阻断启动并保留 runtime-migration-pending.json；修复或重跑绿色包后重试。无法迁移的旧任务/快捷方式会在 fallback 中删除并警告；需要时在设置中重新启用。
- 未实现：Authenticode/代码签名、签名 manifest、original-user 捕获与 per-user 任务名、稳定 shim/版本化 runtime 目录、Startup/Reminder 部署互斥、直接 runtime 启动全量健康检查、自更新 GUI 等待退出后由新包入口部署。以上为已知残余，不声称已解决。
- 版本/资源：0.12.0，821 条英文资源；绿色包与标签源码均包含 release-manifest.json。
- 提权链环境：Core 在任何 PowerShell 模块自动加载和自提权之前把 PSModulePath 收紧为系统模块目录；系统二进制路径改用 Environment.SystemDirectory 或已知文件夹，.cmd 启动器也预先清理 PSModulePath。未签名的首次运行包仍由 UAC 授权；同用户中完整性进程若持久篡改用户环境变量（例如 .cmd 初始 %SystemRoot% 或 ProgramData 覆盖，后者另有所有者/ACL 校验）仍属于 UAC 同用户信任边界，未声称完全消除。

## v0.11.3（未单独发布，包含于 v0.12.0，2027-01-01）


| 编号 | 测试 | 结果 |
|---|---|---|
| T112 | CLI 超时守护绕过全机操作锁与锁竞争（首轮） | Windows PowerShell 5.1，临时脚本/ProgramData，管理员检查替换；测试副本的 Invoke-Lock/Remove-UpdateWatchdog 替换为仅写标记的桩，Core 副本的全机互斥量改为唯一测试名。持有测试互斥量的子进程 HOLDER_ACQUIRED=True；autolock 在 0.8 秒内到达桩（AUTOLOCK_MARKER=True），未等待该互斥量；同时执行的 lock 未到达桩（LOCK_BLOCKED_MARKER=False，输出冲突提示），holder 释放后 lock 到达桩（LOCK_FREE_MARKER=True）。未修改 Windows 更新状态、计划任务或真实 ProgramData。 |
| T113 | 设置字段级合并与跨进程并发 | 临时 ProgramData；依次用 Save-AppSettingsPatch 修改 CloseToTray、Theme、Language、ReminderDay/ReminderTime，每步其他字段保留；ReminderDay=99 被拒绝且文件不变。两个并发 PowerShell 5.1 进程各 30 次写入不同字段组（间隔 15 ms）；最终 settings.json 同时保留 CloseToTray=True、Theme=dark、ReminderDay=3、ReminderTime=05:15，未出现整份快照互相覆盖。 |
| T114 | 语言/主题/未保存确认回归（v0.11.3） | 临时 GUI 副本（临时 ProgramData、管理员检查替换、测试专用单实例互斥/事件名、注入定时器）重跑 direct/same/dirty-no/dirty-yes/theme-direct 五模式，均 pass=True。在新的 250 ms 语言防抖下，direct 仍自动保存 Language=en-US 并重启（新进程打开英文设置窗口，ReminderDay=7、ReminderTime=09:30 保留）；same（zh-CN→system）只保存偏好不重启；dirty-no 选“否”保留语言和其他未保存更改；dirty-yes 选“是”只保存语言并重启，未保存的提醒日期丢弃；theme-direct 先保存 dark 主题再切语言，不误报并保留 dark。确认框“否/是”通过 Win32 BM_CLICK 点击指定按钮 ID 验证，未按 Enter 验证默认焦点，也未做物理鼠标点击。 |
| T115 | data-dir.json 警告语言跟随设置 | 临时 settings.json 预置 Language=en-US 且 data-dir.json 指向相对路径，Core 加载后警告文本为英文；将 Language 改为 zh-CN 后同一场景的警告文本为中文，说明加载后重新本地化生效。 |
| T116 | 目录联接/物理路径与日志安全 | 临时真实目录与目录联接；Resolve-UpdatePhysicalPath 对真实目录和联接返回相同物理路径；不存在子路径的 Test-UpdatePathUnder 也正确解析；Move-UpdateLogFile 在源目录目标与联接目标指向同一物理文件时直接返回，日志仍存在且内容不变；Test-UpdateDirectoryHasReparsePoint 能检测子目录联接。测试还确认路径包含性检查已使用物理路径。 |
| T117 | 任务枚举完整性与恢复校验 | 非管理员、临时 ProgramData：Get-BaselineTaskSnapshot 与 Get-TaskSnapshot 对当前系统返回完整性 True；用函数覆盖模拟枚举不完整后，Get-OverallState 从 Locked 变为 Mixed，自检加入“无法完整枚举 Windows 更新任务，状态判定可能不可靠。”；Test-UpdateRestoreComplete 在无备份且系统仍锁定的当前状态下返回 Success=False，列出服务 ACL/启动类型/策略问题，未出现异常。 |
| T118 | 卸载 -DataPath 校验与更新模式目录保护 | 以临时 ProgramData 直接运行 Uninstall.ps1 -DataPath C:\Windows\System32（非管理员；校验在 UAC 前）得到错误并以 LASTEXITCODE=1 退出，未触发 UAC；Set-UpdateLogDirectory 在更新模式标记存在时抛出更新会话拒绝错误，未修改设置；操作锁在函数返回/错误路径的释放由 finally 结构保证。 |
| T119 | v0.11.3 收尾静态校验 | Windows PowerShell 5.1：7 个产品脚本 Parser 0 错误；Core/GUI/CLI/Reminder/Uninstall 单 BOM=True，Localization/SystemTaskAction BOM=False；AST 提取的 T() 字面量键=755、locales/en-US.json=755、missing=0、extra=0；Core/GUI 版本 0.11.3，README 当前版本 v0.11.3 且英文资源 755 条，CHANGELOG/TESTING 均含 v0.11.3 节；文档均为 CRLF、无 BOM；无重复 BOM。静态校验未修改系统。 |
| T120 | 独立专项审查与复审 | 三名独立子代理分别做代码审查、功能审查和缺陷猎手审查。首轮确认并在第一轮修正中处理的旧问题包括：autolock 被操作锁阻塞、CLI 锁变量冲突、日志经联接/别名移动、shutdown 参数与退出码、自动重启部分成功判定、早期数据目录警告语言、drive-relative 指针、英文标点混杂、确认框默认按钮等。复审报告的新增/残留问题包括：管理员态所有者校验仍信任当前用户且默认指针目录未收紧（高）、autolock 预删守护任务且与卡死作业/共享 SYSTEM 辅助任务存在风险（高）、data-dir.json 与 -DataPath 接受 ProgramData/Users/Public 等共享根或父目录且未查祖先联接（高）、备份中额外服务不恢复、卸载恢复校验对 Windows 任务自然变化误报、设置保存无改动仍重放系统副作用、任务枚举额外读取与自检二次枚举漏记完整性、语言防抖/取消/保存交互、LogDir 根相对路径、schtasks 经 PATH、恢复校验任务快照解包与策略空值比较等。对应修正与测试见 T121-T129。第三轮复审进一步报告：共享/系统已知文件夹（Common* 与 Users\Default）保护缺口、无有效备份/空任务列表时卸载任务校验缺口、正常 Invoke-Lock 部分失败仍删除守护任务、提醒组局部修改使用旧控件值且无改动保存不刷新内存、语言防抖与诊断跳转/副作用失败重启边界、-DataPath 在真实提权下的所有者要求、非管理员上下文的任务可见性等。对应修正、扩展测试与残余记录见 T130。Start-UiJob 仍对所有 GUI 后台作业（含只读 appcheck）持全机操作锁，属于已知可用性取舍，并不是已修复项。 |
| T121 | 路径白名单、所有者信任、LogDir 与恢复服务集合 | 临时 Core 副本/ProgramData，非管理员。Test-AppDataPointerPathAllowed：C:\ProgramData、C:\Users、C:\Users\Public、C:\Windows、AppRoot 父目录均 False；临时子目录 True；经目录联接的子目录和联接本身 False；不存在的合规子路径 True。模拟管理员态（IsElevatedProcess=True）：当前用户所有文件被拒绝，Administrators 所有的真实 C:\ProgramData\WinUpdateLock 被接受；非管理员态当前用户文件被接受。Read-AppSettings 对根相对 LogDir 回退数据目录，盘符绝对与 UNC 保留。可信备份服务集合包含 BITS 与 dot.name，包含路径分隔符/危险字符的名称被过滤。 |
| T122 | 重解析点数据树与物理路径 | 临时 Core：联接、联接子目录及数据树调用 Test-AppPathHasReparsePoint / Test-UpdateDirectoryHasReparsePoint 均为 True；Protect-UpdateDataDirectoryTree 对联接抛出“程序数据目录包含符号链接或目录联接，已停止使用”；Test-UpdatePathUnder 对经联接与真实路径互判为同一物理路径。非管理员对真实目录设置 ACL 因无法把所有者设为 Administrators 而失败，属于预期权限限制；未用于产品判定。 |
| T123 | 卸载恢复校验：任务/服务漂移与真实遗留 | 临时 Core，桩备份/策略/任务/服务；六场景：额外禁用任务 + 备份额外服务 BITS 已消失 → Success=True；备份中原本启用的任务当前仍禁用 → Success=False（任务仍处于禁用状态）；备份任务被 Windows 移除 → Success=True；基线服务 Start=4 → False；备份额外服务 BITS Start=4 → False；任务枚举不完整 → False（含枚举不完整问题）。测试同时覆盖策略空值比较与任务快照解包；未执行真实卸载或系统服务修改。 |
| T124 | autolock 最终路径：正常、应急与失败回退 | 临时 CLI/Core 副本（管理员检查替换、唯一测试互斥量；Invoke-Lock、Invoke-WatchdogEmergencyLock、Remove-UpdateWatchdog、Write-AppLog 替换为日志桩）。互斥量空闲：仅 NORMAL_LOCK；由驱动进程持有：仅 EMERGENCY_LOCK；正常桩抛错且空闲：NORMAL_LOCK → 失败日志 → EMERGENCY_LOCK；正常与应急均抛错：相同两次调用并出现异常，四种场景均未出现 REMOVE_WATCHDOG。空闲与失败路径结束后操作锁可再次获取；未执行真实服务/策略/任务操作。驱动未记录退出码。 |
| T125 | 应急上锁函数成功/失败边界 | 临时 Core 桩服务/策略/ACL：全部基线服务 Start=4、ACL 锁定、策略=1 时，应急函数不抛错并各调用一次 Remove-UpdateWatchdog / Clear-UpdateModeMarker；模拟 wuauserv ACL 未锁定时抛出“超时守护应急上锁未完成，等待重试: wuauserv: 服务键 ACL 未锁定”，且不删除守护任务、不清除更新模式标记。 |
| T126 | 守护任务触发器与动作 | 临时 Core，预加载 ScheduledTasks 模块后把 Register-ScheduledTask 替换为捕获桩；调用 Register-UpdateWatchdog -Minutes 30：任务名 WinUpdateLock-AutoRelock，触发器 MSFT_TaskTimeTrigger，Repetition.Interval=PT5M、Duration=P1D，MultipleInstances=IgnoreNew，ExecutionTimeLimit=PT10M，动作参数含 -Action autolock -NoPause。未注册真实计划任务。 |
| T127 | 设置保存：无改动、副作用门控与字段合并 | 临时 GUI 副本 + 临时 ProgramData + 注入定时器；启动项/启动器/提醒副作用函数换为日志桩、Restart 换为记录桩；使用真实设置窗口与保存按钮。S0 无改动保存：设置文件哈希不变、无副作用；S1 仅 CloseToTray：只写 CloseTray=true，无副作用；S2 启用提醒并改日期 17：只调用 Enable-UpdateReminder 17 09:30，文件 Day=17；S3 仅启动器 public：只调用 Set-UpdateDesktopLauncher public；S4 仅登录启动：只调用 Enable-UpdateStartup；S5 先点深色主题再保存：文件 Theme=dark，无副作用；S6 外部会话把 ReminderDay 改成 15 后仅改 CloseToTray 保存：文件保留 Day=15、CloseTray=true，无提醒副作用。全部通过；未改真实计划任务、启动项或快捷方式。 |
| T128 | 语言防抖窗口内取消/保存 | 同一临时 GUI：初始 Language=zh-CN；在 250 ms 防抖窗口内选 English 后立即点取消（R3），以及选 English 后立即点保存（R4），均保存 Language=en-US 并请求自动重启（Restart 记录桩），无其他系统副作用；R3 不再因快速取消丢失选择。未启动真实重启后进程。 |
| T129 | 数据目录迁移与设置锁串行化 | 临时 Core/ProgramData、唯一互斥量；子进程先持有设置锁，再调用 Set-UpdateDataDirectory（内部迁移函数替换为桩）：约 5.03 秒后抛出“无法获取设置写入锁。”，内部迁移调用 0 次，操作锁已释放；释放设置锁后再次调用成功并在持有两把锁的情况下进入内部函数 1 次。验证了操作→设置锁顺序和失败释放；未执行真实数据迁移。 |


| T130 | 第三轮复审后的修正验证与收口 | 临时副本/桩验证（未触碰真实系统）：(1) 已知文件夹：在临时 ProgramData 环境下，C:\ProgramData\Microsoft\Windows\Start Menu、Programs/Startup/Administrative Tools、Templates、OEM Links、Users\Public\Desktop/Documents、Users\Default 及其子路径均被 Test-AppDataPointerPathAllowed 拒绝；ProgramData、Public、临时 TEMP 下专用合规子目录仍允许。(2) 卸载校验：无有效备份或备份任务列表为空且当前任务禁用 → Success=False；无备份且全部任务 Ready → True；有非空任务备份且存在额外禁用任务 → True。(3) 使用真实 Invoke-Lock + 写操作桩：任务禁用失败或服务键 ACL 失败导致最终状态 Mixed 时，不删除守护任务、不清除更新模式标记，并抛出可识别错误；CLI autolock 记录失败后转入应急桩；最终状态 Locked 时正常删除守护/清标记。(4) 应急上锁扩展验证：额外服务 Start 未禁用/ACL 未锁、基线服务仍运行、SCM StartType 非 Disabled、服务缺失均抛错且不删除守护/不清标记；全部目标通过才清理。(5) 无备份 Invoke-Unlock：任务枚举不完整时在修改前抛出；枚举完整时只取一次快照并完成恢复。(6) GUI：S7 外部 ReminderDay=15 后仅改提醒时间为 10:30，文件保持 Day=15/Time=10:30 且副作用为 EnableUpdateReminder 15 10:30；S8 外部改 Day=15 后无改动保存，文件哈希不变、无副作用、内存刷新为 Day=15；S9 语言已保存但启动器副作用抛错，错误提示含语言重启说明，取消后仍请求重启；D1 防抖窗口内选语言后立即点诊断，先保存语言并请求重启，诊断未打开；D2 已保存语言待重启时点击诊断，直接关闭设置并请求重启、不进入诊断确认；S0-S6、R3、R4 回归全部通过。(7) 文档、资源 755 键、T119/T120/T130 与未推送/未签名声明一致。残余/限制：Start-UiJob 仍对只读 appcheck 持操作锁；真实 UAC 下 -DataPath 目标需 Administrators/SYSTEM 所有；非管理员任务可见性需管理员环境复验；应急上锁按设计不处理任务；Enter-UpdateMode 第二快照守卫仅由代码审查覆盖、未单独桩测。 |

### 备注（v0.11.3）

- 全部测试使用临时 GUI/脚本副本和临时 ProgramData，未触碰真实 C:\ProgramData\WinUpdateLock、Windows 更新服务/策略或计划任务。真实管理员/UAC 提权、管理员 ACL 收紧、真实计划任务注册、真实服务/ACL 写入、真实卸载和真实数据迁移均未执行；相关结论由代码审查、IsElevatedProcess 仿真与隔离测试覆盖。
- v0.11.3 收尾写版本号时曾产生 Core/GUI 双 BOM；独立审查发现后移除第二个 BOM，最终 Windows PowerShell 5.1 Parser 检查为 0 错误且无重复 BOM。最终版本/语言键/收尾校验记录见 T119。
- 首轮 T112 的 autolock 行为已在独立复审后调整为 T124 的最终路径（先尝试操作锁，忙时应急上锁）；T114 的 250 ms 防抖测试保留，关闭设置时提交与快速取消见 T128；恢复校验漂移场景见 T123。
- 确认框默认按钮改为“否”通过代码审查与控件参数核对；现有自动测试只点击了指定按钮 ID，未验证 Enter 默认焦点行为。语言测试通过注入定时器触发真实控件事件，不是物理鼠标或键盘输入。
- 第三轮修正的验证：见 T130（含已知文件夹、无备份任务校验、真实 Invoke-Lock 最终状态守卫、应急上锁扩展校验、解锁前任务快照预检、S7/S8/S9/D1 GUI 场景）。
- 已知限制：Start-UiJob 对只读 appcheck 也持全机操作锁；真实 UAC 下 -DataPath 目标必须是 Administrators/SYSTEM 所有；非管理员上下文的任务枚举可见性不能代表生产管理员环境；应急上锁按设计不处理更新任务。
- v0.11.3 尚未推送、未打 tag、未创建 GitHub Release；代码签名发布仍因缺少可用证书与签名工具而延后。软件自身更新未校验签名。

## v0.11.2（已发布，2027-01-01）

| 编号 | 测试 | 结果 |
|---|---|---|
| T107 | 语言选择无需保存并自动重启 | Windows PowerShell 5.1，临时 GUI 副本（临时 ProgramData、管理员检查替换、测试用唯一单实例互斥/事件名、设置自动打开）；settings.json 预置 Language=zh-CN、Theme=light、ReminderDay=7、ReminderTime=09:30。注入定时器将真实设置窗口的 LanguageCombo.SelectedIndex 设为 2（English），全程未点击保存。旧进程退出（oldPid=18620，oldProcessExited=True），新进程 1 个并自动打开设置，窗口标题为 WinUpdateLock Settings（英文）；settings.json 读回 Language=en-US，Theme=light、ReminderDay=7、ReminderTime=09:30 不变；promptFound=False。 |
| T108 | 实际语言未变化时不重启 | 同一临时 GUI，Language=zh-CN、目标为“跟随系统”（SelectedIndex=0）。本机 GUI 进程的跟随系统解析为 zh-CN，因此实际语言未变化。结果：oldPid=21412 仍在运行（oldProcessAlive=True），newProcessCount=0，promptFound=False；settings.json 的 Language 保存为 system，ReminderDay=7、ReminderTime=09:30 未变。未弹出确认框，也未自动重启。 |
| T109 | 其他未保存更改的确认路径 | 同一临时 GUI，Language=zh-CN、ReminderDay=7；定时器先把 ReminderDay.Value 改为 17，再选择 English。确认框出现后通过 Win32 BM_CLICK 点击对应按钮：选“否”（IDNO=7）时 oldPid=2240 仍存活、newProcessCount=0、promptClosed=True，settings.json 仍为 Language=zh-CN、ReminderDay=7；选“是”（IDYES=6）时旧进程退出（oldPid=18008）、新进程 1 个且设置窗口标题为 WinUpdateLock Settings，settings.json 为 Language=en-US、ReminderDay=7（未保存的 17 按提示丢弃）。两条路径均 promptFound=True、promptButtonClicked=True。 |
| T110 | 主题即时保存与语言切换联动 | 同一临时 GUI，初始 Language=zh-CN、Theme=light；定时器先点击深色主题单选（与真实 CheckedChanged 路径一致，主题即时保存），再选择 English。结果：未弹确认框，旧进程退出（oldPid=5568），新进程 1 个且标题为 WinUpdateLock Settings；settings.json 读回 Theme=dark、Language=en-US，ReminderDay=7、ReminderTime=09:30 保留。主题已即时保存，不按未保存更改处理。 |
| T111 | v0.11.2 收尾校验 | Core、GUI、CLI、Reminder、Uninstall、SystemTaskAction、Localization 七个产品脚本 Parser 0 错误；五个含中文产品脚本 BOM=True，Localization/SystemTaskAction 为 ASCII 无 BOM；语言源键=字典键=698，missing=0、extra=0；版本一致：Core=0.11.2、GUI 头文件=0.11.2、README 当前版本=v0.11.2，CHANGELOG/TESTING 含 v0.11.2 节。测试只使用临时 GUI 副本和临时 ProgramData，未触碰真实 C:\ProgramData\WinUpdateLock。 |

### 备注（v0.11.2）

- 本轮在可写克隆上用临时 GUI 副本验证：复制产品脚本/资源到临时目录，替换管理员检查，改用测试专用单实例互斥与 Show 事件名，并通过注入的定时器打开设置；所有测试数据在临时 ProgramData 根，测试进程结束后已清理，真实 ProgramData 与 Windows 更新状态未被改动。
- 语言选择通过真实 LanguageCombo.SelectedIndexChanged 事件触发，没有物理鼠标点击，也没有点击保存；重启后的新进程由同一临时 GUI 启动，其设置窗口因测试钩子自动打开，用于确认新语言实际生效，测试结束后结束。
- 测试期间发现新增确认框最初使用的 MessageBoxDefaultButton.No 不是有效枚举值（实际值为 Button1、Button2、Button3）；已改为 Button2（默认选中“否”）并重新执行 T109。T107-T110 的最终结果均来自改后的版本。
- T108 在本机 GUI 中“跟随系统”解析为 zh-CN，因此从 zh-CN 切到跟随系统是实际语言不变的路径；其他系统语言未在本机测试。T109 的“是”路径只保存语言，提醒日期等未保存更改按确认框说明丢弃；若用户希望保留这些更改，需先选“否”、点击保存后再切换语言。
- 主题已即时保存，因此在 T110 中不再触发未保存确认，并在语言保存时被保留。未保存确认的默认按钮为“否”；按钮通过 Win32 BM_CLICK 验证，确认框文本与按钮文字由系统语言绘制。

## v0.11.1（未发布，2027-01-01）

| 编号 | 测试 | 结果 |
|---|---|---|
| T104 | 主题点击立即生效并自动保存 | 隔离临时 GUI（临时 ProgramData、管理员检查替换）打开设置：注入定时器将主题单选设为选中，与鼠标点击走同一 CheckedChanged 路径；无需点击保存，设置窗口立即变为所选主题，临时 settings.json 的 Theme 立即更新（light→dark 与 dark→light 均输出 clickedTheme=dark / clickedTheme=light）。一次 zh-CN 执行后读回 settings.json：Theme=dark，ReminderDay=1、ReminderTime=10:00、Language=zh-CN 未变。临时加 Stopwatch 测量的一次点击（含保存设置与重绘）约 305.3ms。 |
| T105 | 深色主题月提醒数字与英文布局 | 150% DPI、临时设置窗口：日期/小时/分钟 NumericUpDown 不再在提醒未勾选时被禁用，文字使用深色主题 Text 颜色，深色截图可见 1、10、0。英文窗口修复前运行时 bounds：Monthly 标签 X=51、Width=85（Right=136），ReminderDay X=111、Width=90，重叠 25px，日期数字被遮挡；提醒行改为在缩放到当前 DPI 后按本地化标签实际宽度重排，最终中文/英文设置截图均显示日期与时间。 |
| T106 | v0.11.1 收尾校验 | Core 版本=0.11.1、GUI 头文件=0.11.1、README 当前版本=v0.11.1、CHANGELOG/TESTING 含 v0.11.1 节；所有产品脚本 Parser 0 错误，五个含中文产品脚本 BOM=True，Localization/SystemTaskAction 为 ASCII 无 BOM；语言源键=字典键=697，missing=0、extra=0。主题点击与深色提醒截图使用临时数据，未触碰真实 C:\ProgramData\WinUpdateLock。 |

### 备注（v0.11.1）

- 主题点击测试通过注入定时器调用真实设置控件的 CheckedChanged 路径，不是物理鼠标点击；另用停止计时观察点击到保存/重绘耗时。主题点击后自动保存是由真实 Save-AppSettings 与 Update-UiTheme 执行，不需要点保存。
- 主题即时保存意味着点击主题后再点“取消”不会回滚主题；其它设置仍按原保存/取消语义，界面工具提示和 README 已说明。
- 月提醒的日期/时间字段现在在提醒关闭时也可预先编辑；保存时仍由提醒复选框决定是否创建/更新计划任务。先前的“提醒关闭就禁用字段”行为被移除，以解决深色主题下系统禁用文字对比不足的问题。
- 本轮围绕深色主题与主题交互，没有重新验证作业取消、互斥或 DPI 动态切换；这些功能的测试见 v0.11.0 节。README 旧版窗口截图未重拍；真实 ProgramData 未被用于测试。

## v0.11.0（未发布，2027-01-01）

| 编号 | 测试 | 结果 |
|---|---|---|
| T97 | 语言资源、设置与语言切换 | Windows PowerShell 5.1：AST 提取的五个脚本 T() 字面量键 696 个，locales/en-US.json 696 个，missing=0、extra=0；六个产品脚本 Parser 0 错误且含中文字面量的脚本均为 UTF-8 BOM。wul-lang-test.ps1（临时 ProgramData + settings Language=en-US）：language=en-US、setting=en-US；T 查询匹配；Show-Help 输出无汉字；帮助包含 UpdateLock.Localization.ps1 与 locales\en-US.json；默认 Language=system；切换 zh-CN/en-US 的 T 查询、Save/Read Language=en-US、非法 xx-YY 被拒绝。 |
| T98 | 语言保存与 GUI 自动重启 | 隔离临时 GUI 副本（临时 ProgramData、替换管理员检查，无真实系统写入）打开设置并保存 Theme=light、ReminderDay=17、ReminderTime=23:45、Language=en-US。stdout 记录“设置已保存。”；临时 settings.json 读回相同四项；旧 GUI 窗口消失（进程退出），随后新启动同一临时 GUI 的 PowerShell 进程（PID 21460，测试后已结束）。实际生效语言变化后的自动重启路径有效。 |
| T99 | 高 DPI 界面（150%） | 当前显示器物理 1920×1200、缩放 150%（GetDpiForWindow=144）。加载 WinForms 前设置 Per-Monitor V2 后：主窗体 ClientSize 760×632 → 1140×948（窗口 1162×1004）。主窗口浅色中文/英文、设置中文/英文、数据与历史英文（含种子日志）、诊断与修复英文、更新选择英文、更新通知英文均截图检查，未见裁剪或重叠；窗口尺寸分别约 1162×1004、982×986、982×929、1072×956、952×701、892×770。英文数据与历史说明文本换行后默认目录行不再被覆盖（自适应高度使窗口由 881 增至 929）；更新通知英文“Open download URL”按钮加宽后可完整显示；主窗口头部图标使用 256px 源帧。全部截图使用临时 ProgramData/临时数据，未触碰真实 C:\ProgramData\WinUpdateLock。 |
| T100 | 动态 DPI 缩放函数模拟 | 从最终 GUI 抽取真实缩放函数：144 DPI 初始缩放一次（760×632 → 1140×948），重复初始化不再缩放；模拟移动到 168 DPI 调用 Update-UiFormDpi 后 ClientSize=1330×1106、缩放 1.75；再调用 UiTimer 使用的 Update-UiOpenFormDpi，按实际 GetDpiForWindow=144 缩回 1140×948、state Dpi=144。当前仅一台显示器，真实多显示器移动未测。 |
| T101 | 全机互斥与会话隔离 | 临时 ProgramData：SessionId=1、SID S-1-5-21-...-1001；Get-UpdateSessionRuntimeDir 与 GUI Update-GuiRuntimeFilePaths 生成 ...\runtime\session-1-S-1-5-21-...-1001\，7 个 gui-*.json 全部位于该目录内（allUnderSessionDir=0）。跨 PowerShell 进程：持锁进程持有 Global\WinUpdateLock-Operation-v1 时第二个进程 Enter-UpdateOperationLock 返回 tryAcquired=False；释放后返回 True。Start-UiJob 临时测试：正常路径 Completed、marker=True、状态 Ok=True，作业结束后锁可立即获取；父进程持锁时后台作业状态 Ok=False，错误文本为“Another Windows session is performing a Windows Update operation. Try again later.”。CLI 与卸载的锁接入经代码检查；测试未执行真实 Windows Update 或解锁操作。 |
| T102 | 后台作业取消/超时/恢复 | 从 GUI 抽取真实 Start-UiJob、Check-UiJob、Request-UiJobCancel、Stop-UiJobHostProcess、Start-UiRecoveryJob 等函数，使用假 Core 与唯一测试互斥量：① 1 秒超时 → busy=False，提示“软件更新检查已超时。”；② 用户取消 → busy=False，提示“软件更新检查已取消。”；③ Thread.Sleep(30000) 模拟不可中断作业，宽限期 2 秒后作业宿主被强制结束，busy=False；④ query 1 秒超时 → 自动启动 recovery 作业并提示“后台任务已超时，已自动恢复 Windows 更新锁定状态。 更新查询未完成。”。测试中 T 使用桩函数，因此消息为中文测试键；真实英文界面由 T97/T99 覆盖。 |
| T103 | 收尾校验 | 最终 Core/GUI/CLI/Reminder/Uninstall/SystemTaskAction Parser 全部 0 错误；五个含中文产品脚本 BOM=True，Localization/SystemTaskAction 为 ASCII 无 BOM。语言源键=字典键=696，missing=0、extra=0；版本引用一致（Core 0.11.0、GUI 头文件 0.11.0、README 当前 v0.11.0，CHANGELOG/TESTING 新增 v0.11.0 节）。最终主窗口英文 150% 截图 1162×1004，页脚显示 v0.11.0。 |

### 备注（v0.11.0）

- 测试均在可写克隆 E:\deep seek\win-update-lock-next 上进行；所有测试脚本、隔离 GUI 副本、临时程序数据根和截图都在临时目录。真实 C:\ProgramData\WinUpdateLock 未被用于测试；窗口/截图测试使用临时 ProgramData，作业测试使用假 Core 或抽取的真实函数。
- 字面量翻译键从 Core/GUI/CLI/Reminder/Uninstall 五个脚本的 AST 中按 T() 调用提取；保留为逻辑值的两个更新类别正则和快捷方式文件名不受影响。T() 对未收录文本会回退原文；当前覆盖为 696/696。
- 语言自动重启测试在临时 GUI 中通过真实设置窗口保存按钮触发；重启后的新进程只用于验证启动，随后结束。测试中发现过一次测试副本因脚本漏 BOM 导致 Core 解析失败，最终所有 .ps1 已复核：五个含中文产品脚本带 BOM 且 Parser 0 错误；该问题不属于产品的运行路径。
- DPI 测试环境只有一台 1920×1200、150% 缩放的显示器。主 UiTimer 的显示器 DPI 轮询用模拟 DPI 值调用实际缩放函数验证，没有在真实多显示器间移动窗口；字体在显示器间移动时的最终渲染未单独抓图。手工缩放使用 Form.Scale 并额外缩放 CardPanel/FlatButton 自定义属性，字体点值由进程 DPI 感知在物理 DPI 下渲染。
- 作业取消测试确认异步 Stop-Job 和宽限期后强杀宿主可用；没有人为中断真实 Windows Update 安装 COM 调用，也未执行卸载/真实 Windows 更新。恢复作业使用 Core 的 Invoke-Lock 并在假 Core 路径下写完状态；真实锁定状态未改变。
- 全机互斥测试使用实际 Global\WinUpdateLock-Operation-v1 和临时工作目录，跨进程持锁 12 秒验证竞争；没有同时运行另一个交互式 Windows 用户会话，会话隔离以当前 SessionId/SID 下的路径生成和文件归属验证，真实多会话并发未做端到端测试。
- GUI 作业取消与 T102 的测试为隔离函数测试，未通过真实鼠标点击安装/取消流程；界面上的取消按钮位置和确认路径由代码检查，T99 的英文界面截图覆盖了对话框布局。高 DPI 的项目截图保存在临时目录；README 的旧版窗口截图未在本轮重拍。
- 本轮英文布局修复（数据与历史的自适应高度、更新通知按钮加宽）在 150% 下复测；125%/175% 缩放和其它 Windows 版本未逐一验证。代码签名发布未实现，仅完成简体中文与 English 两种语言。

## v0.10.0（未发布，2027-01-01）

| 编号 | 测试 | 结果 |
|---|---|---|
| T91 | 自定义数据目录：指针解析、校验与失败保护 | 非管理员、临时 ProgramData：无指针时 DataDir 为默认路径；写入指向已存在自定义目录的 data-dir.json 后，新 PowerShell 5.1 进程解析 DataDir=自定义目录、IsCustom=True、无警告；相对路径指针被忽略并回退默认（输出 WARN）；指向不存在目录的指针保留自定义路径并警告“自定义数据目录不可用”，此时 Initialize-AppData 抛出含目录和 data-dir.json 恢复说明的错误。非管理员、临时 ProgramData、无效指针回退默认时，Get-LockSelfCheck 返回的问题中包含“数据目录引导异常”一项。临时目录测试的 10 类非法目标全部被拒绝：相对路径、UNC、磁盘根目录（被“包含当前数据目录”保护拒绝）、与当前相同、当前子目录、当前父目录、程序目录子路径、Windows 目录子路径、非空目录、文件路径；指针写入/原子替换/删除成功。 |
| T92 | 管理员 UAC：真实迁移到 E 盘并恢复默认 | 管理员 UAC、临时 ProgramData（不触碰真实数据）：默认目录含 backup/settings/discovery/logs（settings.LogDir 为数据目录内子目录）/app-backups/空目录/隐藏文件。迁移到一个不存在的 E 盘目标后：成功创建目标，旧默认目录仅剩 data-dir.json；目标包含全部文件；settings.LogDir 改为目标\logs；backup.json SHA256 前后同为 715DC3377EF91860BE13F198DDB7C76D78455DD9A8E78CFD18B3CE772B9B75C6；目标 ACL 为 SYSTEM/Administrators Full、Users RX，owner=BUILTIN\Administrators；非管理员向目标根、logs、backup.json 写入均被拒绝；新进程通过指针读到 DataDir=E 目标、IsCustom=True、LogDir=E 目标\logs、Theme=dark。随后另一次 UAC 恢复默认：指针移除、E 目标删除、默认目录恢复数据、backup SHA256 与迁移前一致、嵌套日志与设置回到默认目录。后续最终小幅修改（data-dir.json 冲突校验、GUI 派生路径/按钮状态、自检数据目录问题）后的 UAC 复测申请被用户取消，未再次执行；这些修改由 T91/T93/T95 的非管理员测试与管理面代码检查覆盖。 |
| T93 | 自定义数据目录：迁移边界、回滚与启动器 | 用函数替换（Test-IsAdministrator 通过、ACL/启动器函数存根；临时 ProgramData）：①外部日志目录保持不变（LogDir 不移动）；②默认→自定义→另一个自定义→恢复默认全流程成功，旧目录在成功后删除，指针随之更新/移除；③在 ACL 设置函数抛出模拟错误时迁移失败，目标未残留、旧默认不变；④启动器检测为 currentUser 且更新函数抛错时，新旧数据目录同时保留，结果 OldDataRemoved=False 并记录 WARN，指针指向新目录；⑤启动器更新成功时结果 LauncherUpdated=True、OldDataRemoved=True，并确认启动器函数被调用时 DataDir 已是新目录；⑥恢复默认时若源数据目录含 data-dir.json，迁移被明确拒绝（文件冲突提示），默认目录和源文件均未改动。缺失自定义目录的启动保护已由 T91 覆盖。 |
| T94 | 卸载：自定义数据目录与指针清理 | 将产品脚本复制到临时程序目录，用存根替换管理员检查与计划任务查询（不改真实计划任务/快捷方式），以 `-SkipWindowsUpdateRestore -KeepFiles -Force` 运行卸载：自定义数据目录被删除、data-dir.json 被删除、仅含指针的默认数据目录被移除、临时程序目录保留，退出码 0；未调用 Windows 更新恢复。 |
| T95 | 数据与历史/主窗口 UI 与文档截图 | 浅色/深色主窗口使用真实数据重新截图，版本为 v0.10.0；数据与历史使用真实数据重截（新增“程序数据目录”卡片、日志卡片改名“日志保存位置”、两类恢复默认按钮状态正确）。另一在临时 ProgramData 下指向自定义数据目录的 GUI 截图确认：程序数据目录显示自定义路径、程序数据目录“恢复默认”启用、日志“恢复默认”在 LogDir 等于 DataDir 时禁用。重新生成 docs/screenshot-gui.png、screenshot-gui-dark.png、screenshot-data-history.png。未通过真实鼠标操作文件夹选择器完成迁移；按钮调用的 Core 迁移路径由 T92/T93 覆盖。 |
| T96 | 自定义数据目录下的自身软件更新兼容（模拟） | 临时程序目录（app）与临时 ProgramData 隔离：Core v0.10.0 + 指针指向自定义数据目录；用函数替换 Get-AppUpdateInfo/Invoke-WebRequest（不访问网络，用本地构造的 v0.10.1 模拟更新包）调用真实 Invoke-AppUpdate。结果 Installed=True，备份目录在自定义数据目录的 app-backups\20270101-084811-0.10.0 且含 UpdateLock.Core.ps1；data-dir.json 哈希不变、仍指向自定义目录；更新后测试程序目录 Core 变为 0.10.1；新开 PowerShell 5.1 进程通过指针读到 Version=0.10.1、DataDir=自定义目录、IsCustom=True、无警告。真实程序目录、真实数据目录、真实 settings/backup 均未参与。 |

### 备注（v0.10.0）

- 本轮没有把真实 C:\ProgramData\WinUpdateLock 迁移到其他盘，也没有改动真实数据目录/指针；所有迁移、写入 ACL 和卸载测试使用临时 ProgramData 与临时目标。真实系统仅做了主窗口/数据与历史的只读截图，且截图时未修改真实 settings.json 或 backup.json。
- 本次修改的 UpdateLock.Core.ps1、UpdateLock.GUI.ps1、Uninstall.ps1 以 UTF-8 with BOM 保存，Windows PowerShell 5.1 Parser 复核 0 错误；编辑后再次用 BOM 恢复+解析确认。SystemTaskAction.ps1 保持原有编码未改。
- 自定义数据目录迁移为同步操作（复制、校验、清理），没有取消/后台进度；迁移期间不要同时运行更新/锁定/另一个操作端。目标目录 ACL 会移除继承 ACE，仅保留 Administrators/SYSTEM 完全控制和 Users 读取执行；默认 ProgramData 位置沿用 Windows 继承权限。
- 引导指针固定为 C:\ProgramData\WinUpdateLock\data-dir.json。目标磁盘在登录前及计划任务运行时必须可用；自定义目录丢失时会报错而不会静默改用默认目录，可恢复目录或删除指针后回到默认。
- 最终 UAC 迁移复测被取消，因此没有在最终代码上再次验证“新目标目录真实 ACL + 迁移 + 恢复默认”全链路；此前同一迁移实现已通过 T92，之后改动不涉及复制/ACL 代码路径，T93 覆盖了相关分支。

## v0.9.0（2027-01-01）

| 编号 | 测试 | 结果 |
|---|---|---|
| T82 | 非管理员自动查找、新鲜目标与缓存保护 | 临时 DataDir：非管理员一次 Get-UpdateDiscovery 为 357.9 ms，Complete=False、Saved=False；任务共 3（内置 1、额外 2：WaaSMedic DeferredWork / MaintenanceWork），服务 3（额外 0），策略 3（额外 0），未创建 discovery.json。构造合成 discovery：不含旧缓存时状态为 Locked、服务目标只有内置 3 个；传入含额外 BITS 服务的对象后 Get-UpdateServiceTargets 返回内置 3+BITS，状态变为 Mixed；传入含实际额外任务 DeferredWork 的对象后 Get-TaskSnapshot 直接赋值返回 2 项且含 DeferredWork；Get-LockSelfCheck 使用该对象返回 6 个问题（其中 BITS 相关 3 个）。保存合成 discovery 后执行非管理员真实发现（315.4 ms，Complete=False、Saved=False），缓存文件 SHA256 前后相同、内容仍含 BITS。随后把这份不完整的真实 discovery 传给目标函数：Get-UpdateServiceTargets/Get-TaskSnapshot 与旧完整缓存取并集，仍包含 BITS 和 DeferredWork，状态为 Mixed。 |
| T83 | 设置/备份原子保存与防护 | Windows PowerShell 5.1 临时 DataDir：version=0.9.0；默认 Theme=system；保存 Theme=dark 后回读 dark；不带 Theme 的第二次保存仍保留 dark；非法主题被拒绝。连续保存设置两次、备份两次后目录内只有 settings.json / backup.json / 无 .tmp-* 或 .bak-* 残留（另一轮的目录列表复核同样只有主文件）；Read-Backup 成功。ConvertTo-UpdateReminderTime 把 9:05 归一化为 09:05，25:00 被拒绝。非管理员 Get-UpdateDiagnostics：IsAdmin=False、Repairable=False、RepairMode=None、原因为需要管理员；非管理员 Invoke-UpdateRepair 返回 Success=False（修复未完成：需要管理员权限）。 |
| T84 | 诊断/修复分支与门禁 | 在临时 DataDir 中替换系统写入函数进行模拟。五个分支：Locked+有效备份→Reapply（Action 1、调用 Lock，Success=True）；Locked+无效备份→Rebuild（Action 2、调用 Unlock 后 Lock）；Mixed+有效备份→Reapply；Mixed+无效备份→Rebuild；Unlocked→Relock（调用 Lock，StateAfter=Locked）。自动查找门禁：模拟 Get-UpdateDiscovery 返回 Complete=False 时 Invoke-UpdateRepair 失败、无 Lock/Unlock 调用；返回 Complete=True 但 Saved=False 时同样失败。错误信息分别为“自动查找不完整…”和“自动查找结果未能保存…”。 |
| T85 | 不完整查找保护模拟（Invoke-Lock / Enter-UpdateMode） | 函数替换后验证不写入真实系统：Invoke-Lock 在 Unlocked+不完整发现+有效备份时 Save-Backup 调用 0 次、Merge 1 次且带发现对象；Unlocked+完整发现+有效备份时 Save-Backup 1 次、Merge 0 次；Unlocked+不完整发现+无有效备份时 Save-Backup 1 次。Enter-UpdateMode：Unlocked+不完整+有效备份→Save 0/Merge 1；Unlocked+完整+有效备份→Save 1/Merge 0；Unlocked+不完整+无效备份→Save 1/Merge 0；Locked/Mixed+不完整+有效备份→Save 0/Merge 1。说明有效备份不会被不完整扫描覆盖，也不完整扫描仍会补充并集目标。 |
| T86 | 主题与设置界面 | 真实启动临时 GUI 副本，使用临时 DataDir：浅色/深色主窗口、设置、诊断、数据与历史、更新选择窗口均正常显示；实测深色下 FlatButton 禁用边框/文本、TextBox、滚动条、CheckedListBox 文字（以屏幕抓取复核）可读；主题 live switch 浅→深、深→浅截图检查。设置页保存测试：定时器在设置窗口里勾选深色，并把提醒日/时/分设为 17/23/45，点击真实“保存”按钮；输出“设置已保存。”，settings.json 读回 Theme=dark、ReminderDay=17、ReminderTime=23:45，主窗口立即切换深色；反向保存浅色同样成功。测试为避免真实系统变更，替换了桌面启动器、登录启动和提醒任务函数；Core 保存另由 T83 覆盖。系统“跟随系统”未切真实 Windows 主题验证。 |
| T87 | 管理员 UAC：自动查找、临时备份与空操作修复 | 用户现场批准 UAC（管理员、临时 DataDir、真实 backup.json 仅复制）。version=0.9.0；源备份可读且完整性 True；Get-UpdateDiscovery 397.3 ms、Complete=True、Saved=True、扫描 292 个任务、folderErrors=0、xmlErrors=0；任务 16（内置 13、额外 3：WaaSMedic DeferredWork / MaintenanceWork / PerformRemediation，全部 Disabled），服务 3（额外 0），策略 3（额外 0）；缓存写入临时目录；状态 Locked；自检 Healthy。Merge-UpdateTargetsIntoBackup 把临时备份从 13 个任务补到 16 个且有效性 True；Get-LockSelfCheck 健康。没有 WinUpdateLock 自动重锁任务时执行 Invoke-Lock 的已锁定快捷路径：临时备份任务数 13→16、有效性 True、后续自检 Healthy；此调用只操作临时目录/临时备份（Remove-UpdateWatchdog 无任务可删）。Get-UpdateDiagnostics：IsAdmin=True、State=Locked、Repairable=False、RepairMode=None、Blocked="未发现需要修复的问题。"，Discovery Complete/Saved 均为 True。Invoke-UpdateRepair 无操作返回 Success=True、Mode=None、Actions=0、Remaining=0。真实 backup.json 的 SHA256 前后不变，真实 discovery.json 仍不存在。 |
| T88 | 管理员 UI 截图套件 | 同一管理员上下文运行截图工具：主窗口浅色/深色和设置浅色/深色使用真实 ProgramData 数据（只读打开；真实 settings.json、backup.json 哈希不变）；诊断浅色/深色使用带真实备份副本的临时 DataDir，管理员上下文下 Complete/Saved=True、Healthy、额外任务 3。六个用例均 exitCode=0；浅色诊断截图已等到完整扫描后捕获。最终截图文件：docs/screenshot-gui.png、screenshot-gui-dark.png、screenshot-settings.png、screenshot-settings-dark.png、screenshot-diagnostics.png；未写入真实 discovery.json。 |
| T89 | 仓库 ACL 收紧（环境/部署） | 上一轮已完成并复核的本机加固：仓库根及全部 448 个子项（共 449 项）移除 Authenticated Users 与 SID S-1-4-18671237-286097794 的写 ACE，启用保护继承，仅 Administrators / SYSTEM 完全控制、Users 读取执行；验证 449 项、0 违规。owner 为 BUILTIN\Administrators；本轮开始时再次确认 git HEAD=e9be65c、工作树干净、根 ACL 无标准用户写权限。本轮的代码修改在可写克隆 E:\deep seek\win-update-lock-next 中进行，最终通过 UAC 应用并提交。 |

### 备注

- 这轮独立只读审查先报告了 3 个高危问题，修复后复审又报告 1 个残留问题：不完整查找替换缓存目标；修复方式为：自动查找对象显式传入状态/自检/锁定/修复调用链并用 Test-UpdateDiscoveryComplete / Get-EffectiveUpdateDiscovery 与旧完整缓存取并集；自动修复要求 Complete+Saved；Enter-UpdateMode 进入前合并有效备份；Invoke-Lock 已锁定快捷路径合并；不完整扫描在 Unlocked+有效备份时保留备份。T82、T84、T85、T87 分别覆盖这些分支；没有再次请求复审。
- 发布前测试没有实际执行“永久解锁”或运行会修改真实系统的主动修复；管理员测试只做了只读发现/诊断、临时备份扩展、Invoke-Lock 已锁定快捷路径（临时 DataDir、无真实重锁任务）和诊断修复空操作。真实系统没有 Windows 更新安装流程重跑。发布后按用户选择 A 补做了真实 Reapply 活动修复（见下方 T90）；完整永久解锁→重新锁定仍未执行。
- 管理员自动查找在本机完整（Complete=True）；不完整查找情况通过非管理员真实扫描、合成缓存和函数替换验证，没有人为破坏真实任务目录/XML/注册表来要求管理员发现失败。
- 设置保存主题测试使用注入定时器点击真实控件和真实 Save-AppSettings，但把桌面启动器/登录启动/提醒任务替换成无操作函数，避免修改真实计划任务/快捷方式；因此它不验证这三项的真实保存副作用。测试读回的时间控件值为 17 日、23:45。
- GUI 主题“跟随系统”的注册表读取和默认 system 已验证；未实际切换 Windows 的系统主题来做动态跟随。深色/浅色截图是在临时测试副本中注入 Theme 到内存（settings.json 亦为临时文件）生成，主窗口/设置使用真实 ProgramData 只读生成，未保存主题到真实 settings。
- 诊断浅色截图的首次管理员抓取发生在扫描完成前；把等待延长到 2.2 秒后重新生成，最终 docs 中为完整内容（管理员、Healthy、额外任务 3）。更新选择/数据历史的旧版截图未改动；主题截图使用最终代码。
- Get-TaskSnapshot 故意返回包成单个数组对象的数组（为保持 PowerShell 调用方兼容），所以测试里对其再套 @() 会得到 Count=1；生产代码调用均直接赋值。本轮测试脚本中个别只读计数（如管理员辅助的 taskSnapshotCount=1）是这种包装的假象，实际任务数由 Get-TaskSnapshot 目标集合、合并结果和备份任务计数交叉确认（16）。 
- 所有产品 .ps1 和临时测试脚本最终以 UTF-8 with BOM 保存，Windows PowerShell 5.1 Parser 复核 0 错误；编辑后再次出现无 BOM 导致解析错的临时测试脚本已重新保存。
- 仓库 ACL 加固在上一轮完成；本轮无法从非管理员会话写 E:\deep seek\win-update-lock，因此最终提交需用 UAC。产品仓库的两个脚本和文档没有被本非管理员会话直接改写。
- 本轮没有改 Uninstall.ps1、UpdateLock.ps1、启动/提醒脚本；新增的 discovery.json 位于数据目录，卸载时随 DataDir 递归清理。

### 发布后补测（2027-01-01 07:58）

| 编号 | 测试 | 结果 |
|---|---|---|
| T90 | 真实 Reapply 活动修复（用户选择 A，不整体解锁） | 管理员 UAC、使用真实 C:\ProgramData\WinUpdateLock 数据；前置：状态 Locked、自检 Healthy、备份完整 13 个任务。前置自动查找 Complete=True/Saved=True，发现 16 个更新任务（13 内置 + 3 个 WaaSMedic 额外任务）。通过 SYSTEM 辅助任务把 \Microsoft\Windows\WaaSMedic\DeferredWork 从 Disabled 改为 Ready，状态变为 Mixed，自检 2 个问题；Get-UpdateDiagnostics 返回 IsAdmin=True、Repairable=True、Mode=Reapply、BackupValid=True、Discovery Complete/Saved=True。随后 Invoke-UpdateRepair 返回 Success=True、Mode=Reapply、StateBefore=Mixed、StateAfter=Locked、Actions=1（重新应用 Windows 更新锁定）、RemainingIssues=0；目标任务恢复 Disabled，没有调用 Invoke-Unlock。最终：状态 Locked、自检 Healthy；wuauserv/UsoSvc/WaaSMedicSvc 均为 Stopped/Disabled；无 WinUpdateLock-* 计划任务残留（临时 SYSTEM 任务已清理）；真实 backup.json 有效且 13→16 个任务（ExtendedAt=2027-01-01T07:58:04.3038288+08:00）；真实 discovery.json 已创建（Complete=True、额外任务 3 个）；update-mode.json 不存在。修复前真实备份副本：C:\Users\29179\AppData\Local\Temp\wul-real-backup-before-repair.json（SHA256=98C961A59836288D915BA52D2D10313AF8CAD8D88F0764C7EAFA50305547E9B2）。结果记录：C:\Users\29179\AppData\Local\Temp\wul-real-repair-result.txt。完整 Invoke-Unlock→Invoke-Lock、真实 Windows 更新安装和真实 Windows 主题切换仍未验证。此补测在 v0.9.0 tag 发布之后完成；tag 未移动，tag 内文档不含本 T90。 |

## v0.8.0（2026-12-31）

| 编号 | 测试 | 结果 |
|---|---|---|
| T76 | 任务读取性能与语义 | 非管理员：Get-ScheduledTask 冷查询 1062.9 ms（当时可访问的 1 个任务）；COM 版 Get-TaskSnapshot 首次 54.9 ms、之后 5 次平均 3.1 ms；把任务目录改为一个有效+一个无效目录后触发回退，Get-ScheduledTask 回退耗时 1113.1 ms 并返回可访问任务，未静默返回半截结果。单任务直接赋值的 Count=1（不再返回 3 个键）。管理员（UAC 批准，见 T81）：COM 两个目录合计 13 个任务且全部 Disabled；Get-ScheduledTask 同会话对照 13 个、1424.4 ms；Get-TaskSnapshot 最终实测 Count=13、首次 44.6 ms。 |
| T77 | 状态与备份完整性 | 当前非管理员现场总体状态 Locked；把快照函数替换为“一个 Ready 任务”后 Get-OverallState=Mixed；替换为“全部任务 Disabled”后=Locked；替换为空任务数组后=Locked；强制 NoAutoUpdate=0 后=Mixed。现网 backup.json 的 Test-BackupIntegrity=True、Tasks=13；合成空备份/空子对象后为 False。Get-LockSelfCheck：非管理员约 88.7 ms、唯一问题为未以管理员运行；管理员 UAC 下 Healthy=True、0 问题、111 ms。把备份替换成损坏 JSON 后自检返回问题并记录“读取备份失败”。 |
| T78 | 原子写入与日志目录 | 临时 DataDir：Save-Backup / Read-Backup 往返成功，无 backup.json.tmp-* 残留；设置与日志从临时 DataDir 迁到新目录成功，旧日志移走、settings.json 的 LogDir 更新为新目录、无 settings.json.tmp-* 残留；目标路径是文件时被拒绝且给出明确错误。未实际模拟“保存设置后、移动日志前进程崩溃”的时间窗。 |
| T79 | GUI 与模态守卫 | 临时副本（跳过提权检查）真实启动主窗口，截图见 docs/screenshot-gui.png；分别打开设置、数据与历史、更新选择（伪数据，含功能更新项）并截图；stderr 为空。更新选择窗口的“取消并上锁”在自定义按钮中曾因左右内边距被省略号截断，加宽并左移后重新截图确认完整显示。另对模态窗口/托盘动作做了静态代码审查和解析检查；没有用真实用户输入复现“模态期间右键托盘”的场景。 |
| T80 | ICO 帧重建 | 现有 ICO 的所有帧均为 PNG；原文件在 .NET Icon.ToBitmap（32/48/64）得到花屏，Pillow 可正常解码；按相同图像尺寸重建为 BMP 帧后，.NET 64/128 尺寸渲染正常（256 请求返回 128 尺寸），并用于主界面头部与托盘图标。 |
| T81 | UAC / 管理员验证 | 用户现场批准 UAC，使用只读验证脚本（额外读取临时 GUI 截图，不修改系统设置）：admin=True，用户 曦枫\29179；Get-TaskSnapshot 返回 13 项，enabled=0、disabled=13；Get-OverallState=Locked；Get-LockSelfCheck Healthy=True、IssueCount=0；备份完整且含 13 个任务；ScheduledTasks 模块在 Get-TaskSnapshot 之后才被 Get-ScheduledTask 加载。管理员状态下的主窗口/设置/数据与历史/更新选择截图已更新到 docs/。 |

### 备注

- 本轮也做了一轮独立只读代码审查，发现并修复：Get-OverallState 忽略任务/NoAutoUpdate/运行中服务、Mixed 重新锁定覆盖有效备份、Get-TaskSnapshot 数组嵌套、更新通知模态被托盘重复触发、后台软件更新结果文件写入失败的错误丢失等。
- 管理员测试只做读取、自检和截图；没有运行 Invoke-Lock/Invoke-Unlock 去改变真实锁定状态，也没有重新运行真实 Windows 更新安装流程。相关修改（保留备份、备份修复指引、混合状态不保存半锁定基线）通过状态/备份函数模拟、自检和独立代码审查验证。
- 新增软件更新后台化流程的 Get-AppUpdateInfo 网络路径已单独实测成功（927.5 ms，当前本地版本 0.8.0 高于远端最新标签 0.7.1，因此未出现“发现新版本”分支）；从点击检查到下载安装的完整 UI 流程未在本轮重新走通。
- UI 截图使用临时副本和测试用更新数据；主窗口截图已使用管理员上下文，因此任务的 13 个禁用状态是实际读取结果。
- 在本轮中多次遇到 Windows PowerShell 5.1 对无 BOM 的 UTF-8 脚本产生语法错误；产品脚本和临时测试脚本最终都保存为 UTF-8 with BOM，并用 ParseFile 复核为 0 错误。后续编辑 .ps1 后请继续保持 BOM。
- 遗留限制（详见 README）：仓库 ACL 仍对 Authenticated Users 可写（本轮复核现场仍是如此，未擅自修改系统 ACL）；后台作业无超时/取消；设置/备份/任务请求等跨进程并发没有锁；日志移动的多步事务在突然崩溃时仍可能暂时分叉；WinForms 宿主未启用进程级 DPI 感知。

## v0.7.1 UAC 重启后验证（2026-12-31）

| 编号 | 测试 | 结果 |
|---|---|---|
| T74 | UAC 弹窗路径（重启后） | 2026-12-31 22:44:40 重启完成，EnableLUA=1 生效；本会话为 Medium 完整性、IsAdmin=False。用户现场反馈：UAC 弹窗覆盖。因当前会话非管理员，无法读取管理员级 UAC 日志；UAC/Operational 无事件、Security 4688 不可用，本项以用户反馈为准 |
| T75 | UAC 后台占用 | Appinfo（Application Information）是 Windows 自带 Manual 启动服务，当前 Running；只在独立 svchost 中承载 Appinfo（pid 11704）。15 秒空闲采样 CPU 增量 0 秒，工作集约 3.2 MB、线程 3、句柄约 260；无常驻 consent.exe。按用户要求保持 UAC 开启 |

### 备注

- 当前 UAC 配置：EnableLUA=1、ConsentPromptBehaviorAdmin=5、PromptOnSecureDesktop=1。
- 本次是发布后的验证补记，不改动已发布的 v0.7.1 标签；v0.7.1 节内 T73 记录的是重启前的临时尝试。
- UAC 开启后，每次需要管理员权限的启动都会出现 UAC 确认；本次检查关注空闲后台资源，没有发现常驻的 UAC 弹窗进程。

## v0.7.1（2026-12-31）

| 编号 | 测试 | 结果 |
|---|---|---|
| T66 | 日志目录 Core 函数 | 临时 settings.json：默认 LogDir=程序数据目录；保存/读回临时 LogDir 成功；保存其他字段时未提供的 LogDir 被保留；Write-AppLog 在自定义目录写入；Get-UpdateLogSummary 统计 186 B（信息 88、警告 48、错误 47）并正确解析最早时间；Set-UpdateLogDirectory 把日志移入新目录并在第二次迁移时与目标已有日志合并（6 行中两段内容都在）；Clear-UpdateLogFile 删除日志后汇总为不存在/0 字节 |
| T67 | 数据与历史窗口 | 启动真实 GUI，点击设置链接、数据与历史按钮：窗口标题“WinUpdateLock 数据与历史”；显示保存位置 C:\ProgramData\WinUpdateLock、“占用 190 B，最早记录于 2026-12-31 21:37。”、信息/警告/错误图例，以及打开/更改/恢复默认/清除/关闭按钮 |
| T68 | 恢复默认按钮 | 先把日志移到临时目录并在界面确认路径后，点击恢复默认：日志回到 C:\ProgramData\WinUpdateLock，界面路径变为默认、占用变为 411 B（写入恢复日志），临时目录里的日志被移走，settings.json 的 LogDir 变为默认 |
| T69 | 清除按钮 | 点击清除：出现确认框（标题 WinUpdateLock - 数据与历史，按钮 是(Y)/否(N)）；点“是”后 update-lock.log 被删除，界面变为“暂无已保存的历史。”；Windows 更新备份、设置文件仍在 |
| T70 | 桌面启动器图标 | 复现：快捷方式引用含空格仓库路径下的 ico 时，Shell 提取的是通用文件图标；把图标复制到无空格路径 C:\ProgramData\WinUpdateLock\win-updatelock.ico 并更新快捷方式后，Shell 提取到蓝底白锁的程序图标；真实公共桌面快捷方式已更新，旧用户桌面快捷方式不存在 |
| T71 | 卸载脚本与自定义日志 | 临时副本 + 临时 DataPath + 临时自定义日志目录（settings.json LogDir 指向它），创建临时 Startup/Reminder 任务及测试快捷方式；运行副本 Uninstall.ps1 -SkipWindowsUpdateRestore -KeepFiles -Force：退出 0；删除任务、测试快捷方式和 update-lock.log，Temp DataPath 删除；自定义目录保留但为空；真实 ProgramData、真实公共启动器和锁定状态未受影响 |
| T72 | 更改按钮与文件夹选择器 | 点击更改...打开系统“浏览文件夹”窗口；自动化用键盘输入路径并点确定后，应用确实将 LogDir 改成选择器返回的目录并移动了日志（选择器返回的路径与自动化预期不一致；测试后已用 Core 恢复默认并删除多余空目录）。目录迁移/合并逻辑另由 T66 覆盖 |
| T73 | UAC 尝试（未完成） | 本机 EnableLUA=0；临时设置 EnableLUA=1、PromptOnSecureDesktop=0，然后用 runas /trustlevel:0x20000 启动非管理员 GUI 实例并等待 10 秒：没有出现 UAC 窗口或 consent 进程；随后恢复 EnableLUA=0、PromptOnSecureDesktop=1、清理临时进程和目录。要真正覆盖 UAC 弹窗需在启用 UAC 的环境里重启后测试 |

### 备注

- 自动化设置窗口、数据与历史窗口、确认框时，UIA 的桌面根节点没有列出部分 owned 窗口；通过 EnumWindows + AutomationElement.FromHandle 取得句柄后操作。该现象不影响实际手工操作。
- 测试过程中曾通过文件夹选择器把日志目录改到 ProgramData 下的一个意外目录；已用 Core 的 Set-UpdateLogDirectory 移回默认并清理空目录，真实 settings.json 最终 LogDir 为默认，日志文件已恢复。
- 图标只验证了 Shell 提取结果；没有重新登录/重启资源管理器来验证桌面图标的实时刷新显示。
- 该次发布前对 UAC 的临时尝试未成功；重启后 UAC 弹窗路径已由 T74 补充（用户现场反馈），UAC 目前保持开启。

## v0.7.0 补充覆盖（2026-12-31）

| 编号 | 测试 | 结果 |
|---|---|---|
| T62 | 公共桌面快捷方式启动 | 用 ShellExecute 路径打开公共桌面 Windows更新开关.lnk（等同双击）后主窗口出现，只有一个 GUI 进程（命令行指向 UpdateLock.GUI.ps1），点击退出后进程为 0。测试机 EnableLUA=0（UAC 关闭），因此本机没有 UAC 弹窗路径可测；快捷方式直接启动成功 |
| T63 | 标题栏“设置...”链接与更多菜单“设置...”项 | 用真实鼠标输入点击标题栏“设置...”，设置窗口打开，点取消后关闭；用真实鼠标点击“更多...”，ContextMenuStrip 窗口出现，再点击其中“设置...”行，设置窗口打开并可取消关闭。自动化中菜单打开/响应有约 1-3 秒延迟，功能正常 |
| T64 | 卸载脚本清理（隔离副本） | 在临时副本目录、临时 DataPath 下创建 WinUpdateLock-Startup、WinUpdateLock-Reminder 临时任务及公共桌面测试快捷方式（PowerShell 目标 + 参数指向临时副本）；运行副本 Uninstall.ps1 -SkipWindowsUpdateRestore -KeepData -KeepFiles -Force：退出 0；删除两个任务和测试快捷方式；真实公共桌面启动器保留（参数指向真实程序根目录）；真实 ProgramData 的 backup.json/settings.json 未变；自检仍为 Locked；临时目录已删除；最终计划任务为 0 |
| T65 | UAC / ACL 安全检查 | 测试机 EnableLUA=0；icacls 显示 E:\deep seek\win-update-lock 允许 Authenticated Users 修改（M）、Users 读取执行（RX）、Administrators/SYSTEM 完全控制。未启用任何 WinUpdateLock 计划任务；未在本轮修改 ACL。该权限风险仍是限制，建议仅管理员可写该目录或不要开启登录启动/提醒 |

### 备注

- 产品代码在本轮覆盖验证后没有改动；临时诊断写入已全部移除。当前仓库中 WinUpdateLock 计划任务为 0，公共桌面启动器存在，锁状态仍为 Locked。
- 本机 UAC 关闭，UAC 弹窗的完整路径不能在本机覆盖；T62 只能证明快捷方式启动成功。
- T63 的菜单窗口本身没有可访问的 UIA 子项，测试使用屏幕坐标进行真实鼠标点击；菜单项被点击后设置窗口确实打开。

## v0.7.0（2026-12-31）

| 编号 | 测试 | 结果 |
|---|---|---|
| T54 | 设置存储 | 临时设置文件：默认 CloseToTray=False、日=1、时间=10:00；保存 CloseToTray=True、日=15、时间=9:05 后读回时间 09:05；写入非法 JSON 后读取回退默认值，原文件备份为 .bad |
| T55 | 提醒/启动任务（Core） | Enable-UpdateReminder -DayOfMonth 15 -Time 9:05 创建成功；任务 XML 为 ScheduleByMonth，Day=15，StartBoundary 09:05；启动任务为登录触发器，动作参数含 -Hidden；两者测试后删除 |
| T56 | 设置窗口打开/取消 | 实际启动 GUI 并按 F8：窗口标题“WinUpdateLock 设置”，显示启动与后台、桌面启动器、每月更新提醒三组；桌面启动器默认选中当前系统实际状态（当时为公共桌面）；点击取消后窗口关闭；主窗口标题栏显示“设置...” |
| T57 | 设置保存与桌面启动器 | 设置窗口中选中“公共桌面（所有用户）”、登录启动、关闭到托盘并保存：窗口关闭；settings.json 的 CloseToTray=True；WinUpdateLock-Startup 存在；Public 桌面 Windows更新开关.lnk 存在，目标为 powershell.exe，参数启动 UpdateLock.GUI.ps1 并带 -WindowStyle Hidden，图标为 assets\win-updatelock.ico；原当前用户桌面快捷方式已移除；关闭到托盘开启时点击“退出”后 GUI 进程退出 |
| T58 | 设置窗口提醒开关 | 设置窗口中启用每月提醒并保存，WinUpdateLock-Reminder 已创建；再次打开取消勾选并保存，任务被删除；settings.json 保持有效 |
| T59 | 设置窗口与 F7 使用自定义提醒时间 | 将 settings.json 预置为日 15/时间 09:05；设置窗口显示日期编辑框 15，启用提醒后任务 XML 仍为 Day=15、StartBoundary 09:05；F7 确认框显示“每月 15 日 09:05”，创建任务后关闭删除成功。测试后 settings.json 恢复日 1/10:00 |
| T60 | 登录启动隐藏模式 / 关闭到托盘 | 强制触发 WinUpdateLock-Startup：出现隐藏 GUI 进程、无可见主窗口；再启动普通实例后该进程显示主窗口，且只保留一个 GUI 进程。CloseToTray=True 时 Alt+F4 关闭主窗口：进程保持运行、窗口不可见；再次启动普通实例可重新显示；点击“退出”后进程结束 |
| T61 | 最终状态 | settings.json 为 CloseToTray=False、日 1、时间 10:00；无 WinUpdateLock 计划任务、无 GUI 窗口；锁状态自检通过（Locked）；公共桌面启动器存在、当前用户桌面快捷方式不存在 |

### 备注

- T59 的 F7 测试用 settings.json 种子值验证了确认框的时间显示和任务 XML；没有人工在设置窗口输入自定义时间。设置窗口读取了种子值并传给任务创建。
- T60 的关闭到托盘用 Alt+F4（FormClosing 的 UserClosing）触发；没有人工点击标题栏 X。关闭到托盘开启时“退出”按钮会完全退出。
- 公共桌面快捷方式的目标、参数、图标由 WScript.Shell 读取验证；通过双击快捷方式启动会走 UAC 提权，未自动执行双击验证。
- 更多...菜单中的“设置...”和标题栏“设置...”链接未单独点击；F8 调用的是同一设置窗口。卸载脚本新增清理逻辑未完整运行。
- 当程序以 CloseToTray=True 且主窗口隐藏时，自动关闭（非 UserClosing）与用户关闭行为不同；本测试只覆盖用户关闭和退出按钮。

## v0.6.7（2026-12-31）

| 编号 | 测试 | 结果 |
|---|---|---|
| T50 | 锁状态自检与异常检测 | 运行 UpdateLock.ps1 -Action selfcheck：输出“锁状态自检通过（当前状态: Locked）”。临时移除 C:\ProgramData\WinUpdateLock\backup.json 后再次运行：输出“锁状态自检发现问题（当前状态: Locked，1 项）”，并列出“备份文件 backup.json 不存在”；随后恢复备份，再次通过 |
| T51 | 每月提醒计划任务、脚本与触发 | 通过 Enable-UpdateReminder 创建 WinUpdateLock-Reminder：每月触发器（1 日 10:00）、当前用户 Interactive/Highest、动作 powershell.exe 指向 UpdateLock.Reminder.ps1；手动运行该脚本与 Start-ScheduledTask 均弹出标题为“WinUpdateLock 每月提醒”的窗口，内容包含当前状态与“锁状态自检：通过”，点“否”关闭；任务 LastTaskResult=0、NextRunTime=2027-01-01 10:00:00；之后通过 Disable-UpdateReminder 删除任务并确认不存在 |
| T52 | GUI 自检/提醒快捷键与完整 F7 流程 | 实际启动 GUI：按 F6 弹出“WinUpdateLock - 锁状态自检”窗口，内容为 Locked、自检通过。按 F7 开启提醒：确认框为“开启每月更新提醒？”，点“是”后出现“已开启每月更新提醒”成功框，WinUpdateLock-Reminder 任务存在。再次按 F7：确认框为“关闭每月更新提醒？”，点“是”后出现“已关闭每月更新提醒”成功框，任务被删除。按 F1 弹出帮助，显示 F6/F7 和“更多...”菜单中的新项。测试后无提醒任务 |
| T53 | 最终状态 | 测试创建的 WinUpdateLock-Reminder 已删除；三个更新服务 Stopped+Disabled、13 个更新任务禁用、无更新模式标记、无 WinUpdateLock 计划任务、无 GUI/提醒窗口 |

### 备注

- T51 没有等待真实的每月 1 日调度，而是用 Start-ScheduledTask 强制触发了任务并验证动作。提醒任务仅在当前用户登录时运行。
- F7 的“是”分支已通过完整 UI 流程验证；更多菜单项的实际点击未单独自动化（与 F6/F7 使用同一套处理函数）。T52 中用 WM_CLOSE 关闭成功提示框，而用户界面中可点击“确定”。
- 自检中的服务在运行、更新任务未禁用等异常分支未逐一制造；已验证正常通过和备份缺失异常。
- 自检只读，不会自动修复锁定。

## v0.6.6（2026-12-31）

| 编号 | 测试 | 结果 |
|---|---|---|
| T48 | 自动重启决策 | 单元测试 Test-UpdateAutoRestartNeeded：成功+需要重启+已锁定=True；未勾选、部分成功、不需要重启、未锁定、结果带错误均为 False；Get-UpdateAutoRestartArguments 返回 /r /t 60 /c 和取消提示 |
| T49 | 自动重启界面选项 | 实际打开更新查询并进入选择窗口：出现“更新完成后如需重启，60 秒后自动重启（可用 shutdown /a 取消）”复选框；同时出现功能更新复选框、“只选安全更新”按钮；勾选自动重启并切换功能/安全项后截图；点击取消并上锁，约 36 秒后重新上锁；最终三个服务 Stopped+Disabled、13 个更新任务禁用、无更新模式标记、无 WinUpdateLock 任务；未安装任何更新 |

### 备注

- 为避免重启本机，没有执行真实的“更新成功并要求重启 → 自动重启”流程；本轮验证了勾选界面、取消/重新上锁路径和决策函数。实际 shutdown.exe 调度分支未在真实安装过程中运行。
- 自动重启只应在满足全部条件时触发：用户勾选、安装完全成功、需要重启、已重新上锁。结果窗口会显示计划重启和 shutdown /a 取消提示。
- T49 同样没有安装或下载更新。

## v0.6.5（2026-12-31）

| 编号 | 测试 | 结果 |
|---|---|---|
| T46 | 安全更新分类 | 单元测试 Test-UpdateIsSecurity：Security Updates=True、Definition Updates=True、Drivers=False、MSRC 严重性 Important=True、功能更新即使带安全类别=False、严重性 None=False |
| T47 | GUI 安全更新预设 | 实际查询返回 4 项：Defender 安全智能更新 IsSecurity=True（Definition Updates; Microsoft Defender Antivirus）、Realtek Extension=False、Lenovo Firmware=False、Windows 11 26H2=False。勾选“显示功能更新”后点击“只选安全更新”，截图确认只勾选了 Defender 安全项（其他项未勾选）；随后点击“取消并上锁”，约 36 秒完成重新上锁。最终三个服务 Stopped+Disabled、13 个更新任务禁用、无更新模式标记、无 WinUpdateLock 计划任务；未安装或下载任何更新 |

### 备注

- T47 的“只选安全更新”按钮只改变勾选状态，没有点击“安装选中项”。
- 安全更新判定规则见 README；Defender 定义更新会被纳入，驱动/功能更新不会被纳入。
- 自动化通过 Win32 窗口消息操作按钮并读取查询 JSON 校验 IsSecurity；最终列表勾选状态通过截图确认。

## v0.6.4（2026-12-31）

| 编号 | 测试 | 结果 |
|---|---|---|
| T45 | 选择窗口超时自动关闭 | 设置 WINUPDATELOCK_UPDATE_TIMEOUT_MINUTES=1 后启动 GUI，点击“我要更新”并在选择窗口出现后不做任何操作。约 63 秒后窗口自动关闭；弹出“等待超时，Windows 更新已自动重新上锁，本次更新选择已取消。”提示；此时更新模式标记已清除、WinUpdateLock 计划任务为 0。关闭提示后最终三个服务 Stopped+Disabled、13 个更新任务禁用、策略保持锁定；本次没有安装任何更新 |

### 备注

- 超时环境变量仅用于测试，把选择阶段的 30 分钟缩短到 1 分钟；测试结束后没有保留该环境变量。
- 自动关闭由 GUI 进程的 3 秒计时器完成；即使 GUI 被强制结束，SYSTEM 计划任务仍会独立重新上锁，只是窗口本身无法再关闭。
- 本次测试验证了自动关闭和提示，未重新验证用户手动取消/安装路径；计时器在窗口关闭时停止并释放。

## v0.6.3（2026-12-31）

| 编号 | 测试 | 结果 |
|---|---|---|
| T44 | GUI 显示功能更新 | 在主窗口点击“我要更新”（Win32 BM_CLICK）后约 33 秒弹出更新选择窗口。默认列表 3 项、没有功能更新；勾选“显示功能更新（大版本升级，可能耗时更长并需要重启）”后列表变为 4 项，出现“[功能更新] Windows 11, version 26H2 KB=5143579”。点击“取消并上锁”后约 36 秒完成重新上锁；最终三个服务 Stopped+Disabled、13 个更新任务禁用、策略保持锁定、更新模式标记清除、无 WinUpdateLock 计划任务。本次没有安装任何更新 |

### 备注

- 测试期间出现过一次测试进程提前结束 GUI 的情况：重新上锁后台任务尚未结束，导致 update-mode.json、守护任务和运行中的 wuauserv 残留；随后手动完成锁定并停止 wuauserv。第二次测试改为等到标记清除、守护任务删除且 wuauserv 停止后才结束 GUI，最终状态干净。
- 功能更新目前只验证到查询、显示与取消，未安装；安装需要用户明确授权，且大版本升级可能耗时很长。
- T44 使用了实际的 Windows Update 查询（临时进入更新模式），期间没有安装或下载更新。

## v0.6.2（2026-12-31）

| 编号 | 测试 | 结果 |
|---|---|---|
| T39 | CLI 更新说明 | 隔离副本（版本 0.6.0，远端最新 v0.6.1）运行 checkupdate：输出“更新内容 v0.6.1”及标签内 CHANGELOG 章节，含【新增】、通知窗口条目、验证与已知限制 |
| T40 | GUI 通知窗口更新说明 | 隔离副本（0.6.0）按 Ctrl+Shift+U：通知窗口显示“新版本更新内容”，含【新增】、“软件更新通知窗口”、已知限制等；窗口尺寸 596x515；按钮与 GitHub 地址存在；按 Esc 后版本仍为 0.6.0；再次触发按 Enter 后升级到 0.6.1 |
| T41 | 失败通知布局回归 | 隔离副本把 API 仓库 slug 改为不存在的仓库：CLI 输出错误与下载地址；GUI 显示“WinUpdateLock 无法检查软件更新”，窗口 596x369，含地址与“打开下载地址/复制地址/关闭”按钮，无“自动更新”按钮；Esc 关闭成功 |
| T42 | CLI updateapp 更新说明 | 隔离副本（0.6.0）运行 updateapp：先输出“更新内容 v0.6.1”及更新说明，再下载、安装并升级到 0.6.1 |
| T43 | 更新说明读取失败回退 | 隔离副本模拟 CHANGELOG 读取失败：checkupdate 仍报告发现 0.6.1，并输出“无法读取更新说明: ...”与手动下载地址，不会因说明缺失而阻止更新 |

### 备注

- 开发过程中更新通知窗口曾因高度变量初始化顺序错误导致客户区高度为 0（只剩标题栏）；该问题在发布前发现并修复，T40/T41 是修复后的结果。
- 更新说明读取自目标标签的 CHANGELOG.md；章节存在时显示在 GUI/CLI，读取失败时已在 CLI 验证回退（T43），GUI 会使用同一 NotesError 生成提示文本。
- T39–T43 都在隔离副本中完成，主目录未受影响；当前机器状态仍为 Locked。

## v0.6.1（2026-12-31）

| 编号 | 测试 | 结果 |
|---|---|---|
| T36 | GUI 更新通知与用户选择 | 隔离副本（0.5.0，远端最新 v0.6.0）按 Ctrl+Shift+U：显示“WinUpdateLock 新版本 v0.6.0”通知窗口，含当前/目标版本、GitHub 地址以及“打开下载地址 / 复制地址 / 自动更新 / 暂不更新”按钮；按 Esc（暂不更新）后副本仍为 0.5.0；再次触发并按 Enter（自动更新）后副本变为 0.6.0，成功提示含备份路径；主目录仍为 0.6.1 |
| T37 | 检查更新失败通知 | 隔离副本把 API 仓库 slug 改为不存在的仓库（显示地址保持真实仓库）：命令行 checkupdate 输出错误和“手动下载地址: https://github.com/xiyan1314/win-update-lock”；GUI Ctrl+Shift+U 显示“WinUpdateLock 无法检查软件更新”窗口，含错误、手动地址和“打开下载地址 / 复制地址 / 关闭”按钮，且没有“自动更新”按钮；Esc 关闭成功 |
| T38 | 自动更新失败通知 | 隔离副本（0.5.0）把下载 ZIP 地址改为不存在的标签，同时保持 API 检测正常；Ctrl+Shift+U -> 通知窗口 -> Enter：显示“WinUpdateLock 自动更新失败”窗口，含错误、当前 v0.5.0 / 目标 v0.6.0 和 GitHub 地址；没有“自动更新”按钮；关闭后版本仍为 0.5.0 |

### 备注

- 失败时会调用托盘气泡通知（NotifyIcon.ShowBalloonTip），自动化只断言了通知窗口内容，未验证通知中心里气泡的实际显示（Windows 通知设置可能影响显示）。
- “打开下载地址 / 复制地址”按钮的存在和地址文本已验证；没有在自动化中真正点击这两个按钮来打开浏览器/写剪贴板。
- 测试均在隔离副本中进行，未改变主目录、Windows 更新锁定状态或主数据目录；当前机器状态仍为 Locked。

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
