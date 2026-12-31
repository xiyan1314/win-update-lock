# Changelog

## v0.2.0 - 2026-12-31

### 新增

- WinForms 图形界面（UpdateLock.GUI.ps1 / UpdateLock.GUI.cmd）
  - 状态卡片（服务/任务/备份）
  - 我要更新…（后台解锁 → 查询 → 勾选 → 安装 → 自动再锁）
  - 永久解锁、锁定更新、刷新状态、最近操作日志
  - 耗时操作在后台任务中运行，界面不卡顿
  - 更新选择窗口：全选/清空/安装选中项/取消并上锁；显示隐藏的功能更新数量
- 共享核心 UpdateLock.Core.ps1（CLI 与 GUI 共用）
- 新增 Windows Update 查询/安装核心函数，供 GUI 后台任务使用
- 界面截图 docs/screenshot-gui.png
- v0.2.0 自动化 UI 测试记录（锁/解锁/查询/取消）

### 变更

- UpdateLock.ps1 精简为 CLI 入口
- 版本更新为 0.2.0；CLI 帮助增加 GUI 启动方式和新文件清单

### 已知限制

- GUI 中实际下载/安装未在本次自动化测试中执行
- 无托盘图标
- “我要更新”打开选择窗口期间 Windows 更新处于解锁状态；强制结束 GUI 后不会自动上锁（后续版本加超时保护）
- 功能更新只能在 CLI 中显示（-IncludeFeatureUpdates）

## v0.1.0 - 2026-12-31

首个公开版本。

### 新增

- 默认永久锁定 Windows 更新（服务、计划任务、策略、服务键 ACL）
- 动态备份原始状态并在解锁时恢复（服务启动值/运行状态、任务状态、策略值、服务键 DACL）
- “我要更新”流程：临时解锁 → 查询 Windows 更新 → 交互式选择更新 → 下载、安装 → 自动重新上锁
- 功能更新（如 Windows 11 大版本升级）默认隐藏，-IncludeFeatureUpdates 可显示
- -DryRun 只列出更新不安装
- 中文控制台菜单、状态查询、日志与备份
- 以 SYSTEM 身份启用/禁用受保护更新任务的辅助脚本
- MIT License、README、测试记录

### 已知限制

- 仅实测 Windows 11 25H2 家庭中文版
- 无 GUI
- 更新窗口期间 Windows 更新服务处于正常状态，Windows 可能会同时进行自动检查
