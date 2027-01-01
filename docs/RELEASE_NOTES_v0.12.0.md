# WinUpdateLock v0.12.0 — 绿色便携版 / Portable Green Release

发布日期：2027-01-01

## 下载 / Download

- **绿色版压缩包**：WinUpdateLock-v0.12.0-portable.zip
- **校验文件**：WinUpdateLock-v0.12.0-portable.zip.sha256
- 下载地址：[GitHub Releases](https://github.com/xiyan1314/win-update-lock/releases)
- 只从官方 Releases 下载；当前版本**未签名**。首次运行时的 UAC 提示代表你信任该绿色包；打包内的 release-manifest.json 只能校验包内完整性，不能证明发布者。

## 这个版本解决什么

v0.12.0 把运行方式从“直接在 git clone/下载目录里跑”升级为绿色包 + 受保护运行时：

- 首次运行会校验 release-manifest.json、文件哈希和脚本语法，把运行文件部署到 C:\Program Files\WinUpdateLock，并只从该受保护目录启动。
- 持久计划任务（WinUpdateLock-AutoRelock、WinUpdateLock-Startup、WinUpdateLock-Reminder）和桌面/开始菜单/任务栏快捷方式会迁移到受保护运行目录；绿色包在部署后可移动或删除。
- 受保护运行目录 owner 为 Administrators，ACL 仅 Administrators/SYSTEM 可写、Users 读执行；部署/自更新时校验 manifest 全部哈希、owner/ACL 和重解析点。
- CLI、GUI、Reminder、autolock 均带运行时部署/迁移守卫；迁移失败会阻断启动并保留待重试标记，直到迁移成功。
- 卸载识别受保护运行目录：从绿色包运行时直接删除并验证；从运行目录自身卸载时使用内联 EncodedCommand 延迟清理，不再创建 %TEMP% 下的提权清理脚本；任务/快捷方式清理失败时保留数据与运行目录并返回非零。
- 自更新优先使用 Release 绿色资产 + .sha256 + manifest 校验，在 ACL 保护的数据目录中临时解压，备份、复制、收紧 ACL 并校验，失败回滚；更新后需退出重开。
- 提权链环境加固：Core 在加载任何 PowerShell 模块/自提权前把 PSModulePath 收紧为系统模块目录；.cmd 启动器也先清理 PSModulePath；PowerShell、schtasks、cmd、shutdown、explorer 路径改用 Environment.SystemDirectory 或已知文件夹，不再读取 SystemRoot/ProgramFiles 环境变量，阻断同用户用户模块目录劫持提权迁移。
- 仓库新增完整英文 README、双语发布说明和可复现的绿色包构建脚本；英文资源 821 条。

## 首次运行 / First run

1. 建议使用 64 位 Windows 11 与 64 位 Windows PowerShell 5.1。
2. 解压 WinUpdateLock-v0.12.0-portable.zip；可选核对 .sha256。
3. 双击 UpdateLock.GUI.cmd 并同意 UAC；首次运行会校验并部署到 C:\Program Files\WinUpdateLock，显示成功/迁移提示后打开界面。
4. 若检测到仍运行的旧版/后台任务、更新会话或迁移失败，会报错并停止启动；请从托盘完全退出后重试。
5. 部署完成后可移动/删除解压目录；之后的启动器、任务和自更新均使用受保护运行目录。

数据仍位于 C:\ProgramData\WinUpdateLock（可在界面中迁移）。升级不会重置设置、备份或 Windows 更新锁定状态。

## 从 v0.11.x 升级 / Upgrading from v0.11.x

推荐直接下载并运行 v0.12.0 绿色包一次，让新版入口部署受保护运行目录并迁移任务/快捷方式。

旧 v0.11.x 客户端仍会查询 GitHub tags 并看到 v0.12.0，可能把源码包覆盖到旧 clone；重启后新版入口会触发部署/迁移。旧版在升级前已存在的安全窗口（任务指向用户可写目录）无法由新版彻底消除；升级前请避免在不可信目录运行旧 clone，升级后确认任务指向 C:\Program Files\WinUpdateLock。旧 v0.11.x 卸载器不识别受保护运行目录，升级后请使用新版卸载程序。

## 安全边界与已知限制 / Security boundaries and known limitations

- **未签名**：缺少可用代码签名证书与签名工具；v0.12.0 绿色包、manifest 和脚本均未签名。首次运行 UAC 提权后执行的仍是绿色包内代码，标准用户可写下载目录中的包在 UAC 同意前后可能被替换；staging/清单不能替代代码签名。请只从官方 Releases 下载、核对 SHA-256，并在受控管理员账户下运行。
- **自更新不验签**：只依赖 HTTPS、Release 资产 SHA-256（若发布）和 manifest 完整性；不能防止 GitHub 账户或官方资产被篡改。
- **同用户环境信任边界**：PSModulePath 与系统二进制路径已按系统 API/系统模块目录收紧（见 T141）；但同用户中完整性进程仍可持久篡改其他用户环境变量（如 .cmd 初始 %SystemRoot% 或 ProgramData 覆盖；后者另有数据目录所有者/ACL 校验），属于 UAC 同用户信任边界；请从官方 Releases 下载并优先双击 .cmd 让 Core 清理环境后自行提权，不要直接以管理员身份运行 .cmd。
- **标准用户 UAC / 多用户**：标准用户输入管理员凭据时，当前用户桌面、Startup/Reminder 任务会绑定到管理员账户；任务名为全机固定名，不同用户会互相覆盖；当前按单管理员所有者/单用户设计。包位于标准用户 profile 下时管理员可能读不到。
- **直接启动校验**：从桌面或任务直接启动受保护运行目录时不会重新执行全量 manifest/ACL 扫描（部署和自更新时已校验）；管理员对 Program Files 的篡改不在保护范围。
- **任务迁移/并发**：部署会拒绝运行中的 WinUpdateLock 进程、更新会话和卡住的操作锁，并使用全局部署互斥量；但 Startup/Reminder 任务不获取操作锁，替换瞬间仍可能存在极短竞态。迁移失败会阻断启动并保留标记；无法迁移的旧任务/快捷方式会被删除并给出警告，必要时可在设置中重新启用。
- **自更新**：在运行中的 GUI 进程内替换受保护运行目录文件并要求退出重开，不是原子目录切换；取消/超时/失败可能留下不完整文件（会尝试回滚），失败后请重新运行绿色包修复。
- **真实管理员/UAC 验收**：本轮运行时部署、自更新、任务/快捷方式迁移、卸载清理和清单/构建均在隔离临时副本/桩中验证；真实管理员/UAC、Program Files 首装/ACL、真实任务注册、旧 v0.11.x 自更新和多用户场景尚未在干净管理员 VM 中完成验收。
- 其他长期限制见 README.md / README.en.md：Start-UiJob 对只读 appcheck 仍持操作锁、-DataPath 提权所有者要求、非管理员任务可见性、应急上锁不处理更新任务、窗口/状态主题/DPI 测试范围等。
- 代码签名发布与自更新签名验证仍为后续工作。

## 验证摘要 / Verification summary

- 绿色 zip 构建与自校验通过：27 个 payload 文件 + release-manifest.json，共 28 个归档文件，SHA-256 文件随附。
- 隔离验证覆盖：受保护运行目录首次/重复部署、任务迁移/失败回退/查询错误、快捷方式归属匹配、进程检测、迁移待重试标记与通知门控、卸载直接删除/失败保留、0.12.0→0.12.1 Release 资产自更新（.sha256 + manifest + 健康校验）、PSModulePath 用户模块劫持对照/阻断（T141）。
- 8 个产品脚本 parser 0 错误；6 个中文脚本单 BOM，Localization/SystemTaskAction 无 BOM；T() 与英文资源 821/821，missing=0/extra=0。
- 详细记录：docs/TESTING.md（T131-T141）。

## 许可证

MIT。见 LICENSE。
