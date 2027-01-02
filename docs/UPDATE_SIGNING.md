# WinUpdateLock 自更新清单签名（Ed25519）

本文件说明 v0.12.3 引入的自更新清单签名机制、密钥保管、发布/验证步骤和边界。
它**不**涵盖 Authenticode 代码签名：首装绿色包与其中的脚本仍未做 Authenticode 代码签名。本文档保存在仓库中，不随绿色包分发（以保持 v0.12.2 旧客户端的自更新白名单兼容）。

## 1. 签名对象与范围

签名对象是发布资产 `update-manifest.json` 的**原始字节**，算法为 Ed25519（RFC 8032），签名保存在发布资产 `update-manifest.json.sig` 中。安装包本体不单独签名；它的文件名、URL、大小与 SHA-256 都写在清单里，因此清单签名同时绑定了安装包。

每个版本 Release 发布 4 个资产：

| 资产 | 用途 |
|---|---|
| `WinUpdateLock-v<version>-portable.zip` | 绿色包 |
| `WinUpdateLock-v<version>-portable.zip.sha256` | 人工核对/旧客户端（v0.12.2）使用 |
| `update-manifest.json` | 被签名的自更新清单 |
| `update-manifest.json.sig` | Ed25519 签名信封（内置公钥验签） |

v0.12.3 及以后的内置更新器只信任通过签名的清单，不再回退到 GitHub 标签源码包，也不使用未签名的 `.sha256` 资产作为信任依据。

## 2. 内置公钥

客户端只信任 `UpdateLock.Core.ps1` 中内置的两把公钥，公钥不会从网络获取。签名信封中的 `keyId` 必须与内置键完全匹配。

| Key ID | 公钥（32 字节 hex） | 用途 |
|---|---|---|
| `primary-2027` | `e799235994832986747b12f9a578d739c069480f8b3d7d58a5171022928ff38c` | 日常发布签名 |
| `backup-2027` | `8652668ac26dda8e149234f6b49dd95b28d0ac50037e8b412bb2824c5a8413c4` | 主私钥泄露/丢失时的应急签名 |

私钥文件为 PEM 格式（PKCS#8），**绝不入库、不进绿色包、不上传 Release、不通过聊天或日志发送**。本次生成的两把私钥保存在仓库外的发布者密钥目录；当前目录 ACL 只允许当前用户、SYSTEM 与 Administrators，仓库 `.gitignore` 也忽略了 `*.pem`、`*_private.pem` 与密钥目录。发布者仍必须在受控离线介质上保存加密备份并限制访问；失去全部私钥将无法为后续版本签名（只能通过新的手动安装包重新建立信任）。

## 3. 清单与签名信封格式

`update-manifest.json`（确定性 UTF-8 JSON；签名针对以下原始字节）：

```json
{
  "format": 1,
  "algorithm": "ed25519",
  "repository": "xiyan1314/win-update-lock",
  "version": "0.12.3",
  "tag": "v0.12.3",
  "assetName": "WinUpdateLock-v0.12.3-portable.zip",
  "assetUrl": "https://github.com/xiyan1314/win-update-lock/releases/download/v0.12.3/WinUpdateLock-v0.12.3-portable.zip",
  "assetSize": 8631925,
  "assetSha256": "9E41AFFE7FCA8BDA8EADE0E74711E27D84C3CB6488891616368FC0B63328EAD3"
}
```

（以上为 v0.12.3 示例值；实际以对应 Release 的清单为准。）

`update-manifest.json.sig`：

```json
{
  "format": 1,
  "algorithm": "ed25519",
  "keyId": "primary-2027",
  "signature": "<128 hex characters>"
}
```

签名是对清单原始字节的 64 字节 Ed25519 签名；`signature` 为小写十六进制。客户端先严格解析签名信封、用内置公钥验签，**通过后才解析清单**。

## 4. 签名工具

仓库中的 `tools/update_signing.py` 仅用于构建/发布，不进入绿色包。需要 Python 3 与 `cryptography`。私钥路径由发布者手工传入，不要写进仓库脚本或提交到 git。

```powershell
# 仅首次生成密钥（本次发布已完成；不要覆盖既有密钥）
python tools/update_signing.py keygen --out-dir <仓库外的密钥根目录>\primary-2027 --key-id primary-2027
python tools/update_signing.py keygen --out-dir <仓库外的密钥根目录>\backup-2027 --key-id backup-2027

# 1) 构建绿色包（生成 release-manifest.json、zip、.sha256）并核对构建输出
powershell -NoProfile -ExecutionPolicy Bypass -File tools/build-green-release.ps1

# 2) 从最终 zip 生成清单
python tools/update_signing.py build-manifest --version 0.12.3 --tag v0.12.3 --zip dist/WinUpdateLock-v0.12.3-portable.zip --out dist/update-manifest.json

# 3) 主密钥签名（或应急时用 backup-2027 私钥/--key-id backup-2027）
python tools/update_signing.py sign-manifest --manifest dist/update-manifest.json --key <仓库外密钥目录>/primary-2027_private.pem --key-id primary-2027 --out dist/update-manifest.json.sig

# 4) 独立验证（公钥为内置公钥）
python tools/update_signing.py verify-manifest --manifest dist/update-manifest.json --signature dist/update-manifest.json.sig --key-id primary-2027 --public-key-hex e799235994832986747b12f9a578d739c069480f8b3d7d58a5171022928ff38c
```

发布前必须核对：清单的 `assetSha256`/`assetSize` 与 zip 一致、签名通过、清单/签名/zip 一起上传到同一 Release，并在上传后重新下载验证（T159）。签名后不要再修改 zip、清单或重打包。

`keygen` 要求输出目录**不存在**（每次新建路径；拒绝仓库内路径）；在 Windows 上按**当前用户 SID**（`whoami /user`）用 `icacls` 去掉继承并只授权当前用户、SYSTEM、Administrators，**ACL 收紧失败则拒绝创建密钥**（非 Windows 用 chmod 0700）。私钥仍是**无口令的 PKCS#8**；请把密钥放在受控离线介质/加密盘中并做离线备份，不要把唯一副本留在工作机。

## 5. 客户端验证流程

`UpdateLock.Core.ps1` 内嵌自包含 Ed25519 验签器（C# + .NET `System.Numerics`，Windows PowerShell 5.1/.NET Framework 可用），用 RFC 8032 测试向量和篡改/错误密钥测试验证（T156）。它不依赖 OpenSSL、Python 或本机安装的密码学工具；首次使用验签时才编译，编译/初始化失败时更新失败关闭（不继续下载）。

`Get-AppUpdateInfo` / `Invoke-AppUpdate` 的实际流程：

1. 调用 `GET /repos/xiyan1314/win-update-lock/releases?per_page=100`，只考虑 `draft=false`、`prerelease=false` 且 tag 严格匹配 `vX.Y.Z`（无前导零）的 Release，按语义版本选最高版本；最高版本重复或没有合规 Release 时失败关闭。
2. 新版本必须在该 Release 中同时具有 zip、`update-manifest.json`、`update-manifest.json.sig` 三个资产（名称精确匹配、各一个）；zip 资产还须有预期的下载 URL、`state=uploaded` 和有效大小。
3. 从由嵌入式仓库/标签/资产名构造的 GitHub URL 下载清单与签名（设置超时与大小上限），**先验签**。未知 keyId、格式/算法不符、签名无效、签名长度/编码无效或验签器不可用都会拒绝。
4. 验签通过后严格解析清单并校验：恰好 9 个字段、字段类型、`format=1`、`algorithm=ed25519`、`repository` 为内置仓库、版本/tag 与最高 Release 一致且 `tag=v+version`、资产名必须为 `WinUpdateLock-v<version>-portable.zip`、资产 URL 必须是该仓库/该 tag/该资产名对应的 Release 下载 URL、`assetSize` 与 GitHub Release 资产大小一致、`assetSha256` 为 64 位大写 hex。
5. 校验失败时**不会显示为可安装更新**，也不会回退到标签源码包、旧版本或未签名资产。GUI/CLI 会展示签名校验通过及所用 keyId；错误提示旁会提醒不要绕过签名校验手动安装。
6. 用户确认自动更新后，`Invoke-AppUpdate` 再次获取信息并强制要求 `SignatureVerified=true`、已知 keyId、上述版本/标签/仓库/资产名/URL/size/SHA-256 全部一致；随后下载 zip，校验实际字节数等于签名清单的 `assetSize`、SHA-256 等于 `assetSha256`，再解压并校验包内 `release-manifest.json` 与全部 payload 哈希，最后备份/复制/收紧 ACL/健康检查/回滚。任一步失败都中止，不安装。
7. 发布说明（仅从该 tag 的 `CHANGELOG.md` 读取，不使用 Release 正文）只用于显示，不参与信任决策；Release 正文和说明本身不由该签名机制签名。更新说明标题允许空白、全角/半角左括号或行尾（T161）。

v0.12.3 的验签器放在现有的 `UpdateLock.Core.ps1` 中而不是新脚本文件：v0.12.2 的更新白名单不接受新文件名；这样 v0.12.2 客户端仍能用其 Release 资产自更新路径安装 v0.12.3。v0.12.2 客户端在安装 v0.12.3 时**不验签**（见兼容性），因此首次升级仍需信任来源。

## 6. 密钥轮换、吊销与备份

- **主密钥泄露/丢失**：立即停止使用主密钥；用备份私钥（`--key-id backup-2027`）签名发布一个包含新内置公钥、移除已泄露主密钥的修复版本，并让客户端安装该版本。v0.12.3 客户端内置两把公钥，接受任一已内置密钥签名的最新 Release；它没有在线吊销列表，也不会自动信任新生成但未内置的公钥。
- **备份密钥泄露**：如果主密钥未泄露，用主密钥签名发布移除备份公钥/新配备份公钥的版本。若两把私钥都泄露，现有信任体系失效，需要手动分发新构建并重新建立信任。
- **日常流程**：只用主密钥签名，备份私钥只用于应急；备份私钥应在离线受控介质上保存并限制访问。轮换后保留旧版本签名作为历史证据，但不要把已吊销私钥继续上传或写入文档。
- 该机制不提供密钥时间戳/透明日志；它能防止仅攻破 GitHub 账户/Release 资产的攻击者伪造更新，但防不了持有私钥的攻击者或本机管理员。

## 7. Release 资产覆盖与旧版本兼容

- v0.12.2 及更早：更新检查使用 GitHub tags/Release；v0.12.2 会优先下载 Release 的 zip 与 `.sha256` 并校验，随后校验 `release-manifest.json`。它**不验证** `update-manifest.json`；从 v0.12.2 升级到 v0.12.3 是一次性的信任过渡（TOFU）。预发布测试已验证 v0.12.2 自更新白名单能接受 v0.12.3 包（没有新增运行文件名，T159）。
- v0.12.3 及以后：仅接受上述签名清单/资产流程；不再回退 tag 源码包。旧 v0.11.x 仍可能通过自己的 tag 更新器安装源码包，建议这类用户直接下载 v0.12.3 绿色包并按 README 说明手动升级。
- 首次运行/首装：绿色包仍无 Authenticode 代码签名。UAC 提权执行的是未签名包内脚本；自更新清单签名不会解决首次运行信任问题，也不验证绿色包来源。只从官方 Releases 下载并核对 SHA-256。
- 实际 Release 与发布后的验证结果记录在 `docs/TESTING.md`（T156-T161）和 `docs/RELEASE_NOTES_v0.12.3.md`。

## 8. 人工验证下载

```powershell
# 1) 核对 zip 的 SHA-256 与 .sha256 文件
Get-FileHash .\WinUpdateLock-v0.12.3-portable.zip -Algorithm SHA256

# 2) 从仓库 v0.12.3 tag 取得验证工具（也可用 git clone），然后：
python tools/update_signing.py verify-manifest --manifest .\update-manifest.json --signature .\update-manifest.json.sig --key-id primary-2027 --public-key-hex e799235994832986747b12f9a578d739c069480f8b3d7d58a5171022928ff38c
# 或主密钥不可用/备用签名发布时：
# --key-id backup-2027 --public-key-hex 8652668ac26dda8e149234f6b49dd95b28d0ac50037e8b412bb2824c5a8413c4

# 3) verify-manifest 只验证 update-manifest.json 的签名；再比对清单的
#    assetSize/assetSha256 与你下载的 zip，并核对 zip 的 SHA-256。
```

`verify-manifest` 不会验证 Authenticode 签名，也不会执行下载的包。清单签名通过只表示清单被对应私钥持有者认可；如果 zip 的 size/SHA-256 与清单不一致，拒绝运行。

**手工验证只能使用本文列出的内置公钥 hex。** 不要用未经核实的公钥或仅以 OpenSSL/Python 库的宽松验签结果替代客户端验签：客户端自包含实现会额外拒绝小阶公钥/R、非规范编码、尾随空白与重复 JSON 键等；某些外部库可能接受这些异常形式。`tools/update_signing.py` 的 `verify-manifest` 已对字段/类型/重复键与尾随空白做严格校验，但信任决策仍以客户端使用内置公钥的结果为准。

## 9. 已知边界（请勿过度声称）

- 已完成：**自更新清单** Ed25519 签名、内置主/备公钥、下载前验签、版本/标签/仓库/资产大小与 SHA-256 绑定、无签名回退、GUI/CLI 提示。
- 未完成：**Authenticode 代码签名**（首装绿色包、脚本、启动器仍显示未知发布者）；真实管理员 VM 验收（v0.12.3 未重建 VM/ISO，宿主机完成 T156-T158、T160-T161，T159 发布后补记）；标准用户/多用户 UAC；Windows Update 引擎本身的回归。
- 发布说明/Release 正文、GitHub API 响应、下载可用性仍受 HTTPS、GitHub 账号与可用性影响；签名保证的是更新内容的发布者真实性/完整性，不保证 GitHub 或主机没有可用性/回滚层面的攻击（例如删除较新的 Release 只会让客户端看不到更新，不能伪造更低版本升级）。
- 密钥文件未使用口令加密，依赖文件系统 ACL、账户安全和离线备份；请按组织的密钥管理要求处理。
