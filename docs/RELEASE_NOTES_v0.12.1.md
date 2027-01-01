# WinUpdateLock v0.12.1 — 设置 OK、真实管理员 VM 验收与英文快捷方式修复 / Settings OK, Real Admin VM Acceptance, and English Shortcut Fix

发布日期 / Release date: 2027-01-01

## 下载 / Download

- **绿色包 / Portable package:** `WinUpdateLock-v0.12.1-portable.zip`
- **校验文件 / Checksum:** `WinUpdateLock-v0.12.1-portable.zip.sha256`
- **发布页 / Release:** [GitHub Releases v0.12.1](https://github.com/xiyan1314/win-update-lock/releases/tag/v0.12.1)
- 只从官方 Releases 下载。当前版本**未签名**；首次运行的真实 UAC 提示是你对该绿色包的信任决定，包内 `release-manifest.json` 与 SHA-256 只能校验内容完整性，不能证明发布者。
- Download only from official Releases. This build is **unsigned**; the real UAC prompt on first run is your trust decision for the package. The bundled `release-manifest.json` and SHA-256 check content integrity, not publisher identity.
- **T148**（最终构建/发布资产验证）在发布后补记；本轮 VM 验收使用的是 v0.12.1 中间构建，最终发布重建仅增加文档/截图。 / **T148** (final build/release asset verification) is pending/post-release; VM acceptance used a v0.12.1 intermediate build, and the final release rebuild only adds docs/screenshots.

## 更新摘要 / Summary

- **设置主按钮 保存→确定 / English Save→OK：** 主按钮由“保存”改为“确定”（英文 OK）；行为不变——确定保存并关闭，Enter 确认，取消/Esc 取消；主题与界面语言仍为即时保存，语义不变。隔离 GUI 测试 T142 与真实 VM 设置截图均确认。 / **The Settings primary button is now 确定 / OK (formerly Save / 保存):** behavior is unchanged — OK saves and closes, Enter accepts, Cancel/Esc cancels; theme and language remain immediate-save controls. Isolated GUI test T142 and the real VM Settings screenshot confirm it.
- **真实管理员 Windows 11 VM 验收：** 完成了干净首装（真实 UAC、Program Files、ACL、manifest/健康）、旧 v0.11.2 任务/快捷方式/数据迁移、绿色包卸载、运行目录自身卸载（inline 清理），见 T143–T147。 / **Real administrator Windows 11 VM acceptance:** clean first-run (real UAC, Program Files, ACL, manifest/health), old v0.11.2 task/shortcut/data migration, package uninstall, and runtime self-uninstall (inline cleanup) were exercised; see T143–T147.
- **英文 Windows 快捷方式修复：** 新装/保存优先创建 ASCII `WinUpdateLock.lnk`；旧中文名 `Windows更新开关.lnk` 仍被识别并迁移；设置位置检测与卸载兼容两种名称。旧 v0.11.2 自身仍无法在英文 Windows 创建中文名快捷方式（旧版限制；VM 测试使用等价 ASCII 旧式快捷方式）。 / **English-Windows shortcut fix:** fresh installs/saves now create ASCII `WinUpdateLock.lnk`; legacy `Windows更新开关.lnk` is still detected and migrated; settings location detection and uninstall handle both names. Old v0.11.2 itself still cannot create its Chinese-named shortcut on English Windows (old-version limitation; the VM test used an equivalent ASCII legacy shortcut).
- **其余行为与 v0.12.0 一致：** 绿色包/受保护运行目录、强制 manifest、Release 资产优先自更新、运行目录感知卸载、受保护 DataDir 中的临时 SYSTEM helper，以及 821 条英文资源。 / **Everything else remains as v0.12.0:** green package/protected runtime, mandatory manifest, Release-asset-first self-update, runtime-aware uninstall, ephemeral SYSTEM helper from protected DataDir, and 821 English resource strings.

## 真实管理员 Windows 11 VM 验收 / Real Administrator VM Acceptance

环境 / Environment：VMware Workstation 17.6.3；4 vCPU / 4 GB / 80 GB 虚拟盘 / NAT；Windows 11 Pro 26H2（build 26300.9457，en-US）；BIOS/MBR（26H2 ISO 在该 VMware EFI 下 CD 引导超时）；Windows 安装在 D:（C: 为 500 MB 引导分区）；UAC 保持默认（EnableLUA=1、ConsentPromptBehaviorAdmin=5、PromptOnSecureDesktop=1）。UAC 提示由用户在 VMware 控制台点击批准，未绕过。宿主机只临时启用 VMware Authorization Service，验收后恢复；宿主机自身未部署产品。

- **T143 干净首装 / Clean first-run：** 中等完整性进程启动 GUI → 真实 UAC → 高完整性入口部署到 `D:\Program Files\WinUpdateLock`（验证非 C: 的受信任 Program Files 解析）。owner=Administrators，reparse=False；ACL：SYSTEM/Administrators FullControl、Users ReadAndExecute；manifest 27 files v0.12.1；Healthy=True、ManifestValid=True；显示部署成功提示；运行目录 GUI 与设置窗口显示 OK；数据目录存在。证据：`clean-verified.txt`、`firstrun-clean.log`、`screenshot-vm-uac.png`、`screenshot-vm-deploy-notice.png`、`screenshot-vm-settings-ok.png`。
- **T144 从绿色包卸载 / Clean package uninstall：** 退出码 0；Windows Update 恢复路径运行（无备份，按默认值恢复）；运行目录与数据删除；无失败项；绿色包保留。证据：`uninstall-clean.log`。
- **T145 旧 v0.11.2 升级迁移 / Old v0.11.2 migration：** 旧 Core 创建 AutoRelock/Reminder/Startup 任务、ProgramData marker 和旧式快捷方式；旧 v0.11.2 硬编码中文快捷方式名在 en-US 无法保存，因此测试使用等价 ASCII `WinUpdateLock.lnk` 替身。新绿色包经真实 UAC 部署并迁移：三个任务的 Execute 改为受信任绝对 PowerShell，动作/WorkingDirectory 指向运行目录；Principal 与 Trigger 保留；旧快捷方式重写为运行目录并迁移图标；ProgramData marker 保留；旧 clone 仍在但不再被引用；显示迁移成功提示。证据：`old-state2.txt`、`old-verified.txt`、`firstrun-old.log`、`screenshot-vm-migration-notice.png`。
- **T146 英文 Windows 快捷方式修复 / Shortcut fix：** 在英文 VM 上，运行目录 Core 调用 `Set-UpdateDesktopLauncher -Location currentUser` 删除并重新创建了已有的迁移后 ASCII 快捷方式（不是从无快捷方式的全新状态开始），确认目标/参数/工作目录/图标正确、owned=True、旧中文名文件不存在；旧式 ASCII 快捷方式经新包迁移重写成功；隔离归属测试覆盖中文/ASCII 名称与描述。无既有快捷方式的全新创建路径未单独 VM 测试。证据：`launcher-test.log`。
- **T147 运行目录自身卸载 / Runtime self-uninstall：** 从运行目录执行卸载，退出码 0；删除 Reminder/Startup、取消 AutoRelock、删除快捷方式与数据；进程退出后通过内联 `EncodedCommand` 删除 `D:\Program Files\WinUpdateLock`（不在 `%TEMP%` 写清理脚本）；绿色包保留；无残留任务/快捷方式/运行目录。证据：`uninstall-runtime.log`。
- **T142 设置 OK（隔离 GUI）/ Settings OK (isolated GUI)：** zh-CN 按钮文本“确定”，en-US 为“OK”；点击保存 CloseToTray 并关闭；Enter=AcceptButton、Esc=Cancel 映射覆盖；主题/语言即时保存不变；真实 VM 设置截图确认 OK。

完整记录 / Full record：[docs/vm-acceptance/README.md](docs/vm-acceptance/README.md)、[docs/TESTING.md](docs/TESTING.md)（T142–T147）；VM 记录、日志与四张 VM 截图随绿色包 payload 提供（`docs\vm-acceptance\`、`docs\screenshot-vm-*.png`）。The VM record, logs and four VM screenshots are included in the green package payload. 截图 / Screenshots：[UAC](docs/screenshot-vm-uac.png)、[部署提示](docs/screenshot-vm-deploy-notice.png)、[设置 OK](docs/screenshot-vm-settings-ok.png)、[迁移提示](docs/screenshot-vm-migration-notice.png)。关键日志 / Key logs：[clean-verified.txt](docs/vm-acceptance/clean-verified.txt)、[old-state2.txt](docs/vm-acceptance/old-state2.txt)、[old-verified.txt](docs/vm-acceptance/old-verified.txt)、[launcher-test.log](docs/vm-acceptance/launcher-test.log)、[uninstall-clean.log](docs/vm-acceptance/uninstall-clean.log)、[uninstall-runtime.log](docs/vm-acceptance/uninstall-runtime.log)、[firstrun-clean.log](docs/vm-acceptance/firstrun-clean.log)、[firstrun-old.log](docs/vm-acceptance/firstrun-old.log)、[uac-test.log](docs/vm-acceptance/uac-test.log)、[uac-elevated.txt](docs/vm-acceptance/uac-elevated.txt)。

**本轮 VM 未覆盖 / Not covered in this VM：** 代码签名与自更新签名验证；标准用户代输管理员凭据与多管理员/多用户；旧 v0.11.x 通过 tag 源码自动更新的真实旧客户端路径（本轮测试的是手动绿色包迁移）；中文区域下旧中文名快捷方式的真实创建/迁移（仅隔离归属/迁移测试）；无既有快捷方式时的新装 ASCII 快捷方式创建路径未单独 VM 测试（T146 是删除/重建已有迁移后的 ASCII 快捷方式）；Windows Update 锁定/更新/安装流程（卸载使用无备份/默认值恢复）；Startup/Reminder 迁移后的真实触发执行与旧 AutoRelock 实际触发；自更新联网下载/重启（0.12.0→0.12.1 仅隔离测试）；多显示器/DPI。UAC 提示由用户手动批准，不是自动化测试。VM 为 BIOS/MBR、Windows 在 D:，其他版本/区域/UEFI 未验证。 / See the gaps above: code signing/self-update signatures; standard-user UAC and multi-admin/multi-user; live old v0.11.x tag-updater path (this round tested manual green-package migration); real Chinese-locale legacy Chinese shortcut creation/migration (isolated ownership tests only); Windows Update lock/update/install (uninstall used the no-backup/defaults restore path); Startup/Reminder and old AutoRelock execution; network self-update/restart (0.12.0→0.12.1 was isolated only); multi-monitor/DPI. UAC prompts were manually approved, not automated. The VM was BIOS/MBR with Windows on D:; other builds/locales/UEFI were not validated.

## 升级与兼容 / Upgrade and Compatibility

- **从 v0.12.0 升级 / From v0.12.0：** 可运行内置自更新（优先 Release 资产 `WinUpdateLock-v0.12.1-portable.zip` 与可选 `.sha256`，仍需强制 manifest 校验与 runtime ACL/健康检查；无 Release 资产时回退 tag 源码包但 manifest 仍强制），或手动运行 v0.12.1 绿色包。更新后需退出重开；网络路径本轮未在 VM 中执行，仅隔离验证 0.12.0→0.12.1。 / Use the built-in updater (prefers the Release asset `WinUpdateLock-v0.12.1-portable.zip` with optional `.sha256`; mandatory manifest and runtime ACL/health checks still apply; tag-source fallback still requires a manifest) or run the v0.12.1 green package manually. Exit/reopen after updating; the network path was not exercised in the VM (only isolated 0.12.0→0.12.1).
- **从 v0.11.x 升级 / From v0.11.x：** 推荐手动运行 v0.12.1 绿色包；VM 已验证 v0.11.2→v0.12.1 的任务/触发器/主体、快捷方式、数据 marker 与运行目录迁移。旧 tag 自动更新真实路径未测试；旧 v0.11.2 自身无法在英文 Windows 创建中文名快捷方式（旧版限制），旧 v0.11.x 卸载器也不识别受保护运行目录；升级后请使用新版卸载程序。 / Run the v0.12.1 green package manually; the VM verified v0.11.2→v0.12.1 task/trigger/principal, shortcut, data-marker and runtime migration. The live old tag-updater path was not tested; old v0.11.2 cannot create its Chinese shortcut name on English Windows (old-version limitation), and old v0.11.x uninstallers do not recognize the protected runtime; use the new uninstaller after upgrading.
- **数据与锁定状态 / Data and lock state：** 升级不重置 ProgramData 数据、备份或 Windows Update 锁定状态；绿色包在部署后可移动/删除。 / Upgrading does not reset ProgramData data, backups or the Windows Update lock state; the green package can be moved/deleted after deployment.

## 已知限制 / Known Limitations

- **未签名 / Unsigned：** 缺少代码签名证书/工具；v0.12.1 绿色包、manifest 与脚本均未签名，自更新不验证发布者签名；只依赖 HTTPS、可选 Release `.sha256` 与强制 manifest 完整性。首次运行 UAC 提权后执行的仍是绿色包内代码，请只从官方 Releases 下载并核对校验文件。 / No code-signing certificate/tool is available; the v0.12.1 package, manifest and scripts are unsigned, and self-update does not verify a publisher signature; only HTTPS, the optional Release `.sha256` and mandatory manifest integrity are checked. The elevated first run executes code from the package; download only from official Releases and verify the checksum.
- **UAC/多用户范围 / UAC and multi-user scope：** 本轮 VM 使用管理员账户并由用户手动批准真实 UAC；标准用户代输管理员凭据、多管理员/多用户与任务名冲突未测试。当前按单管理员所有者/单用户设计；标准用户 profile 下的包可能管理员读不到。 / The VM used an Administrator account with manually approved real UAC; standard-user credential entry, multi-admin/multi-user and task-name conflicts were not tested. The design targets a single administrator owner/single-user setup; a package inside a standard user's profile may be unreadable to an administrator.
- **旧客户端 / Old clients：** 旧 v0.11.x tag 自动更新路径未用真实旧客户端测试；旧版升级前指向用户可写 clone 的安全窗口无法被新版彻底消除；旧版卸载器不识别运行目录。 / The live old v0.11.x tag-updater path was not tested with a real old client; the pre-existing exposure of old user-writable tasks/launchers cannot be fully eliminated; old uninstallers do not recognize the runtime.
- **快捷方式 / Shortcuts：** 新装使用 ASCII `WinUpdateLock.lnk`，旧 `Windows更新开关.lnk` 仍识别/迁移；中文区域下旧中文名快捷方式的真实创建/迁移未在 VM 直接测试（仅隔离归属/迁移测试）；T146 的英文 VM 测试是删除/重建已有迁移后的 ASCII 快捷方式，无既有快捷方式时的新装创建路径未单独 VM 测试。 / Fresh installs use ASCII `WinUpdateLock.lnk`; legacy `Windows更新开关.lnk` is still recognized/migrated; real Chinese-locale creation/migration of the legacy Chinese name was not directly VM-tested (isolated ownership/migration tests only).
- **自更新与并发 / Self-update and concurrency：** 自更新不是原子目录切换，取消/超时/失败可能留下不完整文件（会尝试回滚，失败后重跑绿色包修复）；0.12.0→0.12.1 仅隔离测试，联网下载/重启未 VM 验证；Startup/Reminder 任务不持操作锁，替换瞬间存在极短竞态；迁移失败会阻断启动并保留待重试标记。 / Self-update is not an atomic directory swap; cancellation/timeout/failure may leave incomplete files (rollback is attempted; rerun the green package on failure). 0.12.0→0.12.1 was isolated only; network download/restart was not VM-tested. Startup/Reminder tasks do not take the operation lock, so a very short replacement race remains; migration failure blocks launch and leaves a pending marker.
- **VM 未执行 / Not exercised in the VM：** Windows Update 锁定/更新/安装；Startup/Reminder 迁移后真实触发与旧 AutoRelock 实际触发；多显示器/DPI；UEFI 系统；其他 Windows 版本/区域。卸载使用无备份/默认值恢复路径，不代表完整锁定→解锁验证。 / Windows Update lock/update/install; post-migration Startup/Reminder and old AutoRelock execution; multi-monitor/DPI; UEFI; other Windows builds/locales. Uninstall used the no-backup/defaults restore path, not a full lock→unlock test.
- **最终构建验证 / Final build verification：** T148（最终构建/发布资产）在发布后补记；本轮验收使用中间构建，最终重建增加文档/截图。 / T148 (final build/release assets) is pending/post-release; acceptance used an intermediate build; the final rebuild adds docs/screenshots.
- 其他长期限制（Start-UiJob appcheck 持操作锁、-DataPath 所有者要求、应急上锁不处理更新任务、DataDir helper、直接启动不重跑全量 manifest/ACL 等）见 [README.md](README.md) / [README.en.md](README.en.md)。 / Other standing limitations are in [README.md](README.md) / [README.en.md](README.en.md).

## 验证摘要 / Verification Summary

- **T142** 设置 OK/确定 隔离 GUI 测试：zh-CN 确定、en-US OK；点击保存 CloseToTray 并关闭；Enter=AcceptButton、Esc=Cancel；主题/语言即时保存不变。 / Settings OK: zh-CN 确定, en-US OK; click saves CloseToTray and closes; Enter=AcceptButton, Esc=Cancel; theme/language immediate-save unchanged.
- **T143** 真实管理员 VM 干净首装：真实 UAC、Program Files/ACL、manifest 27 files、Healthy/ManifestValid、部署提示、运行时 OK 设置。 / Real admin VM clean first-run: real UAC, Program Files/ACL, manifest 27 files, Healthy/ManifestValid, deploy notice, runtime OK Settings.
- **T144** 真实 VM 从绿色包卸载：exit 0，无备份/默认值恢复，运行目录/数据删除，包保留。 / Real VM package uninstall: exit 0, no-backup/defaults restore, runtime/data removed, package kept.
- **T145** 真实 VM 旧 v0.11.2 升级迁移：任务/触发器/主体、快捷方式、数据 marker 保留；旧中文名限制以 ASCII 旧式快捷方式替身测试。 / Real VM old v0.11.2 migration: tasks/triggers/principals, shortcut and data marker preserved; old Chinese-name limitation tested with an ASCII legacy shortcut stand-in.
- **T146** 英文 Windows 快捷方式兼容缺陷发现与修复：ASCII 新装/保存，旧中文名识别/迁移，设置/卸载兼容两种名称。 / English-Windows shortcut fix: ASCII fresh installs/saves, legacy Chinese name recognized/migrated, settings/uninstall handle both.
- **T147** 真实 VM 运行目录自身卸载：exit 0，任务/快捷方式/数据删除，进程退出后 inline 清理运行目录，包保留。 / Real VM runtime self-uninstall: exit 0; tasks/shortcut/data removed; runtime cleaned after exit via inline command; package kept.
- **T148** 最终 v0.12.1 构建/发布资产验证：待发布后补记。 / Final v0.12.1 build/release asset verification: pending/post-release.
- 隔离测试 T131–T141（v0.12.0）继续有效；821 条英文资源已核对；VM 验收使用中间构建，最终构建待 T148。 / Isolated tests T131–T141 (v0.12.0) remain valid; 821 English strings were checked; VM acceptance used an intermediate build, with the final build pending T148.
- 证据 / Evidence：[docs/TESTING.md](docs/TESTING.md)（T142–T147）、[docs/vm-acceptance/README.md](docs/vm-acceptance/README.md)、四张 VM 截图与 VM 日志目录；VM 记录、日志与截图随绿色包 payload 提供。 / [docs/TESTING.md](docs/TESTING.md) (T142–T147), [docs/vm-acceptance/README.md](docs/vm-acceptance/README.md), four VM screenshots and the VM log directory.

## 许可证 / License

MIT。见 [LICENSE](LICENSE)。 / MIT. See [LICENSE](LICENSE).

---

**相关文档 / Related:** [README.md](README.md) · [README.en.md](README.en.md) · [CHANGELOG.md](CHANGELOG.md) · [docs/TESTING.md](docs/TESTING.md)
