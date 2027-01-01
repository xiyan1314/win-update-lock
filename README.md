# WinUpdateLock

[English](README.en.md) | 简体中文

> **Windows Update only when you ask.**
> 让 Windows 更新只在你点击的时候发生：默认永久锁定，想更新时点“我要更新”，更新完自动再锁。

WinUpdateLock 是一个用于 Windows 11 的更新控制器：

- **默认永久锁死** Windows 自动更新，重启后也不会自己恢复；
- 你**主动**点击“我要更新”时，临时解锁 Windows 更新，列出可用更新让你勾选，安装完成后**自动重新上锁**；
- 上锁前会动态备份原始状态，随时可以还原；
- 提供图形界面（WinForms）和命令行两种方式。

当前版本：**v0.12.2**（绿色便携包 + 受保护运行目录 + 图形界面 + 命令行的 Windows 更新控制；现代卡片界面、主题（跟随系统/浅色/深色）、日志筛选、快捷键、自身软件更新与更新说明、卸载程序、托盘状态图标、单实例、更新模式、超时守护与选择窗口自动关闭、功能更新显示、安全更新预设、更新完成后自动重启、更新组件自动查找、诊断与修复、每月更新提醒、设置与桌面启动器、数据与历史、自定义程序数据目录、界面语言（跟随系统 / 简体中文 / English）、Per-Monitor V2 高 DPI、后台作业取消/超时、多会话并发隔离、绿色便携包与受保护运行目录、旧任务/快捷方式迁移、Release 资产自更新）。实测环境：Windows 11 25H2 家庭中文版（64 位），Windows PowerShell 5.1；需要 64 位 Windows 11 与 64 位 Windows PowerShell。

> v0.12.2：首次使用闭环。全新首装完成部署后弹出“首次设置”窗口，默认勾选“立即锁定 Windows 更新”“在当前用户桌面创建快捷方式”“登录 Windows 时自动启动到托盘”；点 Get started 后依次执行并显示结果摘要；Skip setup/关闭窗口则不修改系统并给出提示。绿色包顶层新增 `1-一键安装并启动.cmd`（调用原入口）和 `0-先看我.txt`；部署提示不再假设已创建启动器。首次设置仅在真正的全新首装出现（部署前无受保护运行目录、无程序数据目录/指针，且无迁移/备份/设置/Startup/启动器）；已有安装（含 v0.12.1 未配置、跳过首次设置）与旧版数据升级均不弹。VM 实测（Windows 11 Pro 26H2 en-US）：默认三项生效（Locked/backup/桌面快捷方式/Startup）、跳过路径（Unlocked/无 backup/无快捷方式/无 Startup）、旧版升级回归与卸载均通过（T150-T152、T154、T155）；UAC 为真实提示，首次设置/摘要/跳过窗口由 VM 内 UI 自动化点击；截图见 docs/screenshot-vm-firstrun-*.png。未覆盖标准用户/多用户、中文区域实机点选、旧 tag 自动更新、自更新联网、Windows Update 引擎等；仍未签名。
>
> v0.12.1：设置窗口主按钮由“保存”改为“确定”（英文界面 OK），行为不变（保存并关闭；Enter 确认；取消/Esc 取消）；修复英文 Windows 上桌面启动器硬编码中文文件名导致 WScript.Shell 无法保存的问题——新装/保存优先使用 ASCII WinUpdateLock.lnk，旧 Windows更新开关.lnk 仍识别、迁移、设置检测和卸载清理。本轮在 VMware Workstation 新建 Windows 11 Pro 26H2 build 26300.9457 en-US 临时管理员 VM，完成真实 UAC 干净首装（Program Files、owner/ACL、manifest/健康检查）、旧版 v0.11.2 任务/快捷方式/数据迁移、绿色包卸载与运行目录自身卸载，证据见 docs/vm-acceptance/README.md 与 docs/screenshot-vm-*.png。VM 限制：26H2 ISO 在该 VMware EFI 下引导超时改用 BIOS/MBR，Windows 安装在 D:（运行目录实际为 D:\Program Files\WinUpdateLock），UAC 由用户真实点击批准；未覆盖代码签名/自更新签名、标准用户 UAC、多用户、旧 tag 自动更新真实客户端、中文区域旧快捷方式实机、Windows Update 锁定/更新流程与自更新联网。
>
> v0.12.0：绿色便携版与受保护运行时。下载 GitHub Releases 的 WinUpdateLock-v0.12.0-portable.zip，首次运行以管理员权限校验 release-manifest.json、文件哈希与脚本语法，把运行文件部署到 C:\Program Files\WinUpdateLock（owner Administrators，ACL 仅 Administrators/SYSTEM 可写、Users 读执行），再从受保护目录启动；数据仍在 C:\ProgramData\WinUpdateLock（可迁移）。持久任务（AutoRelock/Startup/Reminder）和快捷方式会迁移到受保护运行目录，绿色包可移动/删除；CLI、GUI、Reminder、autolock 都带运行时部署/迁移守卫，迁移失败会阻断启动并保留待重试标记。软件自更新优先使用 Release 绿色资产 + .sha256 + manifest 校验，下载/解压位于受 ACL 保护的数据目录，备份、复制、重新收紧 ACL 并校验，需要退出重开；无 Release 资产时回退标签源码包但仍要求 manifest。卸载识别受保护运行目录：从绿色包运行时直接删除并验证；从运行目录自身卸载时使用内联 EncodedCommand 延迟清理，不再创建 %TEMP% 提权脚本；任务/快捷方式清理失败会保留运行目录与数据并返回非零。新增英文 README、构建脚本与 821 条英文资源。**首次运行仍是在 UAC 下执行未签名绿色包内代码：staging 不能替代代码签名；标准用户代输管理员凭据时任务/快捷方式归属管理员账户；v0.11.x 旧客户端仍会看到 v0.12.0 tag 并可能把源码包覆盖到旧 clone，之后重启会触发新部署逻辑，建议直接运行绿色包；真实管理员/UAC 与 Program Files 首装尚未在干净 VM 完成验收。** 代码签名与发布签名校验仍延后。
>
> v0.11.3（未单独发布，包含在 v0.12.0 中）：安全与可靠性加固（经多轮独立审查与复审修正）。管理员态数据操作对数据目录、引导指针、备份、设置、自动查找缓存、更新模式标记等只信任 Administrators/SYSTEM 所有者，并在启动时同时收紧默认指针目录与自定义目录的 ACL；data-dir.json、-DataPath 和迁移目标使用同一路径白名单：拒绝系统/程序/共享用户资料根、包含受保护目录的父级、物理重定向和经过符号链接/目录联接的路径，含联接的数据树也会被拒绝。恢复服务 ACL/启动类型时，除基线和自动发现的服务外，也接受所有者/完整性校验通过的备份中记录的额外更新服务；卸载恢复校验会忽略 Windows 自然新增或移除的任务以及不存在的非基线服务，但仍对备份中原本启用却仍禁用的任务、服务启动类型/ACL/策略未恢复或枚举不完整判失败。超时守护在首次超时后每 5 分钟重试最长 24 小时；autolock 先以零等待尝试操作互斥量，拿不到或正常上锁失败时执行应急上锁（服务、策略和服务键 ACL，不处理更新任务、不使用共享 SYSTEM 辅助任务），仅成功后删除守护任务。设置保存以当前已保存值为基线，只对改动控件重放启动项/桌面启动器/提醒副作用；无改动保存不写设置文件、不重放副作用；数据目录迁移按操作锁→设置锁顺序串行化。任务枚举的额外任务读取、后备未找到分类和自检二次枚举已修正；LogDir 仅接受盘符绝对或 UNC 路径，提醒任务改用绝对 schtasks.exe。语言选择约 0.25 秒后自动保存，关闭设置时提交尚未落盘的最后选择（立即取消也会提交并在实际语言变化时重启）；提示与确认框文案同步；英文资源 755 条。代码签名发布仍未能完成，当前版本未签名；自更新仍未校验签名。
>
> 复审补充（v0.11.3）：全部共享/系统已知文件夹（公共开始菜单、模板、公共文档/图片/音乐/视频、公共管理工具、OEM Links、Users\Default 等）及其子路径也禁止作为数据目录；正常上锁结束前复核最终状态，未达到 Locked 不删除守护任务，autolock 转入应急或等待重试，应急上锁会校验全部目标服务的启动类型、服务键 ACL 与停止状态；无有效备份或备份任务列表为空时，卸载恢复校验要求所有当前更新任务已启用；提醒副作用使用合并后的已保存日期/时间，无改动保存会从磁盘刷新进程内设置；已保存语言更改但其他系统副作用失败时，错误提示会说明关闭设置后将重启，关闭设置仍会应用语言；在语言防抖窗口内点击“诊断与修复...”会先处理待提交语言，若需要重启则诊断需在重启后重新打开。
>
> v0.11.2：设置中的界面语言现在选中后立即保存，无需再点“保存”；实际语言发生变化时 GUI 会自动重启，实际语言未变化时只保存偏好、不重启。切换实际语言前，如果启动与后台、桌面启动器或每月更新提醒还有未保存的更改，会弹出确认（默认按钮为“否”）：选“否”恢复语言选项并保留其他更改，选“是”仅保存语言并重启，其他未保存更改不保留；已即时保存的主题不算未保存更改。语言控件与设置提示同步更新。语言资源共 698 条。
>
> v0.11.1：设置中的主题单选项现在点击即立即生效并自动保存，无需再点“保存”；保存/取消仍管理其余设置，主题旁有工具提示。修复深色主题下“每月更新提醒”的日期/小时/分钟数字在提醒未启用时对比度低的问题：数字字段保持可用并使用主题文字色，未启用时也可以预先设定提醒时间。英文界面的 Monthly 标签不再遮挡日期数字，提醒行会按本地化标签的实际宽度重新排布。语言资源增加到 697 条。
>
> v0.11.0：设置新增界面语言（跟随系统 / 简体中文 / English），界面、帮助、日志和命令行使用同一语言（英文资源 696 条），实际语言变化时自动重启；新增 Per-Monitor V2 高 DPI 缩放，按各窗体所在显示器的 DPI 缩放窗口、自定义绘制控件与数据与历史占比条，显示器 DPI 变化时轮询重排；数据与历史窗口高度按本地化文本自适应。后台作业新增取消与超时终止，锁定/解锁/查询/安装/修复被取消或超时后自动恢复锁定；所有会修改 Windows 更新/锁定状态的操作使用全机互斥，GUI 后台文件按 Windows 会话隔离。代码签名发布仍待后续。
>
> v0.10.0：在“设置 → 数据与历史...”中新增 **程序数据目录**。默认数据目录仍是 `C:\ProgramData\WinUpdateLock`，现在可以打开、读取路径，或整体迁移到其他**本地固定 NTFS/ReFS 盘上的空文件夹**，并可一键恢复默认。迁移会携带备份、设置、自动查找缓存、应用更新备份、任务临时文件、启动器图标和日志；日志若在数据目录内会一起移动，若已单独存放则保持不变。新目录使用仅 Administrators/SYSTEM 可写、Users 读取执行的 ACL；会校验磁盘类型、路径、空目录和容量，核对文件清单与大小并校验关键文件哈希。引导指针保存在 `C:\ProgramData\WinUpdateLock\data-dir.json`（无论数据放在哪里，这个很小的指针文件都保留在 ProgramData）；卸载会清理自定义数据目录和指针。桌面启动器图标在迁移后刷新；若图标更新失败或旧目录清理失败，程序会保留旧目录并在界面提示。
>
> v0.9.0：新增自动查找 Windows 更新相关服务、计划任务和策略：额外发现的服务/任务会自动纳入锁定与备份目标，额外策略只展示、不自动改写。新增诊断与修复（F6、“更多...”或设置底部“诊断与修复...”）：显示自动查找结果、自检问题和修复方式，支持重新应用锁定、在备份不可用时先永久解锁再重新锁定、或在未锁定时重新锁定，并在修复后重新校验。设置新增主题（跟随系统 / 浅色 / 深色），主窗口、设置、数据、更新选择和通知窗口同步换肤，标题栏跟随主题（主窗口品牌头部保留深色）；设置新增诊断入口，提醒时间改为主题化的时/分选择器。修复 Windows PowerShell 5.1 下设置、备份和查找缓存原子保存时 File.Replace 第三个参数不能为 $null 导致保存失败的问题。
>
> v0.8.0：界面重做为浅色卡片风格，配深色头部、状态卡、服务状态点与汇总信息、圆角按钮和悬停反馈，设置/数据页与更新选择/更新通知窗口同步换肤；日志支持 Ctrl+F 筛选，托盘图标按锁定状态着色。计划任务读取改用 Task Scheduler COM，耗时从约 0.8–1.0 秒降至数毫秒，锁状态自检和打开设置不再因为首次加载 ScheduledTasks 模块而卡住；软件更新检查与下载移到后台任务，空闲 UI 轮询降频。修复更新任务或 NoAutoUpdate 异常时仍显示“已锁定”、混合状态重新锁定时覆盖原备份、备份/设置写入非原子、日志目录变更顺序不一致、Ctrl+E 在忙碌时清掉自动重启、系统 ICO 大尺寸帧导致 .NET 读取花屏等问题。界面层级参考 Argus 的卡片/数据布局与 Pavise 的状态优先视觉，未复用其代码。
>
> v0.7.1：设置新增“数据与历史...”入口：可以查看/打开/更改/恢复默认操作日志保存位置，查看已保存日志的占用、最早记录及信息/警告/错误分类，并可清除日志；日志目录保存在 settings.json 的 LogDir 中，卸载时会清理自定义位置的操作日志。修复桌面启动器无图标的问题（图标复制到无空格的 ProgramData 路径后引用）。
>
> v0.7.0：新增设置窗口（“设置...”链接、更多...菜单或 F8）：登录 Windows 时启动到托盘、关闭主窗口时最小化到托盘、桌面启动器位置（不创建 / 当前用户桌面 / 公共桌面）和每月更新提醒的日期/时间；设置保存在 C:\ProgramData\WinUpdateLock\settings.json。桌面启动器使用程序图标直接启动图形界面（隐藏控制台）。设置分组、设置文件的临时文件替换和公共桌面启动器思路参考了开源项目 Argus（Ray-lea/Argus）。
>
> v0.6.7：新增“锁状态自检”（F6 或“更多...”菜单），检查服务、更新任务、策略、服务键 ACL、备份、更新模式和超时守护任务；新增可选的“每月更新提醒”（F7 或“更多...”菜单开启/关闭），由 Windows 计划任务每月 1 日 10:00 运行，提醒窗口同时显示自检结果并可打开主界面。
>
> v0.6.6：更新选择窗口新增可选的“更新完成后如需重启，60 秒后自动重启（可用 shutdown /a 取消）”复选框；只有用户勾选、所有选中更新安装成功、系统确实要求重启且已确认重新上锁时才会安排重启。
>
> v0.6.5：更新选择窗口新增“只选安全更新”预设；安全更新/Defender 定义更新会带 [安全] 标记并可一键勾选，驱动和普通更新不会被误选；是否安装仍需用户点击“安装选中项”。
>
> v0.6.4：如果更新选择窗口一直开着，等待超时后系统计划任务自动重新上锁，选择窗口会自动关闭并提示“等待超时”，不会停留在已上锁状态。
>
> v0.6.3：更新选择窗口新增“显示功能更新（大版本升级）”复选框；功能更新仍默认隐藏，勾选后才显示并可由用户选择。
>
> v0.6.2：软件更新通知窗口会显示目标版本的更新内容（从 GitHub 标签里的 CHANGELOG.md 读取），说明新增/修复/已知限制；命令行检查与更新也会打印更新说明。
>
> v0.6.1：软件更新发现新版本时由用户决定是否更新；检查或自动更新失败时弹出通知窗口并给出 GitHub 地址（可打开/复制），同时发出托盘气泡通知。

![WinUpdateLock 图形界面](docs/screenshot-gui.png)

![WinUpdateLock 图形界面（深色主题）](docs/screenshot-gui-dark.png)

## 特性

- **硬锁**：禁用 wuauserv / UsoSvc / WaaSMedicSvc，禁用 UpdateOrchestrator / WindowsUpdate 更新任务，设置 Windows Update 策略，并通过服务注册表键的 ACL 阻止 SYSTEM 把服务改回“按需启动”
- **无后台常驻服务**：锁是系统配置层面的，不依赖开机自启的守护进程；可选的每月提醒和登录启动使用 Windows 计划任务，未开启时没有任何常驻任务
- **动态备份与恢复**：上锁前自动记录服务启动类型、更新任务状态、策略值和三个服务键的 DACL；自动查找额外发现的服务/任务会先并入有效备份，解锁时按备份还原
- **自动查找更新组件**：扫描 Windows 更新相关服务、计划任务（Task Scheduler）和策略（注册表），识别内置目标之外的项目并记录到 discovery.json；额外服务/任务在后续锁定/修复时纳入锁定与备份，额外策略只展示、不自动改写。完整查找需要管理员权限；查找不完整时不会覆盖已有查找目标
- **我要更新**：临时解锁 → 查询 Windows 更新 → 选择更新（功能更新默认隐藏，可在选择窗口勾选显示；可用“只选安全更新”预设）→ 下载、安装 → 自动重新上锁；可选择更新完成后自动重启
- **更新模式**：更新期间只放开 Windows 更新服务；自动更新任务和策略保持关闭，只安装你明确勾选的更新
- **GUI**：现代卡片界面、状态卡与汇总指标、锁定/解锁/更新选择、最近操作日志与 Ctrl+F 筛选、设置窗口；锁定/解锁、Windows 更新查询/安装、软件更新检查和下载在后台任务中执行，界面保持可响应，并可在界面中取消或超时终止
- **托盘图标**：最小化到系统托盘，双击恢复窗口；图标按锁定状态着色（绿=已锁定、橙=未锁定、红=混合）；右键托盘菜单显示当前状态，并可快速锁定/永久解锁、检查软件更新、卸载 WinUpdateLock、打开窗口或退出
- **单实例**：再次启动只会唤醒已运行窗口，不会出现第二个托盘图标
- **多会话并发隔离**：会修改 Windows 更新/锁定状态或共享程序数据的操作（GUI 后台作业、CLI 的 lock/unlock/update/updateapp、卸载、数据目录迁移和日志位置变更）使用全机互斥；超时守护 autolock 会以零等待尝试获取该互斥量：空闲时按正常流程上锁；若被卡住的操作占用，或正常上锁失败，则执行应急上锁（服务、策略和服务键 ACL，不使用共享 SYSTEM 辅助任务），避免被阻塞或与卡死作业争用辅助任务。GUI 后台状态、查询、安装和选择文件按 Windows 会话写到数据目录的 `runtime\session-<会话>-<SID>`；设置保存另用独立的全机设置写入锁
- **后台作业取消与超时**：GUI 后台作业可取消并有类型化超时；不可中断的作业宿主会在宽限期后被强制结束，锁定/解锁/查询/安装/修复被取消或超时后会自动恢复锁定。取消 Windows 更新安装或软件更新前会确认
- **快捷键**：F1 帮助、F5 刷新、F6 诊断与修复（含自动查找）、F7 开启/关闭每月更新提醒、F8 设置、Ctrl+F 筛选日志、Ctrl+E 我要更新、Ctrl+L 锁定、Ctrl+U 永久解锁、Ctrl+Shift+U 检查软件更新
- **软件更新（自身）**：从 GitHub 标签检查并下载 WinUpdateLock 新版本，通知窗口显示目标版本的更新说明，自动备份旧文件，重启后生效；是否更新由用户决定，失败时通知并给出 GitHub 地址
- **卸载程序**：一键永久恢复 Windows 更新，并删除计划任务、快捷方式、数据与程序文件
- **更新超时保护**：选择更新或安装阶段若长时间未完成，会由 SYSTEM 计划任务自动重新上锁；如果选择窗口还开着，会自动关闭并提示，即使 GUI 被强制结束
- **诊断与修复**：F6、“更多...”或设置底部“诊断与修复...”打开诊断窗口，显示自动查找结果、自检问题、备份状态与可用的修复方式；可在确认后重新应用锁定、在备份不可用时先永久解锁再重新锁定，或在未锁定时重新锁定，并重新校验。修复会先重新自动查找，只有查找完整且结果已保存时才可用；命令行 `-Action selfcheck` 保留只读自检
- **主题**：设置中选择跟随系统 / 浅色 / 深色，点击后立即生效并自动保存；主窗口、设置、数据与历史、更新选择和通知窗口同步换肤，标题栏跟随主题（主窗口深色品牌头部在两个主题下保持深色）。跟随系统读取 Windows 应用主题（AppsUseLightTheme）并在运行中轮询切换
- **界面语言**：设置中可选跟随系统 / 简体中文 / English；选择停止约 0.25 秒后自动保存，关闭设置时也会提交尚未落盘的最后选择，界面、帮助与日志同步切换，实际语言变化时自动重启（有未保存的其他设置时先确认）
- **高 DPI**：Per-Monitor V2 感知与按窗口 DPI 的手工缩放覆盖所有 WinForms 窗口；移动到不同 DPI 显示器时轮询并重新缩放
- **每月更新提醒（可选）**：F7 或“更多...”菜单开启/关闭；默认关闭。开启后由 Windows 计划任务“WinUpdateLock-Reminder”运行提醒窗口（默认每月 1 日 10:00，可在设置中改为 1-28 日的任意时间），窗口会显示当天的锁状态自检结果，并可打开 WinUpdateLock 主界面
- **设置、桌面启动器与数据**：“设置...”链接 / F8 / 更多...菜单打开设置窗口；可切换登录时启动到托盘、关闭到托盘、桌面启动器位置（当前用户桌面 / 公共桌面 / 不创建）、主题和提醒时间；其中的“诊断与修复...”会关闭设置并打开诊断窗口（未保存设置会提示丢失），“数据与历史...”可管理程序数据目录、操作日志保存位置、分类统计与清除
- **自定义程序数据目录**：在“设置 → 数据与历史...”中把整个程序数据目录迁移到其他本地固定 NTFS/ReFS 磁盘的空文件夹，或恢复默认。目标必须是本地固定磁盘上的空文件夹，不能是网络盘、移动盘、系统目录、程序目录、系统/共享用户资料根及其系统已知文件夹（公共开始菜单、模板、公共文档/图片/音乐/视频、Users\Default 等）或其父级/子路径，也不能经过符号链接/目录联接；程序会设置仅 Administrators/SYSTEM 可写的 ACL，并迁移、校验全部数据后清理旧目录。默认指针目录也会同步收紧；引导指针在 ProgramData 下，卸载会一并清理
- **可回滚**：全部通过 Windows 自带机制（服务、计划任务、策略、注册表权限）实现，没有内核驱动

## 快速开始

1. 打开 [GitHub Releases](https://github.com/xiyan1314/win-update-lock/releases) 下载最新绿色版 WinUpdateLock-v0.12.2-portable.zip（建议同时下载 .sha256 并核对）。只从官方发布页下载；当前版本未签名，首次运行时的 UAC 是你对该绿色包的信任决定。若 SmartScreen 提示“Windows 已保护你的电脑”，请先确认来源并核对 SHA-256，再点“更多信息”→“仍要运行”；杀毒软件误报时可确认来源后加入信任。
2. 解压到任意文件夹，先看 **0-先看我.txt**，再双击 **1-一键安装并启动.cmd**（或原 **UpdateLock.GUI.cmd**；会请求管理员权限）。第一次运行会校验 release-manifest.json、文件哈希与脚本语法，将受保护运行文件部署到 C:\Program Files\WinUpdateLock，并迁移旧的 WinUpdateLock-* 任务与快捷方式；随后弹出“首次设置”窗口，默认已勾选“立即锁定 Windows 更新”“在当前用户桌面创建快捷方式”“登录 Windows 时自动启动到托盘”，直接点 **Get started**，等待锁定完成并点“确定”即可。跳过设置也可稍后在主界面点“锁定更新”、在“设置...”中开启快捷方式和登录启动。部署完成后绿色包文件夹可以移动或删除。若检测到旧版/后台任务仍在运行、处于更新会话或迁移失败，程序会报错并停止启动，请先全部退出后重试。
3. 图形界面启动后：
   - 当前状态会显示在顶部；绿色 = 已锁定，橙色 = 未锁定，红色 = 混合状态
   - **我要更新…**：自动解锁、查询更新、弹窗勾选、安装、自动再锁
   - **永久解锁**：恢复 Windows 默认更新（会恢复自动更新）
   - **锁定更新**：重新上锁（首次上锁前会备份原状态）
   - **刷新状态**：重新读取服务、任务、策略、备份和日志
   - **最小化/托盘**：点最小化后窗口隐藏到系统托盘；双击托盘图标恢复窗口；右键托盘菜单可查看状态、快捷锁定/解锁、打开窗口或退出。点关闭按钮(X)默认直接退出程序；开启“关闭主窗口时最小化到托盘”后会隐藏到托盘
   - **单实例**：重复启动会通知已运行的窗口显示并退出（程序需要管理员权限，重复启动时仍可能先出现 UAC）
   - **设置...**（顶部按钮或 F8）：界面语言（跟随系统 / 简体中文 / English，选择后自动保存，关闭设置时提交最后选择，实际变化时自动重启）、主题（跟随系统 / 浅色 / 深色，点击即保存）、启动与后台、桌面启动器、每月更新提醒日期/时间；窗口里还有“诊断与修复...”和“数据与历史...”入口
   - **诊断与修复**（F6）：自动查找更新相关服务/任务/策略，查看自检问题，并在确认后修复
   - **更多...**：检查软件更新、查看快捷键、设置、诊断与修复、每月更新提醒（开启/关闭）、卸载 WinUpdateLock
   - **快捷键**：F1 显示帮助，其他快捷键见下方“快捷键”章节
4. 也可以双击 **UpdateLock.cmd** 使用命令行菜单（v0.1 风格）：
   - 1 = 锁定 Windows 更新（默认）
   - 2 = 我要更新…（解锁 → 选择更新 → 安装 → 自动再锁）
   - 3 = 永久解锁（恢复系统默认更新）
   - 4 = 查看状态
   - 5 = 帮助
5. 开发者可在克隆仓库后运行：

        powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build-green-release.ps1

   该脚本生成/校验 release-manifest.json 与 dist\WinUpdateLock-v<版本>-portable.zip；源码树的入口同样会部署受保护运行目录。系统要求 64 位 Windows 11 与 64 位 Windows PowerShell 5.1。

### 命令行

管理员 PowerShell（可在解压目录中运行，首次会自动部署/切换到受保护运行目录；也可在 C:\Program Files\WinUpdateLock 中运行）：

    powershell -NoProfile -ExecutionPolicy Bypass -File .\UpdateLock.ps1 -Action lock
    powershell -NoProfile -ExecutionPolicy Bypass -File .\UpdateLock.ps1 -Action status
    powershell -NoProfile -ExecutionPolicy Bypass -File .\UpdateLock.ps1 -Action update
    powershell -NoProfile -ExecutionPolicy Bypass -File .\UpdateLock.ps1 -Action unlock
    powershell -NoProfile -ExecutionPolicy Bypass -File .\UpdateLock.ps1 -Action selfcheck
    powershell -NoProfile -ExecutionPolicy Bypass -File .\UpdateLock.ps1 -Action checkupdate
    powershell -NoProfile -ExecutionPolicy Bypass -File .\UpdateLock.ps1 -Action updateapp

更新流程参数：

- -DryRun：只查询并列出可用更新，不下载、不安装（结束时仍会重新上锁）
- -IncludeFeatureUpdates：显示 Windows 大版本升级（例如 26H2），默认隐藏；GUI 的选择窗口也提供“显示功能更新”复选框
- -NoPause：执行完命令后不等待按回车（适合脚本调用）

## 快捷键

- F1：显示快捷键帮助
- F5：刷新状态
- F6：诊断与修复（含自动查找）
- F7：开启/关闭每月更新提醒（会弹出确认框）
- F8：打开设置
- Ctrl+F：聚焦“最近操作”的日志筛选框
- Ctrl+E：我要更新…
- Ctrl+L：锁定更新
- Ctrl+U：永久解锁
- Ctrl+Shift+U：检查软件更新
- “更多...”菜单：检查软件更新、快捷键、设置、诊断与修复、每月更新提醒、卸载 WinUpdateLock
- 卸载没有快捷键，避免误触

## “我要更新”流程

**GUI**：

1. 点击“我要更新…” → 后台临时解锁并查询 Windows 更新（期间会显示进度）
2. 弹出更新列表，勾选要安装的更新；功能更新/大版本升级默认隐藏，勾选“显示功能更新（大版本升级，可能耗时更长并需要重启）”后可显示；可点“只选安全更新”一键勾选当前显示的安全更新
3. 点击“安装选中项” → 后台再次搜索确认、下载、安装 → 完成后自动重新上锁
4. 点击“取消并上锁”或关闭选择窗口 → 自动重新上锁，不安装任何更新
5. 安装完成后会显示结果；如果需要重启，会提示重启（上锁已完成，重启后已暂存的更新会继续完成）

更新期间处于“更新模式”：Windows 更新服务可手动查询/安装，但 UpdateOrchestrator / WindowsUpdate 任务保持禁用，自动更新保持关闭；结束时回到完整锁定，并保留进入更新模式前的备份。

**命令行**：v0.1 的交互式列表流程仍然保留。

![更新选择窗口：包含显示功能更新、只选安全更新和更新完成后自动重启选项](docs/screenshot-update-selection.png)

### 安全更新预设

- 更新列表会给识别为安全的条目前面加 `[安全]`（例如 Defender 安全智能更新）
- “只选安全更新”只勾选当前显示的安全更新，并取消其他条目的勾选；当前显示中没有安全更新时会提示
- 它只改变勾选状态，**不会自动安装**；仍需用户点击“安装选中项”
- 识别规则：更新类别名称包含 Security / Critical / Definition / 安全 / 关键 / 定义，或 MSRC 严重性非空；功能更新（大版本升级）不纳入
- 该按钮仅在 GUI 中提供；命令行仍由用户输入要安装的更新编号

### 更新完成后自动重启

- 选择窗口提供复选框“更新完成后如需重启，60 秒后自动重启（可用 shutdown /a 取消）”，默认不勾选
- 只有同时满足以下条件才会自动重启：
  - 用户勾选了这个选项
  - 选中的更新全部安装成功（部分成功或无结果时不自动重启）
  - 更新结果要求重启
  - 更新流程已经重新上锁并确认当前状态为 Locked
- 满足条件时，结果窗口会显示“已计划在 60 秒后自动重启”；如需取消，请在命令行运行 `shutdown /a`
- 它是 GUI 选项；命令行和固定计划任务不会自动重启
- 自动重启会真正重启电脑，请先保存工作

### 更新超时自动上锁

- 选择更新阶段默认 **30 分钟**，安装阶段默认 **120 分钟**；超时后由系统计划任务 `WinUpdateLock-AutoRelock` 自动重新上锁。首次超时后每 5 分钟重试，最长持续 24 小时；上锁成功、手动锁定或取消更新会话后，守护任务会被删除
- 选择窗口打开期间每 3 秒检查一次更新模式；自动上锁后窗口会自动关闭，并弹出“等待超时，Windows 更新已自动重新上锁，本次更新选择已取消。”
- 守护任务以 SYSTEM 身份运行；即使 GUI 被强制结束、退出托盘，到期仍会重试并上锁
- 正常上锁结束前会复核最终状态；未达到已锁定不会删除守护任务，autolock 会改用应急上锁或等待下次重试。若全机操作互斥量被卡死占用，或正常上锁失败（包括任务禁用、ACL 或启动类型失败导致最终状态不是已锁定），autolock 会转入应急上锁；应急上锁不处理 Windows 更新任务，也不使用共享 SYSTEM 辅助任务，但会校验全部目标服务（含自动发现服务）的启动类型、服务键 ACL 与停止状态以及策略；失败时保留守护任务等待重试
- 正常完成更新、取消选择、点击锁定/解锁或应急上锁成功后，守护任务会被删除
- 可用环境变量 `WINUPDATELOCK_UPDATE_TIMEOUT_MINUTES` 设置分钟数（同时覆盖两个阶段，主要用于测试）
- 守护任务会调用受保护运行目录中的 UpdateLock.ps1（C:\Program Files\WinUpdateLock），不再依赖绿色包/旧 clone 路径；移动或删除绿色包不影响守护任务

### 自动查找、诊断与修复

![诊断与修复窗口](docs/screenshot-diagnostics.png)

- 入口：主窗口 F6、“更多...” → “诊断与修复...”、设置底部“诊断与修复...”，或命令行 `-Action selfcheck`（仅只读自检）
- 自动查找：扫描 Windows 更新相关服务、更新任务和策略。内置目标（wuauserv / UsoSvc / WaaSMedicSvc；UpdateOrchestrator / WindowsUpdate 任务；DisableWindowsUpdateAccess / SetDisableUXWUAccess / NoAutoUpdate 策略）之外的额外项目会显示在诊断窗口中；查找结果保存在程序数据目录下的 discovery.json（默认 C:\ProgramData\WinUpdateLock；可随数据目录整体迁移）。
- 纳入范围：额外服务/任务会纳入后续锁定时的状态判断、服务控制和备份；在锁定/重新锁定以及进入更新模式时，已有有效备份会补齐这些额外服务/任务（更新模式不会用中间状态覆盖备份）。额外策略只展示，不会自动写入。
- 查找完整性：自动查找需要管理员权限，并能在当前安全上下文读取服务注册表、Windows Update 策略树、任务目录和任务 XML；任务计划程序连接/目录枚举失败也会视为不完整。只有完整结果才会更新 discovery.json；不完整时会提示，保留上一次完整查找到的目标，并与当前扫描结果一起用于状态判断、锁定和更新模式（自动修复会被禁用）。discovery.json 保存失败同样会禁用自动修复。如果当前未锁定且上次有有效备份，不完整查找不会覆盖该备份。
- 诊断（F6/菜单/设置）：显示当前状态、管理员权限、备份是否完整、自检问题、可用的修复方式和诊断时间；自动查找结果也显示在同一窗口。点击“重新查找并诊断”会重新扫描并刷新。
- 修复：只有以管理员运行、非更新模式、自动查找完整且结果已保存、并且自检不健康时才会启用“修复...”。确认后按以下方式修复，并在结束后重新校验：
  - 当前 Locked/Mixed 且备份完整：重新应用锁定（Reapply），保留现有备份。
  - 当前 Locked/Mixed 且备份缺失/损坏：先永久解锁（恢复 Windows 默认），再重新锁定并建立新的备份（Rebuild）。
  - 当前 Unlocked：重新锁定并建立新备份（Relock）。
- 修复会先重新自动查找；Rebuild 期间会短暂恢复 Windows 更新可用性。备份不可用时，解锁按 backup.json 中仍可读取的内容恢复，缺失项由内置默认处理。
- 本机实测（v0.9.0 发布后补测）：在真实 DataDir 下临时启用 WaaSMedic DeferredWork 制造 Mixed，诊断给出 Reapply，修复后恢复 Locked、自检 Healthy、备份任务 13→16、discovery.json 生成；没有执行完整 Invoke-Unlock→Invoke-Lock 或真实 Windows 更新安装。详见 docs/TESTING.md T90。
- 设置底部的“诊断与修复...”会先关闭设置窗口并提示未保存更改不会保留，然后打开诊断窗口。
- 自动查找不保证覆盖所有 Windows 版本或第三方更新组件；无法识别的服务/任务仍需手动处理，详见“风险与限制”。
- 命令行 `-Action selfcheck` 仍然只读，不触发修复；如果发现自检问题，请在 GUI 中使用“诊断与修复...”。
- 如果 backup.json 缺失、损坏或不完整，请使用诊断中的“修复...”或在完全解锁后重新锁定建立可靠备份；直接重新锁定不会用半锁定状态覆盖现有备份。
- 如果用户主动选择了“永久解锁”，诊断会如实报告“未锁定”并提示 Relock；这属于当前状态提示，不是错误。

### 每月更新提醒

- 入口：F7、“更多...” → “每月更新提醒”，或设置窗口中的“启用每月更新提醒”
- 默认关闭；开启时会创建 Windows 计划任务 `WinUpdateLock-Reminder`，以当前用户、最高权限、仅在该用户登录时运行
- 计划：默认每月 1 日 10:00 弹出提醒窗口；日期（1-28 日）和时间可在设置窗口中修改，F7 会使用设置中的时间。窗口会显示当天的锁状态自检结果，并可选择打开 WinUpdateLock 主界面
- 提醒只提醒和自检，不会自动安装更新，也不会自动改变锁定状态
- 关闭提醒或卸载 WinUpdateLock 时，会删除这个计划任务
- 任务指向受保护运行目录中的 UpdateLock.Reminder.ps1；移动或删除绿色包后提醒仍可工作。首次运行绿色包时会迁移旧提醒任务
- 未登录 Windows 时任务不会运行，因此不会弹出提醒

## 设置与桌面启动器

设置窗口参考了 Argus 的分组方式和公共桌面快捷方式做法。

![WinUpdateLock 设置窗口](docs/screenshot-settings.png)

![WinUpdateLock 设置窗口（深色主题）](docs/screenshot-settings-dark.png)

![数据与历史窗口](docs/screenshot-data-history.png)

- 打开方式：窗口顶部的“设置...”按钮、F8，或“更多...” → “设置...”；保存后立即生效（主题点击即保存；界面语言在停止选择约 0.25 秒后自动保存，关闭设置时提交尚未落盘的最后选择，实际语言变化时 GUI 会自动重启，实际语言未变时只保存偏好；其余设置仍由确定/取消控制。切换实际语言前如果有未保存的其他设置会先确认）
- 设置文件：程序数据目录下的 settings.json（默认 C:\ProgramData\WinUpdateLock；可在“数据与历史”中整体迁移）；字段包括 CloseToTray、ReminderDay、ReminderTime、LogDir、Theme、Language；保存使用字段级合并和独立的全机设置写入锁（只更新本次改动的字段，多个窗口/会话改不同字段不会互相覆盖），写入时先写临时文件再替换，读取失败时备份为 settings.json.bad 并使用默认值
- 保存副作用与锁：保存时以当前已保存值为基线；登录启动、桌面启动器和每月提醒这些系统状态只在对应控件相对打开设置时发生变化时才应用，无改动保存不写设置文件也不重放副作用。提醒任务使用合并后的已保存日期/时间（外部会话改过的日期/时间不会被旧控件值覆盖，文件与任务保持一致）；无改动保存会从磁盘刷新进程内设置，避免后续菜单/设置继续使用旧值。程序数据目录迁移同时持有操作锁和设置锁（顺序：操作→设置），与设置保存和日志位置切换串行化。
- 外观/主题：窗口顶部选择跟随系统 / 浅色 / 深色，选择后立即生效并自动保存。跟随系统读取注册表 HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize 的 AppsUseLightTheme，并在运行中轮询切换；主窗口、设置、数据与历史、更新选择和软件更新通知同步换肤，标题栏跟随主题（主窗口深色品牌头部在两个主题下保持深色）。Theme 取 system / light / dark，默认 system
- 界面语言：窗口顶部选择跟随系统 / 简体中文 / English。Language 取 system / zh-CN / en-US，默认 system；界面、帮助、日志和命令行使用同一语言。跟随系统时，系统界面语言为中文则用简体中文，否则用 English。选择停止约 0.25 秒后自动保存；关闭设置（确定、取消、Esc/X）时也会提交尚未落盘的最后选择；点击“诊断与修复...”时会先处理待提交的语言选择，若实际语言变化而需要重启（或已有保存待重启的语言更改），诊断窗口需在重启后重新打开。实际语言发生变化时会自动重启使新语言生效，实际语言未变化时只保存偏好、不重启。若语言更改已保存但其他系统副作用失败，错误提示会说明关闭设置后仍会自动重启以应用新语言；取消不会回滚已保存的语言。切换实际语言前如果启动与后台、桌面启动器或每月更新提醒存在未保存更改，会先弹出确认（默认按钮为“否”）；选“是”仅保存语言并重启，其他未保存更改不会保留。英文资源位于 locales\en-US.json。
- 启动与后台：
  - “登录 Windows 时启动到托盘”：创建计划任务 WinUpdateLock-Startup，在登录时以隐藏窗口启动图形界面；需要当前用户登录；取消勾选并保存会删除该任务
  - “关闭主窗口时最小化到托盘”：开启后点 X / Alt+F4 会隐藏到托盘；主窗口“退出”按钮或托盘“退出”仍会完全退出；默认关闭
- 桌面启动器：
  - 可选：不创建 / 当前用户桌面 / 公共桌面（所有用户）
  - 快捷方式名称 WinUpdateLock.lnk（新装；旧 Windows更新开关.lnk 仍会被识别、迁移、设置检测和卸载清理）；目标为 Windows PowerShell，参数启动受保护运行目录中的 UpdateLock.GUI.ps1 并隐藏控制台；图标使用 assets\win-updatelock.ico，并在创建/更新快捷方式时复制到当前程序数据目录的 win-updatelock.ico 后引用（避免含空格的运行目录路径导致资源管理器不显示自定义图标）
  - 切换位置或选择“不创建”时，会删除另一个位置由本程序创建的快捷方式；本程序不会把其他程序的同名快捷方式当作自己的
  - 启动器仍需管理员权限，双击后会按程序的 UAC 流程请求提升
- 每月更新提醒：
  - 勾选“启用每月更新提醒”，选择每月 1-28 日和本地时间 HH:mm（小时/分钟两个数字选择器）；保存后创建/更新 WinUpdateLock-Reminder 计划任务
  - 该日期/时间也会用于 F7 快捷开关
  - 日期/小时/分钟数字字段在提醒未启用时仍可预先设定；只有勾选启用并保存后才会创建/更新计划任务。
- 诊断与修复：设置窗口底部的“诊断与修复...”会先关闭设置并打开诊断窗口；如有未保存更改会提示不会保留。等同于 F6 / “更多... → 诊断与修复...”。如果界面语言选择仍在约 0.25 秒的自动保存窗口内，会先按语言切换规则处理；若因此需要重启（或已有保存待重启的语言更改），诊断窗口应在重启后重新打开
- 数据与历史（页面内操作立即生效）：
  - **程序数据目录**：显示当前目录；提供“打开”“更改...”“恢复默认”。默认位置是 `C:\ProgramData\WinUpdateLock`；可迁移到其他本地固定 NTFS/ReFS 盘上的空文件夹。
  - 更改会整体移动备份、设置、自动查找缓存、应用更新备份、任务临时文件、启动器图标和日志（日志若在数据目录内；若已单独存放则保持不变）。迁移前检查磁盘类型、路径、空目录、容量等，复制后校验关键文件和文件清单，成功后才写入引导指针并清理旧目录。新目录与默认指针目录的 ACL 只允许 Administrators/SYSTEM 写入、Users 读取执行；迁移目标与加载时使用同一路径白名单（拒绝系统/共享用户资料根及其父级/系统已知文件夹（含公共开始菜单、模板、公共文档/图片/音乐/视频、Users\Default 等）及其子路径、物理重定向和经过联接的路径）；迁移同时持有操作锁与设置锁（顺序：操作→设置）。
  - 引导指针固定为 `C:\ProgramData\WinUpdateLock\data-dir.json`，其中记录当前自定义数据目录；ProgramData 下只保留这个很小的指针（以及旧目录清理失败时的数据）。恢复默认会移除指针。
  - 迁移完成后会更新桌面启动器图标；如果启动器图标更新失败或旧目录清理失败，程序会保留旧数据目录并在界面提示，避免把桌面图标或数据弄丢。
  - 目标磁盘必须是始终可用的本地固定磁盘；网络盘、移动盘、FAT/exFAT、系统目录、程序目录、系统/共享用户资料根及其父级/系统已知文件夹（含公共开始菜单、模板、公共文档/图片/音乐/视频、Users\Default 等）及其子路径、经过符号链接/目录联接的路径会被拒绝；目标数据树不能包含联接。自定义目录不存在/不可访问时，相关操作会报出明确错误；此时可恢复该磁盘/目录，或手动移除 `data-dir.json` 后回到默认数据目录。
  - **日志保存位置**：显示并管理操作日志 `update-lock.log` 的目录；提供“打开”“更改...”“恢复默认”。默认日志目录就是当前程序数据目录；可单独放到其他可写目录（必须是盘符绝对路径或 UNC 路径，根相对路径会被拒绝）。
  - 更改日志保存位置时会把现有日志移动到新目录；新目录里已有同名日志时合并，避免丢失记录。恢复默认会移回当前程序数据目录（若数据目录后来迁移，会随数据目录更新）。
  - 日志目录保存在 settings.json 的 `LogDir` 中；命令行、提醒任务和后台任务在新进程中读取该字段，因此更改后后续日志也会写到新位置。
  - **已保存的历史**：显示日志占用空间、最早记录时间，以及信息/警告/错误三类日志的占用和比例条
  - **清除**：确认后只删除当前日志文件，不会动 `backup.json`、`settings.json`、Windows 更新锁定状态或 `app-backups`
  - 这些控件参考了 Argus 的设置页“数据与历史”信息结构；没有复制其代码
- 参考：Argus（https://github.com/Ray-lea/Argus）的卡片布局、设置/数据层次和界面语言列表，以及 Pavise（https://github.com/dulaiduwang003/Pavise-Game）的状态优先界面；v0.8.0 / v0.9.0 / v0.10.0 / v0.11.0 只借鉴界面与交互思路，没有复制其代码。语言设置只实现简体中文与 English。

## “上锁”做了什么

| 对象 | 操作 |
|---|---|
| wuauserv（Windows 更新） | 停止，启动类型 Disabled，注册表 Start=4 |
| UsoSvc（更新 Orchestrator） | 停止，启动类型 Disabled，注册表 Start=4 |
| WaaSMedicSvc（更新医疗/自修复服务） | 停止，注册表 Start=4，SCM 标记 Disabled |
| UpdateOrchestrator / WindowsUpdate 计划任务 | 全部禁用（通过 SYSTEM 身份的临时任务执行，因为管理员会被拒绝）；自动查找发现的额外更新任务也一并纳入 |
| Windows Update 策略 | DisableWindowsUpdateAccess=1，SetDisableUXWUAccess=1，NoAutoUpdate=1 |
| 服务注册表键 ACL | Owner=Administrators；对 SYSTEM 拒绝 SetValue / CreateSubKey / Delete / ChangePermissions / TakeOwnership；Administrators 仍保留完全控制；自动查找发现的额外更新服务在开启锁定时也纳入 |

效果：设置里的 Windows 更新页面检查会报错，Windows Update COM 搜索失败，重启后依然保持锁定。

## “解锁”恢复什么

- 按 backup.json 还原三个内置服务以及自动查找发现的额外服务/任务的启动类型、任务状态、策略值和三个内置服务键的 DACL；
- 清除 Windows 的“暂停更新”设置，让更新功能真正可用；
- 如果备份缺失（例如这台机器之前被其他工具锁过），会按 Windows 默认值恢复并输出警告；
- 服务键 Owner 在解锁后保持 Administrators（Windows 不允许普通管理员把它改回 SYSTEM），但 SYSTEM 写权限已经恢复，不影响正常更新。

## 软件更新

WinUpdateLock 可以从 GitHub Releases 获取自身的新版本；升级来自官方发布资产，而不是重新下载/覆盖旧 clone：

- **GUI**：点“更多...” → “检查软件更新”，或按 Ctrl+Shift+U
  - 发现新版本时弹出通知窗口，显示该版本的更新内容（从 GitHub 对应标签里的 CHANGELOG.md 读取：新增/修复/已知限制等），可选择“自动更新”、“打开下载地址”、“复制地址”或“暂不更新”；是否更新由用户决定
  - 检查失败或自动更新失败时弹出通知窗口，显示错误信息和手动下载地址，并发出带下载地址的托盘气泡通知；可打开/复制地址，由用户决定是否手动更新
  - 更新说明读取失败时会在通知窗口中提示，但仍可打开地址手动更新
  - 手动下载地址：[GitHub Releases](https://github.com/xiyan1314/win-update-lock/releases)
  - 检查和下载在后台任务中执行；检查期间可以看到进度且窗口保持可操作，确认后才开始下载/安装
- **命令行**：-Action checkupdate 只检查；-Action updateapp 下载并安装；发现新版本时会打印更新说明，失败时会打印手动下载地址
- 更新来源优先是 Release 资产 WinUpdateLock-v<版本>-portable.zip 与同名 .sha256；没有 Release 资产时回退到标签源码包，但两者都必须包含并通过 release-manifest.json 校验
- 安装前校验目标版本、Release 资产 SHA-256（若发布）、压缩包路径安全（拒绝绝对路径/..）、manifest 版本与全部文件哈希、脚本语法；下载和解压临时文件位于受 ACL 保护的程序数据目录，不使用用户可写 TEMP
- 当前程序文件备份到程序数据目录的 app-backups<时间>-<旧版本>；只把 manifest 列出的 payload 复制进受保护运行目录，删除旧版残留脚本，重新收紧 owner/ACL 并重新校验 manifest；复制或校验失败会尝试用备份回滚
- 更新完成后需要关闭并重新打开程序；Windows 更新的锁定状态不受影响；更新会话进行中不能安装软件更新
- 需要能访问 GitHub/Releases；受限网络或代理环境可能失败，可手动下载绿色包
- 代码签名仍因缺少证书与签名工具而延后；软件自更新不校验发布签名，只依赖 HTTPS、Release 资产 SHA-256（若发布）与 manifest 完整性，不能防止官方资产或 GitHub 账户被篡改
- 旧 v0.11.x 客户端仍会在 tags 中看到 v0.12.0 并可能把源码包覆盖到旧 clone；重启后新版入口会部署受保护运行目录并迁移任务，推荐旧版用户直接下载绿色包并运行一次。旧版在升级前已存在的安全窗口无法由新版彻底消除

## 后台作业与并发

- GUI 把锁定、解锁、Windows 更新查询/安装、软件更新检查/下载和诊断修复放到后台作业中。作业进行时显示“取消”按钮；超时会自动请求取消。取消通过独立的 PowerShell 运行空间异步 Stop-Job；如果作业在 20 秒宽限期内仍未结束，程序会强制结束该后台作业宿主进程（只匹配当前 GUI 启动的 PowerShell -s 子进程）。
- 超时（默认，单位秒）：lock/unlock/relock 600，Windows 更新查询 2400，更新安装 9000，诊断修复 1800，软件更新检查 600，软件更新安装 1800，恢复锁定 600。测试时可用 WUL_TEST_JOB_TIMEOUT_SECONDS 和 WUL_TEST_JOB_STOP_GRACE_SECONDS 覆盖。
- 被取消或超时的 lock/unlock/relock、更新查询、更新安装和诊断修复会启动“恢复 Windows 更新锁定状态”作业：如果状态不是已锁定，就执行锁定。软件更新检查和软件更新安装不会启动锁定恢复；软件更新安装被取消或超时后会警告程序文件可能不完整。
- 全机操作互斥：会修改 Windows 更新/锁定状态或共享程序数据的 GUI 后台作业、CLI 操作（lock、unlock、update、updateapp）、卸载、数据目录迁移和日志位置切换都会先获取全局互斥量 Global\WinUpdateLock-Operation-v1，同一时刻只有一个能执行。超时守护 autolock 先以零等待尝试获取该互斥量：空闲时按正常流程上锁；若互斥量仍被卡住的操作占用（或正常上锁失败），则执行应急上锁（只锁定服务、策略和服务键 ACL，不处理更新任务，也不使用共享 SYSTEM 辅助任务）。GUI 后台作业拿不到锁时会把失败状态写回界面（“另一个 Windows 会话正在执行 Windows 更新操作，请稍后再试。”），不会修改系统。
- 每个 Windows 会话的 GUI 中间文件位于数据目录的 runtime\session-<SessionId>-<SID>\（gui-*.json），按会话隔离；数据目录迁移后会重新计算这些路径。
- 设置保存使用独立的全机设置写入锁，且只合并本次修改的字段（主题/语言即时保存只改对应字段），不同会话修改不同字段不会互相覆盖。程序数据目录迁移和日志位置切换在更新会话期间会被拒绝。软件自身更新的文件写入和操作日志仍是共享写，不纳入上述两个锁。

## 卸载程序

- **GUI**：“更多...” → “卸载 WinUpdateLock...”，确认后程序会启动卸载脚本并退出
- **命令行**：运行 Uninstall.cmd，或管理员 PowerShell 运行 Uninstall.ps1；默认需要输入 UNINSTALL 确认（-Force 可跳过）
- 卸载会永久恢复 Windows 更新，并删除 WinUpdateLock 计划任务、所有本程序快捷方式（当前用户/公共桌面、开始菜单、任务栏固定项）、受保护运行目录和数据目录；数据目录可以是默认的 ProgramData 位置，也可以是自定义位置。若从绿色包运行卸载脚本，程序会直接删除并验证受保护运行目录；从受保护运行目录自身卸载（例如 GUI 菜单）时，用内联 EncodedCommand 在本进程退出后清理运行目录，不再在 %TEMP% 创建提权清理脚本。数据目录迁移后，卸载会删除自定义数据目录、data-dir.json 指针，并在默认目录只剩指针时移除该目录。如果日志移到了其他位置，还会删除该位置里的 update-lock.log（不会清空该目录中的其他文件）。绿色包/解压目录不会被自动删除，请确认后手动删除
- 如果恢复 Windows 更新失败，卸载会停止，不删除数据和程序文件；恢复校验会检查服务启动类型/ACL、策略、任务状态、更新模式标记和超时守护任务，并返回非零退出码；Windows 自然新增/移除的任务或不存在的非基线服务不会单独阻止卸载，但备份中原本启用的任务仍被禁用、服务/策略仍处于锁定状态、任务枚举不完整，或者没有有效备份/备份任务列表为空而当前仍有禁用任务时，卸载会停止并保留程序与数据
- 删除任一计划任务或本程序快捷方式失败时，卸载会保留受保护运行目录与数据目录、记录失败并返回非零，避免留下指向已删除运行文件的任务/快捷方式；运行目录所有者、路径或重解析点校验失败时同样不会删除
- -KeepData 可保留数据目录；-KeepFiles 可保留受保护运行目录（用于维护/测试）；绿色包/解压目录始终由用户手动删除
- -SkipWindowsUpdateRestore 仅用于测试/维护（跳过恢复及校验）；-DataPath 仅用于隔离测试，必须指向 %TEMP% 下已存在且可信的本地目录，并满足与 data-dir.json 相同的路径白名单（拒绝共享根、父级目标和经过联接的路径），并使用测试专用运行目录覆盖；正常卸载不经过此参数。数据删除前会校验路径、所有者和符号链接/目录联接。真实 UAC 提权下目标目录所有者必须为 Administrators/SYSTEM；普通用户在 %TEMP% 下创建的测试目录会被所有者校验拒绝
- 卸载后本程序将不能再锁定 Windows 更新；旧 v0.11.x 卸载器不会识别受保护运行目录，升级后请使用新版绿色包/GUI 中的卸载程序

## 备份与日志

以下文件位于**程序数据目录**。默认是 `C:\ProgramData\WinUpdateLock`；数据目录可在“设置 → 数据与历史 → 程序数据目录”中整体迁移到其他本地固定盘。迁移后，下列数据文件都在新目录；只有引导指针 `C:\ProgramData\WinUpdateLock\data-dir.json` 留在 ProgramData。

- 备份：`backup.json`（仅当前状态为未锁定时重新锁定会建立新基线；更新模式和混合状态保留现有备份）
- 设置：`settings.json`（读取失败时原文件备份为 settings.json.bad）
- 日志：默认是数据目录下的 `update-lock.log`；可在“设置 → 数据与历史”中更改保存位置（日志目录记录在 settings.json 的 LogDir 中）
- 自动查找缓存：`discovery.json`（仅在查找完整时更新；额外服务/任务目标来自这里）
- GUI 后台状态与临时文件：数据目录的 `runtime\session-<SessionId>-<SID>\` 下的 `gui-job-status.json`、`gui-query.json`、`gui-install.json`、`gui-selection.json`、`gui-app-update-check.json`、`gui-app-update-install.json`、`gui-repair.json`（每个 Windows 会话独立，下一次操作前覆盖/清除，随数据目录整体迁移）
- 旧程序文件备份（软件更新时）：`app-backups\`
- 引导指针（仅当数据目录自定义时）：`C:\ProgramData\WinUpdateLock\data-dir.json`，记录数据目录绝对路径
- 程序数据目录的 ACL：管理员运行时会把默认、默认指针目录与自定义目录收紧为仅 Administrators / SYSTEM 可写、Users 读取执行；管理员态只信任 Administrators/SYSTEM 所有的数据目录、指针及关键数据文件，所有者不可信时会被拒绝使用
- 工具不安装服务、不写注册表自启动；可选的登录启动和每月提醒使用 Windows 计划任务；卸载请使用“卸载程序”章节

## 文件

- **UpdateLock.Core.ps1**：共享核心（服务、任务、策略、ACL、备份恢复、Windows Update 查询/安装、自更新、CLI 菜单）
- **UpdateLock.Runtime.ps1**：受保护运行目录解析、manifest/哈希/ACL 校验、部署/升级、任务与快捷方式迁移、迁移待重试标记
- **UpdateLock.Localization.ps1**：界面/日志语言解析、`T` 文本查找和语言设置
- **locales/en-US.json**：English 语言资源（855 条）
- **UpdateLock.GUI.ps1**：图形界面（WinForms + 后台任务）
- **UpdateLock.ps1**：命令行入口
- **SystemTaskAction.ps1**：以 SYSTEM 身份启用/禁用受保护更新任务的辅助脚本；运行前复制到受 ACL 保护的程序数据目录，作为按需临时任务，不属于持久迁移对象
- **UpdateLock.Reminder.ps1**：每月提醒窗口（显示自检结果，可打开主界面）
- **UpdateLock.GUI.cmd**：图形界面启动器
- **1-一键安装并启动.cmd**：直接调用 UpdateLock.GUI.cmd 的友好入口（顶层；随运行目录部署）
- **0-先看我.txt**：给普通用户的三步上手、SmartScreen/杀软与卸载说明（顶层；随运行目录部署）
- **UpdateLock.cmd**：命令行启动器
- **Uninstall.ps1**：卸载脚本（恢复 Windows 更新、清理任务/快捷方式/数据/受保护运行目录）
- **Uninstall.cmd**：卸载启动器
- assets/win-updatelock.ico：程序/托盘/快捷方式图标
- docs/TESTING.md：实测记录（包含在绿色包内）
- README.en.md：完整英文 README
- release-manifest.json：发布清单（版本与文件规范化 SHA-256）；绿色包和标签源码包都包含
- tools/build-green-release.ps1：生成清单、绿色 zip 与 .sha256 并校验的构建脚本（不进入绿色包）
- docs/RELEASE_NOTES_v0.12.0.md、docs/RELEASE_NOTES_v0.12.1.md、docs/RELEASE_NOTES_v0.12.2.md：各版本发布说明（中英文，随绿色包和 Release 正文使用）
- docs/vm-acceptance/README.md 与日志：v0.12.1 / v0.12.2 真实管理员 VM 验收记录（包含在绿色包内）
- docs/screenshot-vm-uac.png、screenshot-vm-deploy-notice.png、screenshot-vm-settings-ok.png、screenshot-vm-migration-notice.png：v0.12.1 真实 VM 验收截图
- docs/screenshot-vm-firstrun-setup.png、screenshot-vm-firstrun-done.png、screenshot-vm-firstrun-skip.png、screenshot-vm-upgrade-v0122.png：v0.12.2 真实 VM 首次设置、完成摘要、跳过提示与旧版升级提示截图
- docs/screenshot-gui.png：界面截图（浅色主题）
- docs/screenshot-gui-dark.png：界面截图（深色主题）
- docs/screenshot-settings.png：设置窗口截图
- docs/screenshot-settings-dark.png：设置窗口截图（深色主题）
- docs/screenshot-diagnostics.png：诊断与修复窗口截图
- docs/screenshot-data-history.png：数据与历史窗口截图
- docs/screenshot-update-selection.png：更新选择窗口截图

绿色包内脚本、启动器、locales、assets、README 与 release-manifest.json 必须保持同一目录结构；部署后受保护运行目录也保持同一结构。

## 风险与限制

- **长期不安装安全补丁有真实安全风险。** 这个工具的前提是你知道自己在做什么；请按需更新。
- 这是非微软支持的系统配置方式；Windows 大版本升级、修复安装或某些系统修复可能重置锁定，升级后请重新检查状态并按需再锁。
- 某些 OEM 驱动/固件安装器会临时修改 Windows 更新服务，锁定状态下它们可能记录错误或部分失败；装 OEM 驱动前建议先解锁。
- **更新模式窗口期**：点击“我要更新…”后会临时解锁 Windows 更新。正常情况下完成/取消会自动上锁；若 GUI 被强制结束或托盘退出，系统计划任务会在超时后自动上锁并每 5 分钟重试（最长 24 小时；默认选择阶段 30 分钟、安装阶段 120 分钟）；如果选择窗口还开着，它会检测到上锁并自动关闭。正常上锁结束前会复核最终状态，未达到已锁定不会删除守护任务；操作互斥量被卡死作业占用或正常上锁失败时，autolock 会改为应急上锁（验证全部目标服务的启动类型、服务键 ACL 和停止状态，以及策略；不处理更新任务、不使用共享 SYSTEM 辅助任务）；应急上锁失败则保留守护任务等待重试。守护任务、登录启动、提醒和桌面启动器都指向受保护运行目录（C:\Program Files\WinUpdateLock），移动或删除绿色包不再影响它们。
- 重复启动 GUI 仍可能先请求 UAC（因为程序需要管理员权限），确认后才会唤醒已有窗口；不会产生第二个实例或托盘图标。
- 功能更新（Windows 大版本升级）默认隐藏，需要在更新选择窗口中勾选“显示功能更新”；安装大版本升级可能耗时较长并需要重启。
- 软件更新优先下载 GitHub Release 绿色资产并校验 .sha256 与 release-manifest.json，在受 ACL 保护的数据目录中解压/备份/复制；没有 Release 资产时回退标签源码包（仍要求 manifest）。更新在运行中的 GUI 进程内替换受保护运行目录文件并要求退出重开，不是原子目录切换，取消/超时/失败可能留下不完整文件（会尝试用备份回滚）；受限网络/代理环境可能失败。代码签名发布仍未能完成：缺少可用证书与签名工具，当前版本未签名；自更新不校验发布签名，只依赖 HTTPS、发布资产 SHA-256（若发布）与 manifest 完整性，不能防止官方资产或 GitHub 账户被篡改。v0.11.x 旧客户端仍会看到 v0.12.0 tag 并可能把源码包覆盖到旧 clone，之后重启会触发新版部署/迁移；旧版已有安全窗口无法由新版彻底消除。
- 卸载程序会永久取消本工具的 Windows 更新锁定并删除程序和备份；仅在确认恢复 Windows 更新后再删除。
- 安全更新识别是启发式规则：依赖 Windows Update 返回的类别名/MSRC 严重性；不同系统语言或第三方更新可能识别不准，使用“只选安全更新”后请自己核对勾选结果。
- 更新完成后自动重启选项会实际调用 shutdown.exe 计划重启；如果安装只是部分成功、结果要求重启但没有完全成功，或者系统未确认重新上锁，则不会自动重启。使用时请先保存工作，以免 60 秒倒计时造成数据丢失。
- 每月更新提醒是 Windows 计划任务：仅在当前用户登录 Windows 时运行；它只提醒并显示自检结果，不会自动安装更新或自动重新锁定。日期限 1-28 日、时间使用本机时区。任务指向受保护运行目录中的 UpdateLock.Reminder.ps1，移动或删除绿色包不再影响提醒。
- 登录启动任务 WinUpdateLock-Startup 在用户登录时以最高权限隐藏启动受保护运行目录中的图形界面；卸载会删除该任务。移动或删除绿色包后已迁移的登录启动仍可使用。
- 登录启动和每月提醒任务以最高权限运行受保护运行目录中的脚本（仅 Administrators/SYSTEM 可写）；首次运行绿色包时执行的仍是未签名包内代码，见下方信任边界说明。
- 设置保存在程序数据目录（默认 ProgramData，可在“数据与历史”中迁移），对这台电脑的所有用户生效；登录启动任务和提醒任务只对开启设置时的当前 Windows 用户生效；公共桌面启动器对所有用户可见。
- 桌面启动器直接启动图形界面但仍需要管理员权限，双击时会出现程序的 UAC 提权流程；启动器指向受保护运行目录中的 PowerShell 脚本（C:\Program Files\WinUpdateLock），移动或删除绿色包不影响已迁移的启动器；首次运行绿色包时会迁移旧启动器。图标会被复制到当前程序数据目录的 win-updatelock.ico；迁移数据目录时会刷新启动器图标，若只删除该文件而保留快捷方式，图标会丢失，重新保存设置即可恢复。
- “数据与历史”中的程序数据目录、日志保存位置、打开、更改、恢复默认和清除都会立即生效，不受设置窗口“确定/取消”控制；程序数据目录迁移会移动数据并在成功后清理旧目录（图标更新或旧目录清理失败时会保留并提示），日志更改只移动日志；清除只删除当前日志文件。自定义数据目录受本地固定磁盘/ACL 限制；日志目录必须是盘符绝对路径或 UNC 路径（不接受根相对路径），卸载只清理该目录里的 `update-lock.log`。
- 程序数据目录迁移（v0.10.0；v0.11.3 起白名单更严）：目标必须是本地固定磁盘上的 NTFS/ReFS 空文件夹，不能是网络盘、移动盘、FAT/exFAT、系统目录、程序目录、系统/共享用户资料根及其父级、公共开始菜单/模板/公共文档等系统已知文件夹及其子路径、Users\Default 及其子路径，也不能经过符号链接/目录联接；目标盘需要有足够空间，迁移期间不要同时进行更新/锁定。自定义目录与默认指针目录的 ACL 仅允许 Administrators/SYSTEM 写入、Users 读取执行，管理员态只信任 Administrators/SYSTEM 所有的数据目录与关键文件；ProgramData 下会保留很小的 data-dir.json 指针（内容为自定义路径）。目标盘必须在登录前及计划任务运行时可用；自定义目录不可用时相关操作会报错，而不是悄悄改用默认目录。若目录丢失，可恢复磁盘/目录，或手动删除 `C:\ProgramData\WinUpdateLock\data-dir.json` 后回到默认目录。迁移会复制并校验数据，成功后清理旧目录；桌面图标更新失败或旧目录清理失败时会保留旧目录并在界面提示。
- 管理员态只信任 Administrators/SYSTEM 所有的程序数据目录与关键数据文件；由标准用户创建的目录、指针或备份会被视为不可信并停止使用。提权运行的 -DataPath 测试目录也需满足相同所有者要求；非管理员隔离测试按当前用户所有者处理。
- 旧有自定义数据目录若位于系统/共享用户资料根或其父级、公共开始菜单/模板/公共文档等系统已知文件夹或 Users\Default 及其子路径、或路径经过符号链接/目录联接，加载时会视为不安全并回退默认目录；需要把数据迁移到合规路径。
- 后台作业：GUI 的 Start-UiJob 仍对所有后台作业持有全机操作锁，包括只读的软件更新检查（最长 600 秒）；因此这类检查可能阻塞其他会话的锁定/解锁/更新操作，autolock 已通过应急路径绕过此限制。
- 应急上锁按设计不处理 Windows 更新任务；若任务仍处于启用状态，状态会显示为 Mixed，需在之后运行诊断与修复。
- 任务枚举在非管理员上下文中无法区分“更新任务目录不存在”与“目录存在但当前账户不可见”；生产管理员环境应复核任务可见性。
- 程序需要管理员权限：UAC 开启时，启动或执行需要提权的操作会出现 UAC 弹窗（本次重启后已由用户确认公共快捷方式的 UAC 弹窗路径覆盖）；UAC 关闭时会直接以管理员权限运行。与 UAC 直接相关的后台组件只有 Windows 自带的 Appinfo 手动服务，实测空闲 15 秒 CPU 增量为 0、工作集约 3.2 MB、空闲时没有常驻 consent.exe，开销可忽略。
- 诊断与修复在管理员、非更新模式、自动查找完整且结果已保存时才可用；修复前会重新自动查找，Rebuild 期间会短暂恢复 Windows 更新可用性；修复只处理本工具的锁定/备份漂移，不负责修复损坏的 Windows 更新组件。
- 命令行锁状态自检（`-Action selfcheck`）只读；GUI 诊断中的修复按钮会改变系统配置。如果选择了“永久解锁”，诊断会显示未锁定并提示 Relock，这是预期状态。
- 自动查找基于已知的 ServiceDll/服务显示名、任务 XML/命令和 Windows Update 策略位置，不保证覆盖所有 Windows 版本或第三方更新工具；无法识别的项目不会自动纳入锁定，需要手动处理。额外策略只展示、不自动修改；查找不完整或结果未能保存时不会更新 discovery.json，并会禁用自动修复；锁定/更新模式会使用当前扫描结果并保留上一次完整查找到的目标，且记录警告；当前未锁定且已有有效备份时不会用不完整结果覆盖备份。
- 主题使用自定义浅色/深色调色板并在运行中切换到原生标题栏；主窗口品牌头部在两个主题下都保持深色，MessageBox、文件夹选择器等系统对话框仍由 Windows 自身绘制。
- 不同 Windows 版本的更新服务/任务名称可能变化；v0.11.0 未改变核心锁定/解锁策略，新增的是界面语言、高 DPI、后台作业取消/超时、全机互斥与会话隔离，以及数据与历史窗口的本地化高度自适应；当前在一台 Windows 11 25H2 家庭版上实测过，其他版本欢迎反馈。
- 后台作业的取消/超时不能立即中断正在阻塞的 Windows Update COM 调用；程序会异步停止作业并在 20 秒宽限期后强制结束作业宿主，锁定/解锁/查询/安装/修复随后会启动恢复锁定作业。已开始的 Windows 更新安装仍可能部分完成，恢复不是回滚；软件更新安装被取消或超时后程序文件可能不完整，需要重新打开程序或重新下载完整包。超时默认值见“后台作业与并发”。
- 全机操作互斥覆盖会修改 Windows 更新/锁定状态及共享程序数据的 GUI 后台作业、CLI、卸载、数据目录迁移和日志位置切换；超时守护 autolock 先零等待尝试获取该互斥量，拿不到或正常上锁失败时执行应急上锁。设置保存另用全机设置写入锁并进行字段级合并。软件自身更新的文件写入和操作日志不在上述锁内；每个 Windows 会话有独立的 GUI 后台文件，settings.json、backup.json 和操作日志仍是全机共享的。受保护运行目录部署另用独立的全局部署互斥量，并拒绝运行中的 WinUpdateLock 进程/更新会话；但登录启动和提醒任务不获取操作锁，替换瞬间仍可能有极短竞态，迁移失败会阻断启动并保留待重试标记。
- 高 DPI 使用 Per-Monitor V2 和手工窗体缩放；已在 150% 缩放下验证主窗口、设置、数据与历史、诊断与修复、更新选择和更新通知。当前测试环境只有一台显示器，显示器间移动时的动态 DPI 变化仅通过调用缩放函数的模拟方式验证，未在真实多显示器环境中移动测试；125%/175% 等其它缩放比例和其它 Windows 版本尚未逐一验证。
- 界面语言只提供简体中文与 English。跟随系统时，系统界面语言为中文则使用简体中文，否则使用 English；选择停止约 0.25 秒后自动保存，关闭设置时提交未落盘选择；若语言已保存但其他系统副作用失败，错误提示会说明关闭后仍会重启，取消不会回滚已保存语言。在防抖窗口内点击诊断会先处理语言选择，若因此重启，诊断窗口需重启后重开。实际语言变化时 GUI 会自动重启并确认新进程存活。
- 如果标准用户安装/开启功能时在 UAC 中输入了另一个管理员凭据，登录启动、每月提醒和“当前用户桌面”启动器会绑定到提权后的管理员账户，而不是原先的标准用户；包若位于标准用户 profile 下，管理员可能无法读取。任务名 WinUpdateLock-Startup/Reminder/AutoRelock 为全机固定名，不同用户的同名任务会互相覆盖；当前版本按单管理员所有者/单用户使用设计，未实现 original-user 捕获或 per-user 任务名。
- **首次运行信任边界**：当前绿色包未签名，UAC 提权后执行的仍是包内脚本；release-manifest/哈希只能检测包内意外损坏或部分复制，不能证明发布者。标准用户可写目录中的包在 UAC 同意前后被替换即可获得管理员代码执行；请只从官方 Releases 下载、核对 SHA-256，并在受控账户下运行。真正缓解需要代码签名/签名清单或受信任 bootstrap，当前未实现。
- **提权链环境加固**：Core 在加载任何 PowerShell 模块/自提权前把 PSModulePath 收紧为系统模块目录；.cmd 启动器也先清理 PSModulePath；PowerShell、schtasks、cmd、shutdown、explorer 路径改用 Environment.SystemDirectory 或已知文件夹，不再读取可被用户环境覆盖的 SystemRoot/ProgramFiles（见 TESTING T141）。同用户中完整性进程仍可能持久篡改其他用户环境变量（如 .cmd 初始 %SystemRoot% 或 ProgramData 覆盖；后者另有数据目录所有者/ACL 校验），这属于 UAC 同用户信任边界；未签名首次运行包仍需信任来源。
- 需要 64 位 Windows 11 与 64 位 Windows PowerShell 5.1；32 位 PowerShell/ProgramFiles 重定向未支持。
- 从桌面/任务直接启动受保护运行目录时，不重新执行完整 manifest/ACL 全量校验（部署和自更新时已校验）；管理员对 Program Files 的篡改不在保护范围。
- WinUpdateLock-SystemTaskAction 为按需 SYSTEM 临时任务，执行程序数据目录中受 ACL 保护的 SystemTaskAction.ps1 副本；它不是持久迁移对象，卸载会删除，迁移不会主动改写旧 helper 任务。
- v0.12.0 的运行时部署、自更新、任务/快捷方式迁移、卸载清理和清单/构建已在隔离临时副本/桩中验证。v0.12.1 在 VMware Workstation 新建的 Windows 11 Pro 26H2 en-US 临时管理员 VM 中补做了真实管理员环境验收：UAC 干净首装、Program Files/owner/ACL、manifest/健康检查、旧版 v0.11.2 任务/快捷方式/数据迁移、绿色包卸载、运行目录自身卸载与英文 Windows 启动器创建；详见 docs/TESTING.md T142-T147 与 docs/vm-acceptance/README.md。仍未在 VM 覆盖：代码签名/自更新签名、标准用户 UAC、多管理员/多用户、旧 v0.11.x tag 自动更新真实客户端、中文区域旧快捷方式实机、Windows Update 锁定/更新流程、自更新联网下载/重启、多显示器/DPI；VM 为 BIOS/MBR 且 Windows 在 D:，旧 v0.11.2 在英文 Windows 不能创建其中文名快捷方式（验收用等价 ASCII 替身；新版已修复新装/保存）。最终 v0.12.1 构建/发布资产验证见 docs/TESTING.md T148：45 payload + manifest = 46 归档文件，SHA-256 3A45E9594498DC29A2DD550FA4BECC6322BA477F3A0E165981109BFEA9396622，Release id 506379723，tag v0.12.1 → commit b3baf04。v0.12.2 在同一 VM 完成首次设置默认路径（T150：Locked/backup/快捷方式/Startup/摘要/卸载）、跳过路径（T151：Unlocked/无 backup/无快捷方式/无 Startup/提示/卸载）、旧 v0.11.2 升级回归（T152：不弹首次设置、迁移/数据/卸载）、升级/跳过门槛修复（T154：v0.12.1 未配置与仅旧数据 marker 升级均不弹首次设置）、最终构建键盘路径（T155：初始焦点 Get started，Enter 执行默认三项，摘要 Enter OK，状态与卸载通过）和友好入口实机启动；首次设置/摘要/跳过窗口由 VM 内 UI 自动化点击，T155 以 Enter 验证键盘路径，UAC 由主机键盘批准，VM 界面为 en-US；详见 docs/TESTING.md T149-T155 与 docs/vm-acceptance/README.md。仍未覆盖标准用户/多用户、中文区域首次设置实机点选、旧 tag 自动更新真实客户端、自更新联网、Windows Update 引擎/任务真实触发、多显示器/DPI；T154 已修复审查发现的首次设置触发门槛问题（已有安装/跳过升级不再重弹）；v0.12.2 最终构建/发布资产验证已完成（T153）：77 payload + manifest = 78 归档文件，8,602,845 bytes，SHA-256 D66AE484D1AB560E12DD12AC007247187E00E46C832B3A1202B150F4754967A7；Release id 506421574，tag v0.12.2（annotated 9baf8d9 → commit 7cab4a7）；资产已上传并从发布页复验，T154/T155 使用 63-file 构建 E712816F…，发布构建仅增加文档/截图/验收日志。
- 本项目只处理 Windows 更新，不涉及激活、绕过许可或破坏 Defender。

## 路线图

- [x] GUI
- [x] 后台执行耗时操作（锁/解锁/查询/安装），界面保持响应
- [x] 托盘图标（最小化到托盘、双击恢复、右键菜单）
- [x] 单实例运行（再次启动唤醒已有窗口）
- [x] 托盘快捷锁定/永久解锁
- [x] 更新超时自动上锁（SYSTEM 计划任务守护，GUI 被强制结束后仍生效）
- [x] 更新窗口期间保持“自动更新关闭”，只安装用户勾选的更新
- [x] 键盘快捷键
- [x] WinUpdateLock 自身软件更新（GitHub Releases 绿色资产 + manifest 校验；无资产时回退 tags 源码）
- [x] 卸载程序（恢复 Windows 更新并清理任务/快捷方式/数据/程序）
- [x] 只装安全更新预设
- [x] 更新完成后自动重启选项
- [x] GUI 中显示功能更新
- [x] 超时后自动关闭仍然打开的选择窗口
- [x] 计划提醒与锁状态自检
- [x] 设置窗口（界面语言、主题、启动与后台、桌面启动器、提醒时间，参考 Argus）
- [x] 数据与历史（程序数据目录迁移/恢复默认、日志保存位置、占用与分类统计、清除）
- [x] 现代卡片界面、状态汇总、日志 Ctrl+F 筛选与托盘状态着色
- [x] Task Scheduler COM 读取、后台软件更新检查/下载
- [x] 自动查找 Windows 更新相关服务、计划任务和策略
- [x] 主题（跟随系统 / 浅色 / 深色）
- [x] 诊断与修复（F6、更多...、设置入口）
- [x] 受保护运行目录与发布 ACL 加固（Program Files，仅 Administrators / SYSTEM 可写）
- [x] 绿色便携包、自动部署/迁移、Release 资产上传流程
- [x] 英文 README / 双语仓库说明
- [x] 原生高 DPI 适配（Per-Monitor V2，150% 实测）
- [x] 后台作业取消/超时与多会话并发隔离
- [x] 多语言（简体中文 / English；跟随系统设置，界面/帮助/日志/命令行同步切换）
- [ ] 代码签名发布与自更新签名验证

## License

MIT。见 LICENSE。

---

**English summary**: WinUpdateLock hard-locks Windows Update by default (services, scheduled tasks, policies and registry ACLs), survives reboots, and lets you explicitly unlock, pick updates, install them, and automatically re-lock. v0.6 adds keyboard shortcuts, self-update from GitHub tags, and an uninstaller that restores Windows Update and removes tasks, shortcuts, data, and program files. v0.6.1 makes self-updates user-directed and, when checking or installing an update fails, shows a notification with the GitHub address so the user can decide whether to update manually. v0.6.2 shows the target version's release notes (read from CHANGELOG.md at the release tag) in the update notification and prints them in the CLI. v0.6.3 adds a checkbox in the GUI update-selection dialog to reveal Windows feature updates (they remain hidden by default). v0.6.4 automatically closes the update-selection window when the timeout watchdog relocks Windows Update, then shows a timeout notice. v0.6.5 adds a security-only selection preset in the GUI, with [安全] markers based on update categories and MSRC severity; it only checks items and never installs without the user confirming. v0.6.6 adds an optional post-update automatic restart with a 60-second countdown (cancellable with shutdown /a); it is scheduled only after fully successful installs, a required reboot, and confirmed re-locking. v0.6.7 adds a lock self-check (F6, More menu, or -Action selfcheck) and an optional monthly update reminder (F7 or More menu) implemented as the WinUpdateLock-Reminder Windows scheduled task; the reminder shows the live self-check result and can open the main GUI, but never auto-installs updates or changes the lock. v0.7.0 adds a settings window (Settings link, More menu, F8) with start-at-logon-to-tray, close-to-tray, desktop launcher location (current user/public/none), and configurable monthly reminder day/time. v0.7.1 adds a Data & History dialog (open/change/restore-default log save location, info/warn/error size breakdown, earliest record, and clear-log action), stores the log directory in settings.json (LogDir), merges moved logs, and removes a custom-location update-lock.log on uninstall. It also fixes the missing desktop launcher icon by copying the icon to a space-free ProgramData path. Settings are stored in C:\ProgramData\WinUpdateLock\settings.json using temp-file replacement, and the desktop launcher points directly at the GUI with the program icon. The settings grouping, atomic settings save, and public desktop shortcut approach were inspired by the open-source Argus project. Earlier releases added a responsive WinForms GUI, background operations, tray quick lock/unlock, single-instance behavior, an update mode that keeps automatic updates off during selected installs, and a timeout watchdog that survives GUI termination. Requires Windows PowerShell 5.1+ and administrator rights. Use at your own risk; updates are security-critical.

v0.8.0 redesigns the UI with rounded cards, a dark header, state summary chips, styled dialogs and log filtering (Ctrl+F); tray icons are color-coded by lock state. Task reads now use the Task Scheduler COM API (roughly 0.8–1.0 s down to a few milliseconds), avoiding the ScheduledTasks module load on self-check and settings, and software-update checks/downloads run in background jobs. It also fixes false 'locked' states when update tasks or NoAutoUpdate are not actually locked, preserves the original backup when relocking from a mixed state, makes backup/settings writes atomic and log-dir changes rollback-safe, and rebuilds the ICO frames so large/tray icons display correctly.

v0.9.0 adds automatic discovery of Windows Update-related services, scheduled tasks, and policies; newly discovered services/tasks become part of the state, lock, and backup targets, while extra policies are reported but not modified. A Diagnostics & Repair window (F6, More menu, or Settings) shows discovery results, self-check findings, and backup status, and can reapply the lock, unlock-then-relock when the backup is unusable, or lock and recreate a backup when unlocked, then revalidate. Settings now offers System / Light / Dark themes for the main window, settings, data, update selection, and update notice, with the title bar following the theme (the main dark brand header intentionally stays dark); the time selector and Settings diagnostics link are also new. v0.9.0 fixes File.Replace calls with a null backup path that broke atomic settings/backup saves on Windows PowerShell 5.1.

v0.10.0 adds a configurable program data directory. The default remains C:\ProgramData\WinUpdateLock, but Data & History can migrate backups, settings, the discovery cache, app-update backups, task/GUI temporary files, the launcher icon, and logs to an empty folder on another local fixed NTFS/ReFS drive, or restore the default. The target is validated and ACL-hardened (Administrators/SYSTEM write, Users read/execute), files are verified, and the old directory is removed after the pointer switch. A small data-dir.json pointer remains in ProgramData; the uninstaller removes it and the custom data directory. The desktop launcher icon is refreshed; if icon update or old-directory cleanup fails, the old directory is kept and a warning is shown.

v0.11.0 adds a language setting (System / Simplified Chinese / English) that switches the UI, help, logs, and CLI output. Saving a changed effective language restarts the GUI. It adds Per-Monitor V2 high-DPI scaling for all WinForms windows, including custom-drawn controls and data-history bars, with polling for monitor DPI changes; the Data & History height adapts to localized text. Background jobs can now be canceled and have per-kind timeouts, with a forced stop after a grace period and automatic relock recovery for lock/query/install/repair jobs. A machine-wide operation mutex serializes state-changing operations, and GUI runtime files are isolated per Windows session. Code signing remains future work.

v0.11.1 makes theme selection apply and save immediately when clicked while Save/Cancel still manage the other settings. The Monthly update reminder's day, hour, and minute fields remain readable and preconfigurable while the reminder is off, and the English reminder row reflows around translated labels so the date value is no longer covered. The English language catalog now has 697 strings.

v0.11.2 makes language selection apply and save immediately, restarting the GUI automatically when the effective language changes. If the selected language resolves to the same effective language, only the preference is saved and no restart occurs. When other settings have unsaved changes, the app asks before restarting (default No); choosing Yes saves only the language and discards the other unsaved changes as warned. Save/Cancel still govern the remaining settings, and theme clicks were already immediate and saved, so they are not treated as unsaved changes. The English language catalog now has 698 strings.

v0.11.3 hardens the data-directory and uninstall trust boundaries through repeated independent reviews. Elevated data operations trust only Administrators/SYSTEM-owned data directories, pointer files, backups, settings, caches, and markers; the default pointer directory and custom data directory are ACL-hardened on startup. Pointer, -DataPath, and migration targets share a whitelist that rejects system/shared roots, protected ancestors, physical redirects, paths through junctions/symlinks, and shared known folders such as Common Start Menu, Templates, Public Documents/Pictures/Music/Videos, and the Default user (including their subpaths); data trees containing reparse points are rejected. Restore accepts extra update services recorded in a validated, owner-trusted backup. Uninstall restore verification ignores Windows-drifted tasks and absent non-baseline services while still failing on remaining disabled backup tasks, service/ACL/policy lock state, incomplete enumeration, markers, watchdog, or any disabled current task when no usable task backup exists. A normal lock verifies the final Locked state before deleting the watchdog; autolock tries the operation mutex without waiting and falls back to an emergency lock that verifies every target service's start type, service-key ACL, and stopped state plus policies. The watchdog retries every 5 minutes for up to 24 hours. Settings save is field-merged from current state, applies startup/launcher/reminder side effects only for changed controls, uses merged saved reminder values, refreshes in-memory settings on no-op saves, and persists pending language changes even if another side effect fails; pending language selection is processed before opening diagnostics, so a required restart takes precedence. Data-directory migration serializes under the operation then settings locks. Task enumeration fallbacks/self-check, LogDir checks, and the reminder task's absolute schtasks.exe path were fixed. Language selection saves after a 250 ms debounce or when the dialog closes (fast Cancel still commits, and restarts when the effective language changes). The English catalog now has 755 strings. Code signing and signed self-update verification remain future work.

v0.12.0 introduces the green portable release and protected runtime. Download WinUpdateLock-v0.12.0-portable.zip from GitHub Releases; the first run verifies release-manifest.json, file hashes, and script syntax, deploys the runtime to C:\Program Files\WinUpdateLock (Administrators/SYSTEM write, Users read/execute), migrates old WinUpdateLock-* tasks and shortcuts, and launches from the protected runtime; data remains in C:\ProgramData\WinUpdateLock. The package can be moved or deleted after deployment. Self-update now prefers the release asset and .sha256, extracts into an ACL-protected data-directory temp folder, validates the manifest against the target version, backs up, copies payload, re-applies runtime ACL, and verifies; it requires exit/reopen. Uninstall removes the runtime, tasks, shortcuts, data, and, when run from the package, deletes and verifies the runtime directly; when run from the runtime it uses an inline EncodedCommand for deferred cleanup instead of an elevated user-TEMP script. The English catalog now has 821 strings and a full English README is available at README.en.md. First-run UAC still executes unsigned package code; Authenticode/signing and signed self-update verification remain future work. Standard-user over-the-shoulder UAC binds user-scoped tasks/shortcuts to the admin account, and old v0.11.x tag updaters can still overwrite an old clone with v0.12.0; see the limitations and README.en.md. Real administrator/UAC, Program Files first-install/ACL, and legacy-update acceptance were not completed in a clean admin VM.

v0.12.1 renames the Settings primary button from Save to OK (behavior unchanged) and fixes desktop-launcher creation on non-Chinese ANSI code pages: fresh installs use WinUpdateLock.lnk while the legacy Windows更新开关.lnk is still recognized/migrated. Real administrator VM acceptance was completed in a fresh Windows 11 Pro 26H2 en-US VMware VM (UAC-approved clean first install to the trusted Program Files directory, ACL/owner/manifest health, old v0.11.2 task/shortcut/data migration, package and runtime self-uninstall); evidence is in docs/vm-acceptance/ and docs/screenshot-vm-*.png. Code signing, standard-user UAC/multi-user, old tag-updater clients, Chinese-locale legacy shortcut creation, the Windows Update lock/update engine in the VM, and live self-update were not covered.
v0.12.2 closes the first-run loop for ordinary users. A fresh first install now opens a First-Run Setup dialog after deployment with three defaults checked: lock Windows Update now, create a desktop shortcut for the current user, and start in the tray at sign-in; Get started applies them in the background and shows a result summary, while Skip setup makes no changes and explains how to enable them later. The package now includes a friendly top-level 1-一键安装并启动.cmd entry and 0-先看我.txt guide, and the deployment notice no longer implies a launcher exists by default. Onboarding appears only on a fresh first install; old v0.11.2 upgrades keep the normal migration notice. Real VM acceptance covered the default path, skip path and old-upgrade regression (T150-T152; screenshots docs/screenshot-vm-firstrun-*.png and upgrade-v0122; logs docs/vm-acceptance/v0122-*), with real UAC approved by host keystrokes and dialogs clicked by in-VM UI automation; the VM UI was en-US. Code signing, standard-user/multi-user, Chinese-locale first-run clicking, live old tag updater, live self-update and the Windows Update engine remain uncovered; T153 completes final build/release verification (77 payload + manifest = 78 entries, SHA-256 D66AE484D1AB560E12DD12AC007247187E00E46C832B3A1202B150F4754967A7; Release id 506421574; tag v0.12.2 -> 7cab4a7; T154/T155 used the 63-file E712816F build and the release adds docs/screenshots/acceptance logs).
