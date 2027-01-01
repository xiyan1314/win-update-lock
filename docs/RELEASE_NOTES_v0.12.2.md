# WinUpdateLock v0.12.2 — 首次设置引导、友好入口与 VM 验收 / First-Run Onboarding, Friendly Entry, and VM Acceptance

发布日期 / Release date: 2027-01-01

## 下载 / Download

- **绿色包 / Portable package:** `WinUpdateLock-v0.12.2-portable.zip`
- **校验文件 / Checksum:** `WinUpdateLock-v0.12.2-portable.zip.sha256`
- **发布页 / Release:** [GitHub Releases v0.12.2](https://github.com/xiyan1314/win-update-lock/releases/tag/v0.12.2)
- 只从官方 Releases 下载。当前版本**未签名**；SmartScreen/杀毒软件可能提示。请先确认来源与校验文件，再仅在信任时允许运行；不要关闭安全防护。`release-manifest.json` 与 SHA-256 只校验内容完整性，不证明发布者。 / Download only from official Releases. This build is **unsigned**; SmartScreen/antivirus may warn. Confirm the source and checksum, then allow it only if you trust it; do not disable security controls. The manifest/SHA-256 check integrity, not publisher identity.
- **T153**（最终构建/发布资产验证）在发布后补记。T150-T152 使用 47-file 中间构建；T154/T155 使用最终 63-file 构建（SHA-256 E712816FBC91FFFEC51595A548A59EA045C5FD406C42A17875875B64E59465AB）；最终发布重建仅再增加文档/截图。 / **T153** (final build/release asset verification) is pending/post-release. T150-T152 used a 47-file intermediate build; T154/T155 used the final 63-file build (SHA-256 E712816FBC91FFFEC51595A548A59EA045C5FD406C42A17875875B64E59465AB); the release rebuild only adds docs/screenshots.

## 更新摘要 / Summary

- **首次设置引导 / First-run onboarding：** 仅真正的全新安装（部署前既无受保护运行目录、也无程序数据目录/指针；刚部署、无迁移任务/快捷方式、无错误/警告；且无 backup.json、settings.json、Startup 任务或桌面启动器）在部署后显示首次设置窗口。已有安装（含 v0.12.1 未配置、跳过首次设置）与旧版数据升级均不显示（T152/T154）。默认勾选：**立即锁定 Windows 更新（推荐）**、**在当前用户桌面创建快捷方式**、**登录 Windows 时自动启动到托盘**；按钮 **开始使用 / Get started** 与 **跳过设置 / Skip setup**。开始使用会执行所选动作并显示完成摘要（Windows Update locked / desktop shortcut created / start at sign-in enabled，或部分问题与详情）；跳过不执行动作并提示主界面“锁定更新”按钮与设置。所有选项之后都可在设置中修改。旧 v0.11.2 升级与已配置状态不显示引导。 / On a fresh first install only (just deployed, no migrated tasks/shortcuts, no errors/warnings, and no backup.json/settings.json/Startup task/desktop launcher), the first-run dialog appears after deployment. Defaults checked: Lock Windows Update now (recommended), Create a desktop shortcut for the current user, Start in the tray when signing in to Windows; buttons Get started / Skip setup. Get started applies selected actions then shows a completion summary (locked/shortcut/start-at-sign-in, or partial problems with details); Skip setup applies nothing and points to the main-window Lock update button and Settings. Every option can be changed later in Settings. Old v0.11.2 upgrades and configured states do not show onboarding.
- **部署提示更新 / Deployment notice：** 现在提示使用受保护运行文件或“如果你创建了”桌面快捷方式，不再暗示默认存在启动器。 / The notice now says to use protected runtime files or the desktop shortcut **if you created one**; it no longer implies a launcher exists by default.
- **友好的顶层文件 / Friendly top-level files：** 绿色包与运行目录包含 `0-先看我.txt`（中文快速说明、SmartScreen/杀毒/卸载提示）和 `1-一键安装并启动.cmd`（调用 `UpdateLock.GUI.cmd` 的包装入口）；在 en-US VM 上经友好入口成功启动与验收。 / The package and runtime include `0-先看我.txt` (Chinese quick notes, SmartScreen/antivirus/uninstall guidance) and `1-一键安装并启动.cmd` (wrapper calling `UpdateLock.GUI.cmd`); the friendly entry was exercised successfully on the en-US VM.
- **其余行为不变 / Everything else unchanged：** Settings 主按钮 OK/确定、ASCII `WinUpdateLock.lnk` + legacy `Windows更新开关.lnk`、受保护运行目录/ACL/manifest、Release 资产优先自更新、运行目录感知卸载、DataDir 临时 SYSTEM helper，以及 855 条英文资源。 / Settings OK/确定, ASCII WinUpdateLock.lnk + legacy Windows更新开关.lnk, protected runtime/ACL/manifest, Release-asset-first self-update, runtime-aware uninstall, ephemeral DataDir SYSTEM helper, and 855 English resource strings remain unchanged.

## 首次使用（3 步）/ First use (3 steps)

1. 从官方 Release 下载 `WinUpdateLock-v0.12.2-portable.zip`（建议同时下载 `.sha256` 并核对）；仅从官方来源下载，注意未签名/SmartScreen/杀毒提示。 / Download the portable ZIP (and optional .sha256) from official Releases; mind the unsigned/SmartScreen/antivirus warnings.
2. 解压整个 ZIP 到本地文件夹；阅读 `0-先看我.txt`，双击 `1-一键安装并启动.cmd`（或 `UpdateLock.GUI.cmd`）。同意真实 UAC；全新安装显示首次设置窗口，选择 Get started 或 Skip setup。 / Extract the full ZIP to a local folder; read 0-先看我.txt and run 1-一键安装并启动.cmd (or UpdateLock.GUI.cmd). Approve real UAC; fresh installs show onboarding — Get started or Skip setup.
3. 完成后绿色包可移动/删除；使用受保护运行目录或已创建的桌面快捷方式；所有选项可在设置中修改；旧 clone 待任务/快捷方式迁移成功后再删除。 / After success, the package can be moved/deleted; use the protected runtime or the desktop shortcut you created; options remain changeable in Settings; keep an old clone until migration succeeds.

## 真实管理员 VM 验收 / Real Administrator VM Acceptance

环境 / Environment：VMware Workstation 17.6.3；Windows 11 Pro 26H2（build 26300.9457，en-US）；BIOS/MBR；Windows 在 D:；UAC 默认（EnableLUA=1、ConsentPromptBehaviorAdmin=5、PromptOnSecureDesktop=1）。友好入口在 en-US 上运行；真实 UAC 提示由主机键盘自动化批准（未绕过）；首次设置/摘要/跳过窗口由 VM 内高完整性 UI 自动化点击（不是人工点击）。VM 界面为 en-US，故引导/摘要/跳过截图为英文；855/855 英文资源覆盖通过，中文文案由资源/静态检查覆盖，未在中文区域实机点选。 / Friendly entry ran on en-US; real UAC was approved via host keyboard automation (not bypassed); onboarding/summary/skip dialogs were clicked via high-integrity VM UI automation, not manual clicks. UI language was en-US, so onboarding screenshots are English; 855/855 English strings were covered; Chinese strings were reviewed via resource/static coverage, not real clicks in a Chinese-locale VM.

- **T150 默认首次设置 / Default onboarding：** 友好入口 → UAC → 部署；首次设置三项默认勾选（[setup](docs/screenshot-vm-firstrun-setup.png)），点击 Get started；摘要显示 Windows Update: locked / Desktop shortcut: created / Start at sign-in: enabled（[done](docs/screenshot-vm-firstrun-done.png)）。状态：overallState=Locked、backup.json 存在、桌面 `WinUpdateLock.lnk`、`WinUpdateLock-Startup` 存在、health Healthy=True v0.12.2、settingsExists=False；从绿色包卸载退出码 0，任务/快捷方式/数据/运行目录删除、包保留。最终构建键盘路径见 T155。 / Defaults checked; Get started; summary shows locked/shortcut/startup; state verified; clean package uninstall removed tasks/shortcut/data/runtime and kept package. T155 covers the final-build keyboard path.
- **T151 跳过首次设置 / Skip setup：** 全新首装三项默认勾选，点击 Skip setup；提示“First-run setup was skipped...”并可点 OK（[skip](docs/screenshot-vm-firstrun-skip.png)）。状态：Unlocked、无 backup、无快捷方式、Startup MISSING、settingsExists=False；卸载干净。跳过后的后续升级不会重弹首次设置（T154 门槛）。 / Skip setup left Unlocked with no backup/shortcut/Startup; uninstall clean. A skipped install is not offered onboarding again on a later upgrade (T154 gating).
- **T152 旧 v0.11.2 升级回归 / Old v0.11.2 upgrade regression：** 旧任务、旧式 ASCII 快捷方式与 ProgramData marker；经友好入口运行新包并通过真实 UAC；只显示普通迁移提示（[upgrade](docs/screenshot-vm-upgrade-v0122.png)），**未出现首次设置窗口**；AutoRelock/Reminder/Startup 迁移到受信任绝对 PowerShell + 运行目录动作/WorkingDirectory（Principal/Trigger 保留），快捷方式重写、旧 marker 保留；overallState=Unlocked、无 backup；卸载清理任务/快捷方式/数据/运行目录。 / Old tasks/shortcut/marker; friendly entry + real UAC; normal migration notice only (no onboarding); tasks migrated with principals/triggers, shortcut rewritten, marker preserved; uninstall clean.
- **T154 升级/跳过门槛（最终构建）/ Upgrade and skip gating (final build)：** 复核发现原门槛会把“已安装但未配置”或“已跳过”的升级误判为全新首装；修复为部署前捕获运行目录/数据目录是否存在，任一已存在即不弹。实测：v0.12.1 未配置安装 → v0.12.2 包只显示普通部署提示、无首次设置；仅旧数据 marker（无运行目录）→ 只显示普通部署提示、marker 保留；均为 Unlocked、无 backup/Startup/快捷方式。 / Review found existing unconfigured/skipped installs could be misclassified as fresh; the gate now also requires no pre-existing runtime and no pre-existing data directory/pointer before deployment. VM: unconfigured v0.12.1 → v0.12.2 showed only the normal notice, no onboarding; marker-only old data (no runtime) → normal notice only, marker preserved; both Unlocked with no backup/Startup/shortcut.
- **T155 最终构建键盘路径 / Final-build keyboard path：** 全新首装；真实 UAC；首次设置初始焦点 Get started；VM 内发送 Enter（未鼠标点击）即执行默认三项；摘要发送 Enter 即 OK。状态：63-file manifest、health Healthy=True、Locked、backup、桌面快捷方式、Startup 指向运行目录；卸载干净。 / Fresh install; real UAC; onboarding initial focus Get started; guest Enter (no mouse click) started the defaults; summary Enter accepted OK. State: 63-file manifest, health Healthy=True, Locked, backup, desktop shortcut, Startup targeting runtime; uninstall clean.
- **T149 隔离动作助手 / Isolated action helper：** `Invoke-UpdateFirstRunActions` 桩测试覆盖全选成功、逐动作错误（记录各自异常）、全不选（不调用动作、仍查询状态）；未改真实系统。 / Stub tests passed for all-success, per-action errors, and no actions; no real system changes.
- **测试编排事件 / Test-harness incident：** 一次测试中重复的 +10 分钟计划触发器导致并发首装报错（PID 3540）；重置快照并仅保留一个首跑触发器后 T152 通过。这是测试脚本重复触发，不是产品缺陷；产品对并发首跑按设计拒绝并明确提示。 / Duplicate +10-minute scheduled test triggers caused a concurrent-first-run error (PID 3540); snapshot reset + single first-run trigger made T152 pass. Test-script duplication, not a product defect; concurrent first run is rejected by design with a clear message.
- **T153 最终构建/发布资产验证 / Final build/release verification：** 待发布后补记；VM 使用中间构建，最终重建增加文档/截图/验收日志。 / Pending/post-release; VM used an intermediate build; final rebuild adds docs/screenshots/acceptance logs.

完整记录 / Full record：[docs/vm-acceptance/README.md](docs/vm-acceptance/README.md)、[docs/TESTING.md](docs/TESTING.md)（T149–T153）。证据 / Evidence：四张 VM 截图与 v0122-*.txt/.log；VM 记录/日志/截图随绿色包 payload 提供（`docs\vm-acceptance\`、`docs\screenshot-vm-*.png`）。 / Four VM screenshots and v0122 logs; the VM record/logs/screenshots are included in the green package payload.

## 兼容与升级 / Compatibility and Upgrade

- **从 v0.11.2 升级 / From v0.11.2：** 推荐手动运行 v0.12.2 绿色包；T152 验证不弹首次设置，只显示普通迁移提示，任务/触发器/主体、快捷方式、marker 与运行目录迁移通过。旧 v0.11.2 在英文 Windows 不能创建其硬编码中文快捷方式（旧版限制）。 / Run the v0.12.2 green package manually; T152 verified no onboarding, normal migration notice, and task/trigger/principal, shortcut, marker and runtime migration. Old v0.11.2 cannot create its Chinese shortcut name on English Windows (old-version limitation).
- **从 v0.12.0/v0.12.1 升级 / From v0.12.0/v0.12.1：** 可使用内置自更新或手动运行绿色包；已有配置的 runtime 不会显示首次设置。自更新联网路径未在本轮 VM 验证（0.12.0→0.12.1 仅隔离验证；v0.12.1→v0.12.2 未实测）；更新后需退出重开。 / Use the built-in updater or run the green package manually; an already-configured runtime does not show onboarding. Live self-update network was not VM-tested this round (0.12.0→0.12.1 isolated only; v0.12.1→v0.12.2 not tested); exit/reopen after update.
- **旧 v0.11.x tag 自动更新 / Old tag updater：** 真实旧客户端路径未测试；旧版升级前指向用户可写 clone 的安全窗口无法由新版彻底消除；旧版卸载器不识别受保护运行目录。 / Live old tag-updater path was not tested; the pre-existing exposure of old user-writable tasks/launchers cannot be fully removed; old uninstallers do not recognize the runtime.

## 已知限制 / Known Limitations

- **首次设置仅全新安装 / Onboarding only for fresh installs：** 部署前已有运行目录或数据目录的安装（旧版升级、v0.12.1 未配置、跳过首次设置、普通重启）不显示；Skip 不做任何动作并保持 Unlocked，需手动锁定/在设置开启；选项均可在设置修改。 / Not shown when a runtime or data directory existed before deployment (old upgrades, unconfigured v0.12.1, skipped installs, restarts); Skip applies nothing and leaves Unlocked; change options later in Settings.
- **未签名 / Unsigned：** 无代码签名证书/工具；绿色包、manifest、脚本与自更新均不验证发布者签名；SmartScreen/杀毒可能提示；只从官方 Releases 下载并核对校验。 / No code signing; package/manifest/scripts/self-update do not verify publisher signatures; SmartScreen/AV may warn; use official Releases and verify checksum.
- **UAC/UI 自动化 / UAC and UI automation：** 本轮 UAC 由主机键盘自动化批准，引导窗口由 VM 高完整性 UI 自动化点击；不是人工点击，也不是标准用户代输管理员凭据。标准用户 UAC、多用户/多管理员未测试。 / UAC was host-keyboard-automated and dialogs clicked via VM UI automation; not manual clicks and not a standard-user credential flow. Standard-user UAC and multi-user/multi-admin were not tested.
- **未在 VM 执行 / Not exercised in VM：** Windows Update 锁定/更新/安装；Startup/Reminder 迁移后真实触发与旧 AutoRelock 实际触发；旧 tag 自动更新真实路径；自更新联网下载/重启；中文区域首次设置点选与旧中文快捷方式实测；多显示器/DPI；代码签名。 / Windows Update lock/update/install; post-migration Startup/Reminder and old AutoRelock execution; live old tag updater; live self-update network/restart; Chinese-locale onboarding clicks and legacy shortcut; multi-monitor/DPI; code signing.
- **VM 环境 / VM environment：** BIOS/MBR、Windows 在 D:；其他版本/区域/UEFI 未验证；引导截图为 en-US；中文文案仅资源覆盖。 / BIOS/MBR, Windows on D:; other builds/locales/UEFI not validated; onboarding screenshots are en-US; Chinese strings covered by resource checks only.
- **最终构建 / Final build：** 发布构建与资产见 T153（发布后补记）；VM 的 T154/T155 使用最终 63-file 构建 E712816F…；发布重建仅再增加文档/截图。 / Final build/assets are recorded in T153 after release; the VM T154/T155 runs used the final 63-file build E712816F…; the release rebuild only adds docs/screenshots.
- 其他长期限制（代码签名、旧 tag 自动更新、标准用户/多用户、自更新非原子、Startup/Reminder race、DataDir helper、直接启动 caveat、appcheck 锁等）见 [README.en.md](README.en.md) / [README.md](README.md)。 / Other standing limitations are in README.en.md / README.md.

## 验证摘要 / Verification Summary

- **T149** 首次设置动作助手隔离桩测试（全选成功/逐动作错误/全不选）。 / Isolated Invoke-UpdateFirstRunActions stubs (success/per-action errors/no actions).
- **T150** 真实 VM 默认首次设置：三项默认应用、摘要、Locked/backup/快捷方式/Startup、健康、卸载；友好入口。 / Real VM default onboarding: defaults applied, summary, state, health, uninstall; friendly entry.
- **T151** 真实 VM Skip：无 backup/快捷方式/Startup、Unlocked、提示、卸载。 / Real VM skip: no backup/shortcut/Startup, Unlocked, info, uninstall.
- **T152** 真实 VM 旧 v0.11.2 升级回归：不弹引导、普通迁移提示、任务/快捷方式/marker、卸载；友好入口。 / Real VM old v0.11.2 regression: no onboarding, migration notice, tasks/shortcut/marker, uninstall; friendly entry.
- **T154** 升级/跳过门槛：v0.12.1 未配置与 marker-only 旧数据升级均不弹首次设置、Unlocked/无 backup/Startup/快捷方式。 / Upgrade/skip gating: unconfigured v0.12.1 and marker-only old data upgrades showed no onboarding; Unlocked/no backup/Startup/shortcut.
- **T155** 最终构建键盘路径：Enter 执行默认三项、摘要 Enter OK、状态与卸载通过。 / Final-build keyboard path: Enter applied defaults, summary Enter OK, state and uninstall passed.
- **T153** 最终构建/发布资产：待发布后补记。 / Final build/release assets: pending/post-release.
- T142–T148（v0.12.1）继续有效；855/855 英文资源覆盖；T150-T152 使用中间构建，T154/T155 使用最终 63-file 构建；发布构建/资产见 T153。 / T142–T148 (v0.12.1) remain valid; 855/855 English strings covered; T150-T152 used intermediate builds, T154/T155 used the final 63-file build; release build/assets in T153.
- 证据 / Evidence：[docs/TESTING.md](docs/TESTING.md)、[docs/vm-acceptance/README.md](docs/vm-acceptance/README.md)、四张 VM 截图与 v0122 日志。 / docs/TESTING.md, docs/vm-acceptance/README.md, four VM screenshots and v0122 logs.

## 许可证 / License

MIT。见 [LICENSE](LICENSE)。 / MIT. See [LICENSE](LICENSE).

---

**相关文档 / Related:** [README.md](README.md) · [README.en.md](README.en.md) · [CHANGELOG.md](CHANGELOG.md) · [docs/TESTING.md](docs/TESTING.md)
