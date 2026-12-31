# v0.1.0 测试记录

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
- 没有在 v0.1 中再做一次“上锁 → 重启 → 状态”测试；上锁机制与早前经过重启验证的版本一致。
- 其他 Windows 版本（Windows 10、24H2、专业版/企业版、英文版）未测试。
