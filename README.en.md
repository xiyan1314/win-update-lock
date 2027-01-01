# WinUpdateLock

**English** | [简体中文](README.md)

[![GitHub release](https://img.shields.io/github/v/release/xiyan1314/win-update-lock?style=flat-square)](https://github.com/xiyan1314/win-update-lock/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-green?style=flat-square)](LICENSE)
[![Platform: Windows 11](https://img.shields.io/badge/platform-Windows%2011-0078D4?style=flat-square)](#requirements)
[![PowerShell 5.1](https://img.shields.io/badge/PowerShell-5.1-5391FE?style=flat-square)](#requirements)

**Current version:** v0.12.2 — first-run onboarding, friendly entry, and expanded real-VM acceptance.
**Release:** [v0.12.2](https://github.com/xiyan1314/win-update-lock/releases/tag/v0.12.2) · **Portable asset:** `WinUpdateLock-v0.12.2-portable.zip` (plus its `.sha256` sidecar included) · **Release notes:** [docs/RELEASE_NOTES_v0.12.2.md](docs/RELEASE_NOTES_v0.12.2.md)

> **Windows Update only when you ask.**
> WinUpdateLock hard-locks Windows automatic updates by default. When you want updates, explicitly unlock, choose the updates you want, install them, and let the app lock everything again automatically.

WinUpdateLock is a Windows 11 update controller with a graphical interface and a command-line interface. It stops Windows Update from installing updates on its own schedule, yet keeps a deliberate “Update Windows” workflow that unlocks temporarily, lists available updates, installs only what you select, and then re-locks automatically. Before locking it records the original state so the lock can be undone; it also supports feature updates (hidden by default), a security-only selection preset, automatic restart after a successful update install, a monthly reminder, and diagnostics and repair.

> **First-run trust warning.** Only run the first-run package from the official [v0.12.2 release](https://github.com/xiyan1314/win-update-lock/releases/tag/v0.12.2) page. The first run requests administrator elevation, validates the mandatory release manifest and stages the runtime into trusted Program Files (normally `C:\Program Files\WinUpdateLock`) on 64-bit Windows, and re-points persistent tasks. A modified package would receive the same privileges. v0.12.2 is unsigned, so Windows cannot verify the publisher for you; the manifest is an integrity check, not a publisher signature. Treat the download source as part of your trust boundary. The green package is the installer/bootstrap, not the place where persistent tasks and the launcher run from. v0.12.2 was exercised in a real Windows 11 VM: clean first-run onboarding/default and skip paths, old v0.11.2 upgrade regression, package uninstall, and friendly entry on en-US; UAC was approved via host keyboard automation and onboarding dialogs via VM UI automation. Standard-user/multi-user UAC, code signing and other gaps remain — see Validation status.

![WinUpdateLock main window](docs/screenshot-gui.png)

## What problem it solves

### Windows Update on your terms

Windows Update is designed to install updates and restart on its own schedule. WinUpdateLock gives you a hard, persistent lock instead of a one-time delay:

- **Locked by default:** Windows Update services, update tasks, policies and service-key ACLs are locked; the state survives reboots. It does not rely on a background daemon or a kernel driver.
- **Update only when you choose:** the “Update Windows” flow temporarily releases Windows Update, queries available updates, lets you select what to install, and re-locks afterwards.
- **Reversible:** before the first lock it saves the original service start types, task states, policy values and service-key DACLs; “Permanently unlock” restores them. Relocking from a mixed state keeps the existing backup.
- **No silent updates:** Windows Update can still be used intentionally, including security updates, drivers and feature upgrades, but automatic installation and automatic policy override are blocked while locked.

### Why v0.12.2 is a green release with a protected runtime

A green package is a portable ZIP that you extract and run without a setup wizard. Previous versions could be run directly from a git clone or from the extracted folder. That folder is user-writable, while some Windows scheduled tasks and the desktop launcher execute its scripts with SYSTEM or elevated privileges. A standard user or a non-admin process could replace those scripts and have them run by a persistent privileged task.

v0.12.0 introduced the green-release model; v0.12.1 and v0.12.2 keep it:

- **The green package is only the delivery and bootstrap vehicle.** It can be moved or deleted after the first run completes.
- **The first run stages a protected runtime** under trusted Program Files (normally `C:\Program Files\WinUpdateLock`), owned by Administrators and writable only by Administrators/SYSTEM (Users get read/execute access). It requires 64-bit Windows and 64-bit Windows PowerShell 5.1.
- **Persistent SYSTEM and login tasks, plus WinUpdateLock-owned launcher shortcuts, point at the protected runtime** — not at the package or an old clone.
- **Existing persistent `WinUpdateLock-*` tasks and owned desktop/Start Menu/pinned-taskbar shortcuts are migrated** to the protected runtime on first run. Migration verifies the new task/shortcut targets; the temporary SYSTEM helper task runs an ACL-hardened copy in the data directory, not from Program Files.
- **Data stays separate** in `C:\ProgramData\WinUpdateLock` (or a custom data directory configured through the pointer in ProgramData), so the package can be removed, upgraded or replaced without losing settings, backups or logs.
- **Integrity is mandatory:** every package must include `release-manifest.json` with canonical SHA-256 hashes; deployment rejects a missing/invalid manifest, and runtime health checks all listed files, required files, owner/ACL and unlisted `.ps1`/`.cmd` scripts. This is integrity verification, not a publisher signature.
- **The first-run package must come from the official release** and is elevated by UAC; an untrusted package would run with the same privileges before the runtime exists.

The Windows Update locking/restore engine and the security hardening from v0.11.3 are retained. See [CHANGELOG.md](CHANGELOG.md) and [docs/RELEASE_NOTES_v0.12.2.md](docs/RELEASE_NOTES_v0.12.2.md) for the release history.

## Features

- **Green package and protected runtime (v0.12.2):** one portable ZIP (`WinUpdateLock-v0.12.2-portable.zip`), mandatory `release-manifest.json` and canonical SHA-256 verification, staging to trusted Program Files (normally `C:\Program Files\WinUpdateLock`) with runtime ACL/health checks, and migration of persistent tasks plus strictly owned launcher shortcuts. The package never hosts persistent privileged components and can be removed after deployment.
- **First-run onboarding (fresh first install only):** after deployment, a first-run dialog offers three default-checked options — Lock Windows Update now (recommended), Create a desktop shortcut for the current user, and Start in the tray when signing in to Windows — with **Get started** and **Skip setup**. Get started applies the selected actions then shows a completion summary (locked/shortcut/start-at-sign-in, or partial problems with details); Skip setup applies nothing and shows an info message pointing to the main-window Lock update button and Settings. Every option can be changed later in Settings. The deployment notice now says to use protected runtime files or the desktop shortcut if you created one, and no longer assumes a launcher exists by default. Onboarding appears only on a genuinely new install (no prior runtime or data directory before deployment, no migrated items, no configured state); existing installs, old data, and skipped installs do not see it again.
- **Friendly top-level entry:** the package includes `0-先看我.txt` (Chinese quick notes, SmartScreen/antivirus/uninstall guidance) and `1-一键安装并启动.cmd` (a thin wrapper that calls `UpdateLock.GUI.cmd`); both are deployed into the runtime. The friendly entry was exercised on the en-US VM.
- **Migration guards and shortcut ownership:** task migrations verify interpreter, runtime script path and working directory; shortcuts (desktop, Start Menu and pinned taskbar) are changed only when strict ownership is proven. Failures are reported, old owned items may be removed, and a pending marker retries migration on the next runtime launch.
- **Hard lock that survives reboots:** disables wuauserv, UsoSvc and WaaSMedicSvc; disables the UpdateOrchestrator / WindowsUpdate tasks; sets Windows Update policies; and blocks SYSTEM from reverting service start types through service-key ACLs.
- **No resident daemon:** the lock is configuration in Windows services, tasks, policies and registry ACLs. WinUpdateLock does not install its own Windows service or registry auto-start; optional login-startup, monthly-reminder and timeout-watchdog tasks are created only when needed.
- **Update Windows flow:** temporarily unlock, query, choose updates (feature updates hidden by default), install, and re-lock automatically; a security-only preset can check known security updates without installing anything by itself.
- **Update mode:** only the Windows Update services are released during an update session; auto-update tasks and policies stay locked, and the backup taken before entering update mode is preserved.
- **Timeout safety net:** a SYSTEM scheduled task (`WinUpdateLock-AutoRelock`) re-locks when an update selection or installation overruns; it retries after failures and has an emergency path when the machine-wide operation lock is stuck.
- **Dynamic backup and restore:** records the original service start types, task states, policy values and service-key DACLs; automatically discovered update services/tasks are added to the backup and included in later locks.
- **Automatic discovery:** scans Windows Update-related services, scheduled tasks and policies; extra services/tasks join locking and backups, while extra policies are reported only.
- **Diagnostics and repair:** F6 opens discovery results, self-check findings, backup status and repair options; repair can reapply a lock, rebuild a missing backup, or re-lock an unlocked system, then validates the result.
- **GUI and tray:** card-style main window, live state card, lock/unlock/update actions, recent-operation log with Ctrl+F filtering, tray icon coloured by lock state, single-instance window wake-up and keyboard shortcuts.
- **Themes, languages and high DPI:** System/Light/Dark themes, Simplified Chinese and English UI (855 English resource strings), Per-Monitor V2 high-DPI scaling, and readable layouts across dialogs.
- **Settings:** startup-to-tray, minimize-to-tray-on-close, desktop launcher location, monthly reminder day/time, language, theme, and data/log locations. The primary Settings button is **OK** (formerly Save): OK saves and closes; Enter accepts; Cancel/Esc cancels. Theme and language remain immediate-save controls, and the OK/save behavior is unchanged from v0.12.0.
- **Desktop launcher:** current-user or public desktop shortcut; fresh installs/saves create the ASCII name `WinUpdateLock.lnk`, while a legacy `Windows更新开关.lnk` is still detected and migrated. It starts the protected runtime GUI and requests administrator elevation; migration also repairs owned Start Menu and pinned-taskbar shortcuts.
- **Monthly update reminder:** optional Windows task (`WinUpdateLock-Reminder`) that shows the current self-check and can open the main window; it never installs updates or changes the lock by itself.
- **Data and History:** migrate the whole data directory, change the log location, view log size/earliest entry/classification, and clear only the current log file.
- **Multi-session concurrency:** a machine-wide operation mutex serializes lock/unlock/update, watchdog, migration, log-directory and uninstall operations; a separate settings lock serializes field-level settings merges.
- **Responsive background jobs:** lock, unlock, query, install and repair run as cancellable background jobs with per-kind timeouts; cancelled/timed-out lock/query/install/repair jobs start a recovery lock.
- **Self-update:** user-directed GitHub release checks and notes; prefers the `WinUpdateLock-v<version>-portable.zip` Release asset (verifying its optional `.zip.sha256` sidecar), extracts into a protected data-directory temp folder, validates the mandatory manifest against the target version, backs up the runtime, copies the payload, reapplies runtime ACLs and requires exit/reopen. When no Release asset exists it falls back to the tag source archive, which must still contain a valid mandatory manifest. Self-update does not verify a publisher signature.
- **Uninstaller:** restores Windows Update and validates restore; runtime-aware (direct runtime deletion when run from the green package, inline EncodedCommand cleanup when run from the runtime, no `%TEMP%` cleanup script); removes tasks, strictly owned desktop/Start Menu/pinned-taskbar shortcuts, data and custom log; task/shortcut cleanup failures block data/runtime deletion; the package folder is user-managed and remains manual; restore failures keep program and data.
- **Security hardening (v0.11.3 plus v0.12.x deployment checks):** mandatory release manifest with canonical LF-normalized SHA-256 for text files, no unlisted runtime `.ps1`/`.cmd`, trusted Program Files root lookup, runtime ACL/health verification, 64-bit requirement, owner/ACL checks for admin-side data operations, a shared path whitelist, reparse-point rejection, strict shortcut ownership, ASCII/legacy shortcut compatibility, backup integrity, fail-closed migration/uninstall/lock checks, and elevation-chain environment hardening: entry points sanitize PSModulePath to system-only module folders before any module auto-load or self-elevation, the .cmd launchers pre-clean PSModulePath, and system binary paths use Environment.SystemDirectory or known folders instead of user-overridable variables.
- **No kernel driver and no licensing/Defender bypass:** everything uses built-in Windows mechanisms (services, Task Scheduler, policies, registry ACLs) and can be undone by the uninstaller or by “Permanently unlock”.

## Requirements

- **64-bit Windows 11 and 64-bit Windows PowerShell 5.1.** The UI and locking engine target Windows 11 on 64-bit Windows; run the 64-bit Windows PowerShell 5.1 (`%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe`). The protected runtime root is resolved from the trusted Windows Program Files known folder/registry (normally `C:\Program Files\WinUpdateLock`), not from environment variables. 32-bit PowerShell/Windows are unsupported; other Windows versions are not validated (see Limitations and validation status).
- **Windows PowerShell 5.1** (the built-in 64-bit Windows PowerShell; WinForms UI and Task Scheduler COM are used).
- **An administrator account and UAC consent** for first-run deployment, the GUI, normal CLI operations and uninstall. A standard user can run the bootstrap, but must supply administrator credentials when UAC appears.
- **An official v0.12.2 green package** (`WinUpdateLock-v0.12.2-portable.zip`) with its mandatory `release-manifest.json`; optional `.sha256` sidecar. The first-run package is the trust boundary; do not use re-uploaded or modified copies.
- **Optional network access** for the built-in self-update and release notes. Core locking, unlocking and local maintenance work offline.
- **For a custom data directory:** an empty folder on a local fixed NTFS or ReFS volume; see “Data and History” and the Limitations section.
- **For existing installations:** persistent `WinUpdateLock-*` scheduled tasks and strictly owned WinUpdateLock launcher shortcuts are migrated on first run; keep the old clone/package until migration succeeds. Onboarding is not shown for upgrades or already-configured states. On v0.11.x the old tag updater may still install the newer v0.12.x source archive; a manual green-package migration is recommended and was exercised from v0.11.2 to v0.12.2 in the VM.

## Download and quick start

### Quick start (3 steps)

1. **Download and verify.** Open the official [v0.12.2 release](https://github.com/xiyan1314/win-update-lock/releases/tag/v0.12.2) page. Download `WinUpdateLock-v0.12.2-portable.zip` and, if published, `WinUpdateLock-v0.12.2-portable.zip.sha256`; verify it with `Get-FileHash .\WinUpdateLock-v0.12.2-portable.zip -Algorithm SHA256` if you wish. Use only official release assets. **Unsigned warning / SmartScreen / antivirus:** v0.12.2 is unsigned, so SmartScreen or antivirus may warn; confirm you downloaded from the official Releases page and that the checksum matches, and allow it only if you trust the source. Do not disable security controls. The manifest and hashes detect corruption or mismatch; they are not a publisher signature.
2. **Extract and run the friendly entry.** Extract the complete ZIP to a local folder (do not run from inside the ZIP). Read `0-先看我.txt` for Chinese quick notes, then double-click `1-一键安装并启动.cmd` — a wrapper that calls `UpdateLock.GUI.cmd` (or run `UpdateLock.GUI.cmd` / `UpdateLock.cmd` / `UpdateLock.ps1` directly). Approve the real UAC prompt; 64-bit Windows PowerShell is required. On a **fresh first install**, the first-run setup dialog appears with three default-checked choices: **Lock Windows Update now (recommended)**, **Create a desktop shortcut for the current user**, and **Start in the tray when signing in to Windows**. Click **Get started** to apply them and show a completion summary (or partial problems with details), or **Skip setup** to apply nothing and see a message pointing to the main-window Lock update button and Settings. Upgrades and already-configured installs skip onboarding and show the normal migration notice; the deployment notice now says to use protected runtime files or the desktop shortcut if you created one, not that a launcher exists by default.
3. **Finish and clean up.** After onboarding/deployment succeeds, the extracted package folder may be moved or deleted; use the protected runtime or the desktop shortcut if you created one. Every onboarding option can be changed later in Settings. If you skipped setup, click **Lock update** in the main window and enable the shortcut/start-at-sign-in in Settings. Keep an old clone/package only until its tasks and shortcuts have migrated; then remove it. If migration reports an error, keep the old clone, fix the reported item and retry; a pending marker retries on the next runtime launch.

Existing data in `C:\ProgramData\WinUpdateLock` — or in a custom data directory referenced by `data-dir.json` — is preserved. Do not delete ProgramData when moving or deleting the package or old clone. If the app detects an existing installation, an in-app upgrade or a newer green package keeps data while replacing the protected runtime; see “First run, upgrade, and uninstall”.

### After the first run

- **Normal launches:** use the installed desktop launcher or run the protected runtime (normally `C:\Program Files\WinUpdateLock`) with 64-bit Windows PowerShell. The package is no longer required for operation.
- **Direct runtime launch caveat:** starting the installed runtime directly (CLI, desktop launcher, startup task or tray) does not re-run package deployment or full payload/manifest/ACL health checks on every launch; it retries any pending migration marker and runs from the installed runtime. Runtime health is checked during deployment/self-update and by autolock's healthy-runtime fast path. If runtime files may be corrupted or were changed manually, reinstall from the official green package; do not hand-copy files into Program Files.
- **Scheduled tasks and launcher:** the auto-relock watchdog, optional monthly reminder and optional login-startup tasks, plus strictly owned WinUpdateLock launcher shortcuts, invoke the protected runtime — not the extracted package and not an old clone. The temporary SYSTEM helper task is created on demand and runs an ACL-hardened `SystemTaskAction.ps1` copy in the protected data directory, not from Program Files.
- **Updates:** use the installed app's built-in updater (Release portable asset preferred, tag-archive fallback) or download a newer green package. Exit/reopen as prompted; ProgramData data is kept.
- **Uninstall:** use More... → Uninstall WinUpdateLock... in the installed app, or `Uninstall.cmd` / `Uninstall.ps1` from the package or runtime. When run from the package it deletes the runtime directly after stopping; when run from the runtime it removes the runtime after exit with an inline encoded command (no `%TEMP%` cleanup script). The package folder is user-managed and is not auto-deleted.
- **Do not delete or move the protected runtime manually.** The runtime is a per-machine installation under trusted Program Files (normally `C:\Program Files\WinUpdateLock`); if it is removed or corrupted, scheduled tasks and launchers fail until you reinstall from the green package.

## Green package vs. protected runtime

The v0.12.2 release (building on the v0.12.0/v0.12.1 green releases) separates three things that older versions often combined:

| | Green package | Protected runtime | Data directory |
|---|---|---|---|
| **What it is** | Portable ZIP used for first-run deployment, upgrade and optional uninstall entry points | Installed program that runs the GUI, CLI, helper scripts and scheduled tasks | Settings, backups, logs, discovery cache and runtime state |
| **Location** | Wherever you extract it; user-chosen | Trusted Program Files (`C:\Program Files\WinUpdateLock` normally; resolved from the Windows Program Files known folder/registry) | `C:\ProgramData\WinUpdateLock` by default, or a custom directory configured through the pointer |
| **Writable by** | You / the extracting user; treat it as an installer | Administrators/SYSTEM; Users read/execute | Administrators/SYSTEM; Users read/execute, with owner and path checks |
| **Used for** | First-run bootstrap and migration; manual upgrade/reinstall; optional uninstall bootstrap | All normal operations; persistent tasks and launcher | Persistent state; survives package deletion and runtime upgrades |
| **After deployment** | Can be moved or deleted | Required; do not edit or delete manually | Required; delete only through the app/uninstaller or a deliberate manual migration |

**Runtime files are staged from the package.** The first run requires a valid `release-manifest.json` (there is no fallback for a missing manifest), verifies canonical content hashes (LF-normalized text), required files, safe paths and script syntax, and stages the program files into trusted Program Files, then points the persistent components at that runtime. Runtime health checks every manifest-listed file, required files, owner/ACL and rejects unlisted `.ps1`/`.cmd` scripts. The package is not a privileged execution location: a standard user modifying the extracted package does not change what the SYSTEM/login tasks or launcher run.

**Persistent components point at the runtime.** On first run and upgrade, the following persistent components are migrated to reference the protected runtime root (normally `C:\Program Files\WinUpdateLock`):

- `WinUpdateLock-AutoRelock` — SYSTEM timeout watchdog (created during update sessions).
- `WinUpdateLock-Reminder` — optional monthly reminder, running as the current user with highest privileges when that user is logged on.
- `WinUpdateLock-Startup` — optional “start in the tray when signing in” task, running as the current user with highest privileges.
- Strictly owned desktop, Start Menu and pinned-taskbar shortcuts that launch WinUpdateLock's GUI (new installs use `WinUpdateLock.lnk`; a legacy `Windows更新开关.lnk` is also recognized), which start the runtime GUI hidden and request UAC as needed.

The temporary SYSTEM helper task `WinUpdateLock-SystemTaskAction` is created on demand and runs an ACL-hardened `SystemTaskAction.ps1` copy in the protected data directory (not from Program Files); it is not a persistent login/startup task and is not part of first-run persistent-task migration.

Persistent product `WinUpdateLock-*` tasks and owned app-launch shortcuts are migrated; triggers and run principals are left intact while the action is updated. Task migration verifies interpreter, runtime script path and working directory; shortcut migration requires strict ownership and verifies target/arguments/working directory, handling both the new ASCII `WinUpdateLock.lnk` and legacy `Windows更新开关.lnk` names. If an owned task/shortcut cannot be migrated, the old owned item may be removed and reported; other custom tasks or shortcuts are outside this migration. Migration failures are recorded and a pending marker retries them on the next runtime launch.

**Old clones and old packages are no longer execution targets.** If an older v0.11.x clone or extracted folder created any of the above persistent tasks or launcher shortcuts, those references are repointed. After the first run reports success, the old clone can be deleted; it is no longer needed for locking, updating, reminders or self-update. Data that was in ProgramData remains there; an old clone itself is not a data directory. Old v0.11.2 cannot create its hardcoded Chinese shortcut name on English Windows; if it falls back to an ASCII `WinUpdateLock.lnk`, v0.12.1 recognizes and migrates it.

**The runtime location is trusted Program Files; data is configurable.** The green package is portable in the sense of delivery and removable packaging, not in the sense of letting persistent tasks run from an arbitrary folder. The runtime root is resolved from the trusted Program Files known folder/registry and requires 64-bit Windows; data can still live in ProgramData or be migrated to a supported custom directory. Runtime files live under Program Files.

## Security model

v0.12.2 uses Windows' own privilege and file-system boundary rather than a resident privileged agent:

1. **The package is trusted only at the first-run/upgrade bootstrap and self-update.** It requests UAC, requires and validates `release-manifest.json` (version, canonical SHA-256 hashes, required files, safe relative paths and PowerShell syntax), refuses deployment while another WinUpdateLock process or update session is active, backs up the current runtime under `app-backups`, stages a validated tree beside the runtime, verifies its manifest/required files/owner/ACL/health, swaps it into place with rollback, and migrates persistent components with guards. A missing or invalid manifest is rejected; there is no unmanifested deployment fallback. A tampered package would run with the same administrator rights; manifest/hash checks detect corruption or mismatch, but are not a publisher signature.
2. **The runtime is protected by trusted Program Files.** The runtime root is resolved from the Windows Program Files known folder/registry (normally `C:\Program Files\WinUpdateLock`), must be an existing non-root drive path without reparse points, and requires 64-bit Windows/PowerShell. It is owned by Administrators with write access limited to Administrators/SYSTEM; Users have read/execute. Before staging, the target and ancestors are checked for reparse points; the target must be an empty directory or an existing WinUpdateLock runtime, and an unrelated non-empty directory stops deployment. Health checks cover manifest validity, all required and listed files, unlisted `.ps1`/`.cmd` scripts, owner and ACL. A standard user cannot replace the scripts that SYSTEM/login tasks execute.
3. **Persistent components are repointed, not left on the package or old clone.** Existing persistent `WinUpdateLock-*` tasks and strictly owned desktop/Start Menu/pinned-taskbar shortcuts are migrated with verification guards; both ASCII `WinUpdateLock.lnk` and legacy `Windows更新开关.lnk` names are handled. Unowned tasks/shortcuts are left alone; failed owned items may be removed and reported, and a pending marker retries migration. The package and old clone can be removed without breaking successfully migrated components.
4. **Data is kept separate and protected.** `C:\ProgramData\WinUpdateLock` (or a custom data directory) is the only place for settings, backups, discovery data, logs and runtime state. Administrator-side data operations trust only Administrators/SYSTEM-owned data directories, pointer files and key files; the default pointer directory and custom data directory are ACL-hardened. The ephemeral SYSTEM helper task runs an ACL-hardened `SystemTaskAction.ps1` copy in the data directory, not from Program Files.
5. **Paths and reparse points are checked.** The data-directory pointer, migration targets and `-DataPath` share a whitelist that rejects system/program/shared roots and their protected ancestors, known Windows folders (Common Start Menu, Templates, Public Documents/Pictures/Music/Videos, Users\Default, and their subpaths), physical redirects, and paths through junctions/symlinks. Data trees containing reparse points are rejected.
6. **Backup and restore are restrained.** Restoration accepts baseline services, automatically discovered update services, and extra update services recorded in a structurally valid, owner-trusted backup. Backup integrity is checked before restore; uninstall verifies that services, ACLs, policies, tasks, update mode and the watchdog are in the expected state.
7. **Failures fail closed.** A normal lock rechecks the final state before deleting the watchdog; task-enumeration and restore-verification failures stop or trigger the emergency path instead of treating an empty/partial result as success. Uninstall keeps program and data if restore verification fails, and keeps data/runtime if task or shortcut cleanup fails. Run from the package it deletes the runtime directly after stopping; run from the runtime it removes the runtime after exit via an inline EncodedCommand (no user-TEMP cleanup script). The package folder is never auto-deleted.
8. **No kernel driver or undocumented OS patching.** The lock uses services, Task Scheduler, Windows Update policies and service registry ACLs; unlock and uninstall use the same mechanisms plus the backup.

**What this model does not protect against:** a compromised local administrator or SYSTEM account, a malicious untrusted first-run package, an attacker who can replace the official Release download, or a compromised signing/update channel. The model protects against standard-user tampering with privileged scripts and against accidentally running persistent components from a user-writable folder. UAC is still a human trust decision; v0.12.2 is unsigned. A same-user medium-integrity process can still tamper with other persistent user environment variables or user-profile settings; the module search path and system binary paths used by the elevated chain are hardened, but UAC remains a same-user trust boundary.

## First run, upgrade, and uninstall

### First run and legacy migration

The first run performs the one-time transition from a portable package or older clone to the protected runtime.

- **UAC and platform:** approve elevation. Without administrator approval, the bootstrap cannot write to trusted Program Files or migrate tasks. Run from 64-bit Windows 11 with 64-bit Windows PowerShell 5.1; 32-bit PowerShell is unsupported. The v0.12.2 VM acceptance ran from an Administrator account; the real UAC prompt was approved via host keyboard automation (not bypassed), and onboarding/summary/skip dialogs were clicked via high-integrity VM UI automation. Standard-user credential entry and multi-user scope were not tested.
- **First-run onboarding (fresh first install only):** after deployment, a fresh install shows the first-run setup dialog. It appears only on a genuinely new install: before deployment there was no protected runtime and no data directory/pointer, the runtime was just deployed with no migrated tasks/shortcuts and no errors/warnings, and there is no `backup.json`, no `settings.json`, no `Startup` task and no desktop launcher. Existing installs, old v0.11.x data, v0.12.1-unconfigured upgrades and skipped installs do not show onboarding (T152/T154). Defaults are checked: **Lock Windows Update now (recommended)**, **Create a desktop shortcut for the current user**, **Start in the tray when signing in to Windows**. **Get started** applies selected actions, then shows a completion summary (Windows Update locked, desktop shortcut created, start at sign-in enabled — or partial problems with details); **Skip setup** applies nothing and shows an info message pointing to the main-window Lock update button and Settings. Every option can be changed later in Settings. Upgrades and all pre-existing installs do not show onboarding: old v0.11.2 with data (T152), v0.12.1 unconfigured and old-marker-only data (T154), and skipped installs get the normal notice only. The deployment notice now says to use protected runtime files or the desktop shortcut if you created one.
- **Staging and verification:** with administrator elevation, the bootstrap takes the deployment and operation locks, refuses to proceed while another WinUpdateLock process or an update session is active, and requires `release-manifest.json` (no fallback without it). It verifies manifest version, canonical hashes (LF-normalized text), required files, safe relative paths and PowerShell syntax; resolves the trusted Program Files runtime root; backs up any existing runtime under `app-backups`; stages under Program Files; verifies owner/ACL, all manifest-listed and required files, and absence of unlisted `.ps1`/`.cmd`; swaps into place with rollback; and cleans up old staging. If staging cannot complete, resolve the error and retry from the official package; do not manually copy files into Program Files.
- **Legacy migration:** existing persistent `WinUpdateLock-*` tasks (auto-relock, monthly reminder and login startup) and strictly owned desktop/Start Menu/pinned-taskbar shortcuts that launch WinUpdateLock's GUI are rewritten to use the protected runtime; triggers and run principals are retained while the task action is updated. Migration guards verify the interpreter, runtime script path and working directory for tasks, and ownership/target/arguments for shortcuts. New installs/saves use ASCII `WinUpdateLock.lnk`; legacy `Windows更新开关.lnk` is recognized and migrated. This includes tasks/shortcuts created by an older v0.11.x clone or extracted package. The temporary SYSTEM helper task runs from an ACL-hardened `SystemTaskAction.ps1` copy in the protected data directory, not from Program Files, and is not a persistent migrated task. In the real VM (T145/T152), old v0.11.2 AutoRelock/Reminder/Startup tasks were migrated to trusted absolute PowerShell plus runtime script paths and WorkingDirectory, with triggers and principals preserved; the old shortcut was rewritten to the runtime and its icon moved to the data directory. Old v0.11.2 itself cannot create the hardcoded Chinese shortcut name on English Windows; the tests used an equivalent legacy ASCII `WinUpdateLock.lnk`, which was migrated. The v0.12.2 old-upgrade regression (T152) confirmed no onboarding appears and the normal migration notice is shown.
- **Data:** existing ProgramData data and a valid custom data directory pointer are used as-is; the first run does not reset settings, backups, logs or discovery data. The VM migration test confirmed the old `old-install-marker.txt` in ProgramData was preserved.
- **Cleanup:** once deployment and migration succeed, the extracted green package may be moved or deleted, and the old clone may be deleted after confirming the persistent tasks/shortcuts migrated. Keep the old clone until then, in case the migration needs to be retried or the old tasks are still in use.
- **Scope:** persistent product `WinUpdateLock-*` tasks and strictly owned shortcuts that launch WinUpdateLock's GUI are migrated. Unowned shortcuts and other custom tasks are outside this migration and must be updated or removed by you.
- **Migration errors and retry:** if an owned task/shortcut cannot be updated or verified, the old owned item may be removed with a warning, or an error is recorded. Unresolved errors write `runtime-migration-pending.json` in the data directory; GUI/CLI launch stops and reports the error, and the next runtime launch retries migration. The timeout watchdog keeps its own guard/emergency path. Fix the reported issue (or re-enable a removed reminder/startup item in Settings) and retry before deleting the old clone.
- **If deployment/migration fails or UAC is declined:** do not delete the old clone or old tasks yet. Retry with the official package and an administrator account; use Diagnostics and Repair after the runtime is running if task/state issues remain.

### Upgrading

- **From v0.11.x (clone or extracted package):** the old v0.11.x updater is tag-based and does not validate the new mandatory manifest or protected-runtime ACLs. It may still see the v0.12.2 Git tag and install the v0.12.2 source archive into the old clone; after restart, the new v0.12.2 bootstrap stages the protected runtime and migrates tasks/shortcuts. That old-client tag-updater transition was **not** tested with a live old client and is not signature-verified. For a controlled, manifest-verified migration, run the official v0.12.2 green package manually, keep ProgramData data, and delete the old clone only after success. The manual green-package path was exercised from v0.11.2 to v0.12.2 in the real VM (T145/T152): tasks/triggers/principals, shortcut, runtime ACL/manifest/health, and the data marker were verified; old v0.11.2's hardcoded Chinese shortcut name cannot be created on English Windows, so the tests used an equivalent ASCII legacy shortcut. The old v0.11.x uninstaller does not recognize the protected runtime; use the new uninstaller.
- **From v0.12.0 or later:** use **More... → Check for software updates** (or Ctrl+Shift+U), or download a newer green package and run its entry point. Self-update prefers the matching GitHub Release asset `WinUpdateLock-v<version>-portable.zip` (for v0.12.2, `WinUpdateLock-v0.12.2-portable.zip`), verifies its optional `.zip.sha256` sidecar, extracts in protected data-directory temp, validates the mandatory manifest against the target version, backs up the runtime, copies the payload, reapplies the runtime ACL, and requires exit/reopen. If no Release asset exists it falls back to the tag source archive; that fallback still requires a valid mandatory manifest. The green package remains the authoritative manual upgrade/recovery path. The self-update path 0.12.0→0.12.1 was exercised only in isolation (not over the network in the VM); live network download/restart and the v0.12.1→v0.12.2 path remain untested.
- **No-downgrade rule:** a package older than a healthy installed runtime reuses the newer runtime instead of downgrading it. If the installed runtime is unhealthy and newer than the package, the app requires a newer/latest package. Do not try to work around this by manually copying files.
- **What an upgrade keeps:** ProgramData data (settings, backup, logs, discovery, custom data directory/pointer) is preserved; the previous runtime is backed up under `app-backups`; the protected runtime is replaced; persistent tasks and owned launcher shortcuts continue to target the runtime. You do not need to reconfigure the runtime path.
- **Before upgrading:** finish or cancel any active Windows Update session and close the GUI. Deployment refuses while another WinUpdateLock process or an update session is active; the app also blocks software updates during a Windows Update session. A running lock/query/install operation should not be active while upgrading.
- **Self-update trust:** self-update is user-directed, but neither the Release asset nor the tag archive is publisher-signature-verified; v0.12.2 is unsigned. The optional `.sha256` sidecar and mandatory manifest check content integrity, not who built the package. If an update check or install fails, use the manual Releases link shown by the app and install the newer green package. Network/proxy restrictions can prevent self-update. The 0.12.0→0.12.1 self-update was verified only in isolation, not over the network in the VM; live v0.12.1→v0.12.2 self-update was not tested.
- **After upgrading:** exit and reopen the app as prompted; the updater requires a reopen. The Windows Update lock state is unchanged by the app upgrade; data stays in ProgramData/custom.

### Uninstalling

- **GUI:** More... → Uninstall WinUpdateLock..., confirm, and approve UAC. The GUI asks the uninstaller to wait for it to exit.
- **CLI:** run `Uninstall.cmd`, or `Uninstall.ps1` from an elevated 64-bit PowerShell. By default it asks for the word `UNINSTALL`; `-Force` skips that prompt; `-WaitForPid` waits for a process.
- **Entry points and runtime awareness:** use `Uninstall.cmd` / `Uninstall.ps1` from the green package, from the installed runtime, or the installed app. UAC is requested when needed. The uninstaller checks the trusted runtime root for reparse points, trusted owner and WinUpdateLock ownership before considering it removable. If you run it from the package (or any location outside the runtime), it deletes the runtime directly and verifies the directory is gone; if you run it from the runtime itself, it schedules an inline PowerShell `-EncodedCommand` cleanup after exit (no cleanup `.ps1` is written to `%TEMP%`). Runtime self-removal is asynchronous.
- **VM acceptance (v0.12.1/v0.12.2):** clean uninstall from the package exited 0 in T144 and T150/T151/T152, ran the Windows Update restore path (no backup or the onboarding backup, depending on case), and removed runtime/data while keeping the green package; the v0.12.2 default run removed the created shortcut/task/data, the skip run removed runtime/data, and the old-upgrade run removed tasks/shortcut/data/runtime. Uninstall from the runtime (T147) exited 0, removed Reminder/Startup tasks, canceled AutoRelock, removed shortcut/data, and deleted the runtime after exit via inline EncodedCommand. The VM did not exercise lock/update/install flows.
- **Strict shortcut ownership:** it scans current-user/public desktop, Start Menu/Common Programs and the pinned-taskbar folder, and removes only shortcuts that are strictly owned by WinUpdateLock (references `UpdateLock.GUI` plus a matching product name, description or icon). Pinned taskbar and Start Menu shortcuts are handled by the same ownership rule; unrelated shortcuts are not removed.
- **What it removes:** on a fully successful run after restore and cleanup checks, it removes the `WinUpdateLock-*` scheduled tasks (including the transient helper), removes owned launcher shortcuts, removes the protected runtime (directly, or after exit when run from the runtime), and deletes the data directory — including custom data directories, the `data-dir.json` pointer, and a custom log file if configured. No lock remains after a successful uninstall. The package folder is not removed.
- **Restore verification:** before deleting program and data, uninstall verifies service start types/ACLs, policies, task state, the update-mode marker and the timeout watchdog. Windows-drifted tasks and absent non-baseline services do not block uninstall; if a backup-enabled task is still disabled, a service/ACL/policy is still locked, task enumeration is incomplete, or no usable task backup exists while current tasks are disabled, uninstall stops, keeps the runtime and data, and exits non-zero with the list of issues.
- **Task/shortcut cleanup failures block deletion:** a non-missing task-query/delete failure, a failed shortcut removal, a failed shortcut-handling object, or an unsafe runtime root (owner/ACL/reparse/not ours) sets a cleanup failure. In that case uninstall does **not** delete the data directory or the runtime, even if other steps succeeded, and exits non-zero with the failures; fix the reported issue and retry. Windows-drifted/missing tasks are skipped. A direct runtime deletion that fails after data deletion is reported separately as a runtime-removal failure.
- **Package folder and old clones are user-managed:** the extracted green package and any old clone are separate folders. The uninstaller never auto-deletes the package directory, whether you ran uninstall from the package or from the runtime; delete it manually if desired. If no protected runtime exists, the uninstaller reports that the package folder must be removed manually.
- **Old v0.11.x uninstaller:** it does not recognize the v0.12.2 protected runtime; after upgrading to the runtime model, use the new package/runtime/GUI uninstaller, not an old v0.11.x copy.
- **Keep options:** `-KeepData` preserves the data directory; `-KeepFiles` preserves program files for maintenance/testing. `-SkipWindowsUpdateRestore` skips restoring and verification (test/maintenance only). `-DataPath` is an isolated-test override; see Limitations. Task/shortcut cleanup failures still block runtime deletion and are reported; data is retained.
- **Do not run uninstall while you still need Windows Update locked:** it permanently restores automatic updates. Confirm you want Windows Update enabled again before proceeding.

## How the lock works

| Target | What locking does |
|---|---|
| `wuauserv` (Windows Update) | Stops the service, sets startup type to Disabled and registry `Start=4` |
| `UsoSvc` (Update Orchestrator) | Stops the service, sets startup type to Disabled and registry `Start=4` |
| `WaaSMedicSvc` (Update Medic) | Stops the service; registry `Start=4` and SCM disabled |
| UpdateOrchestrator / WindowsUpdate scheduled tasks | Disables all update tasks through a temporary SYSTEM task running the ACL-hardened data-directory helper copy (an administrator token is rejected by those tasks); automatically discovered extra update tasks are included |
| Windows Update policies | `DisableWindowsUpdateAccess=1`, `SetDisableUXWUAccess=1`, `NoAutoUpdate=1` |
| Service registry-key ACLs | Owner set to Administrators; SYSTEM denied SetValue/CreateSubKey/Delete/ChangePermissions/TakeOwnership; Administrators retain full control; automatically discovered extra update services are included when locking |

**Effect:** the Windows Update page in Settings reports errors, Windows Update COM searches fail, and the state remains locked after a reboot.

### What unlock restores

- Restores the service start types, task states, policy values and the three built-in service-key DACLs from `backup.json`; automatically discovered extra services/tasks are restored when recorded in the backup.
- Clears Windows' “Pause updates” settings so update functionality is genuinely available.
- If the backup is missing (for example, the machine was locked by another tool), unlock uses Windows defaults and logs a warning.
- The service-key owner remains Administrators after unlock (Windows does not let an ordinary administrator set it back to SYSTEM), but SYSTEM write access is restored and normal updates work.
- The tool does not install its own Windows service or auto-start registry entries; it uses built-in services, tasks, policies and ACLs.

## Updating Windows

### Update flow

1. Click **Update Windows...**. A background job temporarily unlocks Windows Update and queries available updates.
2. The update-selection window lists available updates. Feature updates (major version upgrades) are hidden by default; tick **Show feature updates (major version upgrades; may take longer and require a restart)** to reveal them. **Security only** checks updates recognised as security/definition updates without installing anything by itself.
3. Click **Install selected**. The background job re-checks, downloads and installs the selected updates, then re-locks automatically.
4. Click **Cancel and lock** or close the selection window to return to locked state without installing anything.
5. When installation finishes, the result is shown. If a restart is required, the app says so; the lock is already restored and staged updates continue after reboot.

The command-line `-Action update` keeps the older interactive list flow.

During an update session, Windows Update services are temporarily available while UpdateOrchestrator / WindowsUpdate tasks remain disabled and auto-update policies remain off. When the session ends, the full lock is restored and the pre-update backup is kept.

### Security-only preset

- Updates recognised as security updates are marked `[安全]` in the list (for example, Defender security intelligence updates).
- **Security only** checks the currently displayed security updates and clears the other checkboxes; if none are displayed it reports so.
- It only changes checkbox state; it **never installs automatically**. You still click **Install selected**.
- Recognition is heuristic: update category names containing Security / Critical / Definition (and their localized equivalents), or a non-empty MSRC severity, count as security; feature updates are excluded. Always review the checked items.

### Automatic restart after updates

- The selection window has an optional checkbox: “After updates, if a restart is required, restart automatically after 60 seconds (cancel with `shutdown /a`)”. It is off by default.
- An automatic restart is scheduled only when all of these are true:
  - you ticked the option;
  - every selected update installed successfully (partial success or missing results does not count);
  - the result requires a restart; and
  - the update flow has re-locked and confirmed the current state is Locked.
- When scheduled, the result window shows a 60-second countdown message; run `shutdown /a` to cancel.
- This is a GUI-only option; CLI and schedule-triggered updates do not auto-restart.
- It really reboots the computer. Save your work first.

### Update timeout and watchdog

- The default timeout is **30 minutes** for the selection phase and **120 minutes** for the installation phase. On timeout, the SYSTEM task `WinUpdateLock-AutoRelock` re-locks Windows Update. After the first timeout it retries every **5 minutes** for up to **24 hours**; the watchdog is removed after a successful lock, a manual lock, or when the update session is cancelled.
- While the selection window is open it checks update mode every 3 seconds; if the watchdog re-locks, the window closes and reports that the selection timed out and was cancelled.
- The watchdog runs as SYSTEM, so it still fires if the GUI is force-closed or exited from the tray.
- A normal lock rechecks that the final state is Locked before deleting the watchdog. If the operation mutex is held by a stuck job or normal locking fails (including task-disable, ACL or service-start-type failures that leave the system not Locked), autolock switches to **emergency lock**: it locks services, policies and service-key ACLs, verifies all target services' start types/ACLs/stopped state and policies, does not process update tasks, and does not use the shared SYSTEM helper task. If emergency lock fails, the watchdog stays for the next retry.
- A successful emergency lock removes the watchdog. Because it does not process update tasks, the state may still be **Mixed** if some update tasks remain enabled; run Diagnostics and Repair afterwards.
- In v0.12.2 the watchdog points at the protected runtime's `UpdateLock.ps1` (normally under `C:\Program Files\WinUpdateLock`) and retains its own guard/emergency path if package-side deployment is blocked. Deleting the green package or old clone no longer breaks it; moving or deleting the trusted runtime does.
- For testing only, the two default timeouts can be overridden with the `WINUPDATELOCK_UPDATE_TIMEOUT_MINUTES` environment variable.

## Diagnostics, discovery, and repair

- **Entry points:** F6, More... → Diagnostics and Repair..., the Diagnostics and Repair... button in Settings, or `-Action selfcheck` (read-only CLI self-check).
- **Automatic discovery:** scans Windows Update-related services, scheduled tasks and policies. Beyond the built-in targets (wuauserv / UsoSvc / WaaSMedicSvc; UpdateOrchestrator / WindowsUpdate tasks; DisableWindowsUpdateAccess / SetDisableUXWUAccess / NoAutoUpdate policies), extra items are shown in the Diagnostics window and stored in `discovery.json` in the data directory. Extra services/tasks join later state checks, locking and backups; extra policies are shown but never modified automatically.
- **Completeness:** discovery needs administrator rights and must be able to read service registry keys, the Windows Update policy tree, task folders and task XML. A Task Scheduler connection/folder-enumeration failure makes the result incomplete. Only a complete result updates `discovery.json`; an incomplete result reports a warning, keeps the last complete targets alongside the current scan for state/locking/update-mode decisions, and disables automatic repair. If `discovery.json` cannot be saved, automatic repair is also disabled.
- **Diagnostics window:** shows current state, administrator status, backup validity, self-check issues, available repair modes and the diagnosis timestamp, together with discovery results. “Search again and diagnose” re-scans and refreshes.
- **Repair:** enabled only when running as administrator, not in update mode, discovery is complete and saved, and the self-check is unhealthy. After confirmation it repairs and revalidates:
  - current Locked/Mixed with a valid backup → reapply the lock, keeping the existing backup;
  - current Locked/Mixed with a missing/corrupt backup → permanently unlock, then re-lock and create a new backup;
  - current Unlocked → re-lock and create a new backup.
- Repair runs discovery first. “Rebuild” temporarily restores Windows Update availability. If the backup is unusable, unlock restores what it can from `backup.json` and uses built-in defaults for missing items.
- Repair only addresses this tool's lock/backup drift; it does not repair damaged Windows Update components. `-Action selfcheck` is read-only; use the GUI to repair.
- If `backup.json` is missing, corrupt or incomplete, use Diagnostics and Repair → Repair, or permanently unlock and re-lock to establish a trustworthy backup. Re-locking directly does not overwrite an existing backup with a half-locked state.
- Automatic discovery cannot guarantee coverage of every Windows build or third-party update component; unknown items must be handled manually. See Limitations.

## Monthly reminder

- **Entry:** F7, More... → Monthly update reminder, or the monthly-reminder checkbox in Settings.
- **Default:** off. When enabled it creates the Windows task `WinUpdateLock-Reminder`, running as the current user with highest privileges and only while that user is logged on.
- **Schedule:** by default it shows a reminder window on day 1 at 10:00 local time; the day (1–28) and time can be changed in Settings. F7 uses the configured date/time. The reminder displays the current lock self-check and can open the main window.
- It only reminds and self-checks; it never installs updates or changes the lock state automatically.
- Disabling it or uninstalling WinUpdateLock removes the task.
- It runs the protected runtime's reminder script (normally under `C:\Program Files\WinUpdateLock`); deleting the green package/old clone does not break it, but moving/deleting the trusted runtime does.
- The reminder does not run while the user is logged off.

## Settings, theme, and language

Settings can be opened from the **Settings...** button, F8, or More... → Settings.... The Settings window uses a grouped card layout (inspired by Argus). Some early screenshots show the Simplified Chinese UI; the same UI is available in English.

The primary Settings button is **OK** (formerly **Save** / 保存→确定): **OK** saves and closes; **Enter** accepts (activates OK); **Cancel/Esc** cancels other pending changes. Theme and language remain immediate-save controls and keep their existing rules, including the language close-commit behavior below; the label changed, but the behavior is unchanged from v0.12.0.

### Settings storage and saving

- The settings file is `settings.json` in the data directory (default `C:\ProgramData\WinUpdateLock`; can be migrated through Data and History). Fields: `CloseToTray`, `ReminderDay`, `ReminderTime`, `LogDir`, `Theme`, `Language`.
- Saves use field-level merging under a dedicated machine-wide settings write lock: only changed fields are written, so different sessions changing different fields do not overwrite each other. Writes go to a temporary file and are replaced atomically; an unreadable file is preserved as `settings.json.bad` and defaults are used.
- System side effects (login startup, desktop launcher, monthly reminder) are applied only for the controls changed relative to the settings window's open state; reminder actions use the merged, saved date/time. A no-change OK does not write the settings file or replay side effects, and refreshes the in-memory settings from disk. Data-directory migration holds the operation lock then the settings lock, serializing it with settings saves and log-directory changes.
- Theme and language are immediate-save controls; other settings are governed by OK/Cancel. Data and History actions apply immediately, outside OK/Cancel. Settings apply to all users of the machine; login-startup and reminder tasks are per-user; a public-desktop launcher is visible to all users.

### Startup and close-to-tray

- **Start in the tray when signing in to Windows** creates `WinUpdateLock-Startup`, which starts the GUI hidden at logon as the current user with highest privileges. Unticking and saving removes it. It points at the protected runtime, not the package/old clone.
- **Minimize to the tray when closing the main window (instead of exiting)** hides the window on X/Alt+F4; the main window's Exit button and the tray's Exit still fully exit. Off by default. The tray icon is coloured by lock state; double-click restores the window. Repeated GUI launches may prompt UAC before waking the existing instance; there is still only one instance/tray icon.

### Desktop launcher

- Options: **None**, **Current user's desktop**, or **Public desktop** (all users).
- Shortcut name: fresh installs/saves create the ASCII name `WinUpdateLock.lnk`. A legacy `Windows更新开关.lnk` is still detected, retained/recognized and migrated; settings detect either name, and the launcher is considered enabled if either owned shortcut exists. The launcher starts the protected runtime GUI hidden (via PowerShell); the icon is copied into the data directory's `win-updatelock.ico` so custom icons remain reliable. Creating/updating or removing the launcher touches only shortcuts strictly owned by this program, not unrelated files with the same name.
- The launcher starts the protected runtime (normally under `C:\Program Files\WinUpdateLock`); removing the green package/old clone does not break it. Moving or deleting the trusted runtime does. Activating the launcher still requires administrator approval/UAC.
- Existing strictly owned desktop, Start Menu and pinned-taskbar shortcuts that launch WinUpdateLock are migrated to the protected runtime on first run; delete any old shortcut you no longer need after migration. Old v0.11.2 could not create the hardcoded Chinese shortcut name on English Windows; v0.12.1 creates ASCII on fresh installs and handles either name. The English VM launcher test (T146) created/owned `WinUpdateLock.lnk` with the legacy Chinese file absent.

### Theme

- Options: **System / Light / Dark**. Theme clicks apply immediately and are saved automatically; Cancel does not roll them back. The System option reads `HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize\AppsUseLightTheme` and polls for changes.
- The main window, Settings, Data and History, update selection and update notices follow the theme. Title bars follow the theme; the main window's dark brand header intentionally stays dark in both themes. System dialogs (MessageBox, folder pickers) use Windows' own rendering.
- Theme screenshots are included below.

### Language

- Options: **System / 简体中文 / English**. The language applies to the UI, help, logs and command-line output, using the same language resources in `locales\en-US.json`. System uses Simplified Chinese when the system UI language is Chinese, otherwise English. Only these two UI languages are implemented.
- Selecting a language starts a debounce; it saves after about 0.25 seconds without further selection. Closing Settings — OK, Cancel, Esc/X, or jumping to Diagnostics — commits the last pending choice. **Immediately cancelling still commits a pending language change**, so an effective language change still restarts the GUI. There is no rollback of an already-saved language change via Cancel.
- If the effective language changes, the GUI restarts automatically so the new language takes effect. If the selection resolves to the same effective language (for example, Simplified Chinese → System on a Chinese system), only the preference is saved; no restart occurs.
- Before an effective language change, if startup, launcher or reminder settings have unsaved changes, a confirmation appears with **No as the default button**. Choosing No reverts the language choice and keeps the other unsaved changes. Choosing Yes saves only the language and restarts; other unsaved changes are discarded. Theme is already saved immediately and is not counted as an unsaved change.
- If a language change was saved but another system side effect failed, the error message explains that closing Settings will still restart the app to apply the language; Cancel does not roll back the saved language.
- Clicking Diagnostics and Repair... from Settings processes a pending language choice first. If that requires a restart (or a saved language change is pending restart), the Diagnostics window must be reopened after the restart.
- The tooltip and confirmation text reflect these rules. The interface is available in English and Simplified Chinese; see the Chinese README at [README.md](README.md).

### Data and History

**Settings → Data and History...** opens a page whose actions apply immediately (not governed by Settings OK/Cancel):

- **Program data directory:** shows the current path and offers Open / Change... / Restore default. Default is `C:\ProgramData\WinUpdateLock`. The entire data directory — backup, settings, discovery cache, runtime/software-update backups, task temporary files, launcher icon and logs inside the data directory — can be migrated to an empty folder on another local fixed NTFS/ReFS volume. Logs stored separately stay where they are.
- Before migration the target's disk type, path, emptiness and free space are checked; the data is copied and key files/hash/lists are verified before the pointer is written and the old directory is cleaned up. New/custom data directories and the default pointer directory are ACL-hardened to Administrators/SYSTEM write and Users read/execute. The migration target uses the same whitelist as the pointer loader (rejecting system/shared roots and their parents, protected known folders and their subpaths, physical redirects and junction/symlink paths). Migration holds the operation lock then the settings lock, so it serializes with settings saves and log-location changes; it is refused during an update session.
- The pointer is always `C:\ProgramData\WinUpdateLock\data-dir.json` (when a custom directory is active). ProgramData keeps only this small pointer (and possibly data if old-directory cleanup failed). Restore default removes the pointer.
- Desktop launcher icons are refreshed after migration. If icon refresh or old-directory cleanup fails, the old directory is retained and the UI warns, so data/icon loss is avoided.
- Custom data directories require a local fixed disk, an empty target folder, and no reparse points; network/removable/FAT/exFAT drives, system/program directories, shared roots and parents, known Windows folders and their subpaths, and junction/symlink paths are rejected. The target must be available at logon and when tasks run; if it is missing, operations report an error rather than silently using the default. If the directory is lost, restore the disk/folder or delete the pointer to return to default.
- **Log location:** shows the current log directory (`update-lock.log`) and offers Open / Change... / Restore default. Default is the current data directory; a separate directory must be an absolute drive path or UNC path (root-relative paths are rejected). Changing it moves existing logs; if the destination already has a log with the same name, the contents are merged. Restore default moves the log back. `LogDir` is stored in `settings.json`; new CLI/task/background processes follow it. Data migration does not move the protected runtime.
- **Saved history:** shows log size, earliest entry, and INFO/WARN/ERROR usage and proportions. **Clear** deletes only the current log file — not `backup.json`, `settings.json`, the Windows Update lock state or `app-backups`.
- Custom data directories and a custom log location are cleaned by the uninstaller (only `update-lock.log` is removed from a custom log directory; other files there are not deleted).

### Diagnostics entry in Settings

The Diagnostics and Repair... button closes Settings (warning that unsaved changes will be lost), processes any pending language choice first, and opens Diagnostics; if a language restart is required, reopen Diagnostics after the restart.

## CLI reference

Every entry point requires administrator elevation. If the current process is not elevated, the CLI starts an elevated instance and asks for UAC. CLI output uses the configured UI language.

**Use the installed runtime after first run:**

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Program Files\WinUpdateLock\UpdateLock.ps1" -Action lock
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Program Files\WinUpdateLock\UpdateLock.ps1" -Action status
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Program Files\WinUpdateLock\UpdateLock.ps1" -Action update
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Program Files\WinUpdateLock\UpdateLock.ps1" -Action unlock
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Program Files\WinUpdateLock\UpdateLock.ps1" -Action selfcheck
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Program Files\WinUpdateLock\UpdateLock.ps1" -Action checkupdate
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Program Files\WinUpdateLock\UpdateLock.ps1" -Action updateapp
```

The green package's `UpdateLock.ps1` / `UpdateLock.cmd` entry points use the bootstrap path: they request UAC, require the mandatory manifest, stage/verify the protected runtime and migrate tasks/owned shortcuts before handing off. For scripted use after deployment, invoke the installed 64-bit runtime path above. Direct runtime launches do not re-run full package health checks; see the direct-launch caveat.

| `-Action` | Purpose |
|---|---|
| `menu` | Default. Interactive menu (lock, update, permanent unlock, status, help). |
| `lock` | Lock Windows Update; save a backup if no usable one exists. |
| `unlock` | Permanently restore Windows Update from the backup/defaults. |
| `update` | Unlock, query, select updates interactively, install and re-lock. |
| `status` | Print the current lock/update state and target details. |
| `selfcheck` | Read-only lock-state self-check; never repairs. |
| `help` | Print help. |
| `checkupdate` | Check for a newer WinUpdateLock release. |
| `updateapp` | Download and install a WinUpdateLock update. |
| `autolock` | Internal timeout-watchdog action; do not run manually. |

| Flag | Effect |
|---|---|
| `-DryRun` | With `-Action update`: query and list updates only; download/install are skipped, and the lock is restored at the end. |
| `-IncludeFeatureUpdates` | Show Windows feature updates (major upgrades) in the update list; hidden by default. |
| `-NoPause` | Do not wait for Enter after the command; intended for scripts/scheduled use. |

- The `-Action update` GUI and CLI both use a temporary update mode; CLI selection is interactive.
- `-Action selfcheck` is read-only. Use Diagnostics and Repair in the GUI to modify state.
- `-Action autolock` is the scheduled timeout action; its arguments and behavior are internal.
- Uninstall has its own flags; see “Uninstalling”.

## Background jobs, locks, and concurrency

- GUI lock, unlock, Windows Update query/install, software-update check/download, and diagnostic repair run as background jobs. A Cancel button is shown while busy; timeouts request cancellation. Cancellation uses an asynchronous Stop-Job; if a job has not ended after a 20-second grace period, the job-host process started by this GUI is force-stopped.
- Default job timeouts (seconds): lock/unlock/relock 600; Windows Update query 2400; update install 9000; diagnostic repair 1800; software-update check 600; software-update install 1800; recovery lock 600. Test runs can override timeouts and grace periods with `WUL_TEST_JOB_TIMEOUT_SECONDS` and `WUL_TEST_JOB_STOP_GRACE_SECONDS`.
- Cancelled/timed-out lock, unlock, relock, update query, update install and repair jobs start a **recover Windows Update lock** job: if the state is not Locked, it runs a lock. Software-update check/install do not start a recovery lock; a cancelled/timed-out software-update install can leave program files incomplete and should be retried with a complete package/app update.
- **Machine-wide operation mutex:** any operation that changes Windows Update/lock state or shared program data — GUI background jobs, CLI lock/unlock/update/updateapp, uninstall, data-directory migration and log-location changes — takes `Global\WinUpdateLock-Operation-v1`; only one runs at a time. The timeout watchdog first tries the mutex with zero wait; if a stuck operation holds it or normal locking fails, it uses the emergency path (services, policies and service-key ACLs; no update tasks and no shared SYSTEM helper). A GUI job that cannot take the lock writes a busy error back to the UI and does not change the system.
- **Start-UiJob holds the operation lock for every GUI job, including the read-only app-update check.** That check can hold the mutex for up to its 600-second timeout; in a slow or proxy-stalled network it can block lock/unlock/update operations in other sessions. The watchdog's emergency path bypasses the lock.
- GUI runtime files for the current Windows session live under the data directory as `runtime\session-<SessionId>-<SID>\` (`gui-*.json`), isolated per session. Data-directory migration recalculates these paths.
- Runtime deployment/migration uses a separate machine-wide deployment mutex plus the operation lock; an unresolved migration writes `runtime-migration-pending.json` and retries on the next runtime launch. Settings save uses a separate settings write lock and field-level merging; data-directory migration and log-location changes take the operation lock and are refused during an update session. Self-update downloads/extracts in the protected data-directory temp area; operation logs remain shared writes not covered by these locks.

## Software updates

- **GUI:** More... → Check for software updates, or Ctrl+Shift+U. When a newer release is available, a notice shows the target version's release notes (read from `CHANGELOG.md` at the release tag) and lets you choose **Update**, open the download address, copy it, or postpone. Self-update is user-directed, never silent.
- **Release asset preferred:** the updater checks GitHub tags for a newer version and prefers the matching Release asset (`WinUpdateLock-v<version>-portable.zip`; v0.12.2 uses `WinUpdateLock-v0.12.2-portable.zip`). If a `.zip.sha256` sidecar is published, it downloads and verifies that SHA-256; if the sidecar is absent, the manifest remains mandatory. The ZIP is downloaded and extracted inside a protected data-directory temp folder (`app-update-temp`), not `%TEMP%`, with file-count, size, path-traversal and reparse checks. The candidate package's version must match the tag and its mandatory `release-manifest.json` must validate against the target version.
- **Installation and reopen:** the updater backs up the current runtime under `app-backups`, copies the validated payload, removes unlisted old `.ps1`/`.cmd` files when updating the runtime, reapplies the runtime ACL, verifies runtime health (manifest, required files, owner/ACL), and rolls back on failure. It requires you to exit and reopen the app; ProgramData data (settings, backup, logs, custom data directory) is preserved, and persistent tasks/owned shortcuts continue to target the runtime.
- **Tag archive fallback:** if no Release asset exists for the newer tag, the updater downloads the tag source archive instead. That fallback still requires the archive to contain a valid mandatory `release-manifest.json`; without it, the update fails. The optional `.sha256` sidecar exists only for the Release asset path.
- **CLI:** `-Action checkupdate` checks only; `-Action updateapp` downloads and installs. New release notes are printed; on failure, the manual Releases address is printed.
- **Manual upgrade:** download a newer green package from Releases and run its entry point. It validates/stages the protected runtime, backs up the previous runtime under `app-backups`, migrates persistent tasks/owned shortcuts, and preserves data. The green package is the authoritative manual upgrade/recovery path.
- **From v0.11.x:** the old v0.11.x updater is tag-based and may see the v0.12.2 tag, installing the v0.12.2 source archive into the old clone; on restart, the new bootstrap stages the protected runtime and migrates tasks/shortcuts. That live tag-updater path was not tested and is not signature-verified. Run the v0.12.1 green package manually for a controlled migration; this manual path was exercised from v0.11.2 to v0.12.1 in the real VM. Keep data and the old clone until migration succeeds; after success the old clone can be removed.
- **Before an in-app update:** finish or cancel any active Windows Update session and close other WinUpdateLock instances/background jobs. The app cannot install software updates during a Windows Update session, and runtime deployment refuses while another WinUpdateLock process or an update session is active. Exit and reopen the app after the update completes.
- **Network and fallback:** GitHub access is required. If checking or installing fails, the app shows an error and the Releases address so you can update manually. Release notes may be unavailable if the tag/changelog cannot be read; the manual download link still works. If a Release asset is absent, the tag-archive fallback still requires a valid manifest.
- **Signature limitation:** v0.12.2 is unsigned; self-update does not verify a publisher signature, and the optional `.sha256` sidecar plus mandatory manifest check content integrity, not publisher identity. Code signing and signed self-update verification remain future work. Download only from the official Releases page. Self-update network download/restart was not exercised in the VM; the 0.12.0→0.12.1 path was tested only in isolation.

## Data, files, backups, and logs

### Locations

| Location | Contents |
|---|---|
| Green package (wherever extracted) | `WinUpdateLock-v0.12.2-portable.zip`: bootstrap/installer files with mandatory `release-manifest.json`; not used by persistent tasks or the launcher; can be moved/deleted after deployment |
| Trusted Program Files runtime (normally `C:\Program Files\WinUpdateLock`) | Protected runtime: GUI, CLI, core, localization, runtime/reminder scripts and their source payload, manifest, documentation, assets and locales; used by all normal operations, persistent tasks and launchers. The runtime root is resolved from the trusted Program Files known folder/registry and requires 64-bit Windows/PowerShell. |
| `C:\ProgramData\WinUpdateLock` | Default data directory: settings, backup, logs, discovery cache, runtime/software-update backups, protected self-update temp, migration-pending marker, task/GUI temporary files, helper copy and launcher icon |
| `C:\ProgramData\WinUpdateLock\data-dir.json` | Pointer to the custom data directory when the data directory has been migrated; remains in ProgramData |
| Owned launcher shortcuts | Strictly owned desktop, Start Menu and pinned-taskbar shortcuts that launch WinUpdateLock's GUI (fresh installs use `WinUpdateLock.lnk`; legacy `Windows更新开关.lnk` is recognized); start the protected runtime GUI |
| Task Scheduler | Persistent `WinUpdateLock-AutoRelock`, optional `WinUpdateLock-Reminder` and `WinUpdateLock-Startup` point at the protected runtime. `WinUpdateLock-SystemTaskAction` is a transient SYSTEM helper whose action runs an ACL-hardened `SystemTaskAction.ps1` copy in the data directory, not from Program Files. |

### Program files (protected runtime / package)

The runtime/package payload includes: `0-先看我.txt`, `1-一键安装并启动.cmd` (wrapper calling `UpdateLock.GUI.cmd`), `UpdateLock.Core.ps1`, `UpdateLock.GUI.ps1`, `UpdateLock.GUI.cmd`, `UpdateLock.ps1`, `UpdateLock.cmd`, `UpdateLock.Runtime.ps1`, `UpdateLock.Localization.ps1`, `UpdateLock.Reminder.ps1`, `SystemTaskAction.ps1`, `Uninstall.ps1`, `Uninstall.cmd`, `locales\en-US.json` (855 English resource strings), `assets\win-updatelock.ico` and preview image, `README.md`, `README.en.md`, `CHANGELOG.md`, `LICENSE`, `docs\TESTING.md`, `docs\RELEASE_NOTES_v0.12.0.md`, `docs\RELEASE_NOTES_v0.12.1.md`, `docs\RELEASE_NOTES_v0.12.2.md`, the VM acceptance record/logs under `docs\vm-acceptance\` and the UI/VM screenshots, and the mandatory `release-manifest.json`. `UpdateLock.Runtime.ps1` is the deployment/migration helper required in the runtime; `SystemTaskAction.ps1` in the runtime is the source for the ephemeral helper copy that actually runs from the ACL-hardened data directory. The package's entry points bootstrap the protected runtime; the runtime executes day-to-day operations. The package and runtime program files must stay together in their own directory structure.

**Release tooling and manifest regeneration:** the repository's release builder/verifier is `tools\build-green-release.ps1`. It generates/refreshes `release-manifest.json` (canonical LF-normalized hashes for `.ps1`, `.cmd`, `.json`, `.md` and `.txt`; raw hashes for binary files), builds `WinUpdateLock-v<version>-portable.zip` plus its `.sha256` sidecar, and verifies archive entries, required files, hashes and allowed paths. It is repository build tooling and is **not** included in the green package. Every shipped payload file must match the manifest; editing any packaged file (including this README) requires regenerating the manifest and archive or deployment/self-update will reject the mismatch. Do not edit files inside an extracted package or installed runtime.

### Data files

- `backup.json` — original state for unlock/recovery. A new baseline is created only when re-locking from an unlocked state; update-mode and mixed-state relocks keep the existing backup.
- `settings.json` — user settings (unreadable files are preserved as `settings.json.bad`).
- `update-lock.log` — operation log in the data directory or a custom `LogDir`.
- `discovery.json` — discovery cache; updated only for complete results.
- `runtime\session-<SessionId>-<SID>\gui-*.json` — per-Windows-session GUI job state/selection/query/update files; recreated/cleared before operations and moved with the data directory.
- `app-backups\` — backups of replaced program files/runtime created during runtime deployment and self-update.
- `app-update-temp\` — protected self-update download/extraction temp root; each update uses a GUID subfolder and cleans it up afterwards.
- `runtime-migration-pending.json` — marker written when task/shortcut migration fails; retried on the next runtime launch.
- `data-dir.json` (only when custom) — absolute custom data-directory pointer in `C:\ProgramData\WinUpdateLock`.
- `update-mode.json` — update-session marker (in the data directory) used to distinguish an intentional update window.
- `SystemTaskAction.ps1` — ACL-hardened copy of the ephemeral SYSTEM helper; the helper task runs this data-directory copy (not the Program Files copy) and request/result files live here; refreshed before use.
- `task-request.json` / `task-result.json` — temporary task-helper request/result files for the data-directory SYSTEM helper.

**Data-directory ACL and trust:** when running as administrator, the default, default-pointer and custom data directories are tightened to Administrators/SYSTEM write and Users read/execute. Administrator-side data operations trust only Administrators/SYSTEM-owned data directories, pointers and key data files; untrusted owners are refused. Standard-user-created data directories, pointer files or backups are treated as untrusted in an elevated context. See the Limitations section for custom data directory rules.

- The tool does not install a Windows service or registry auto-start entry; optional login-startup/reminder tasks use Task Scheduler.
- Do not store unrelated files in the data directory: uninstall removes it, and custom data directory migration moves the whole directory.
- The green package and old clones are not data directories; deleting/moving them after deployment does not move or delete ProgramData data.

## Screenshots

The UI screenshots below show the Simplified Chinese interface; English is available via Settings → Language. Some older screenshots predate the Save→OK/确定 rename and may still show the previous Save label; the current primary button is **OK** (确定). The real VM acceptance section below shows the English UI with OK and the clean first-run/migration notices.

![WinUpdateLock main window, dark theme](docs/screenshot-gui-dark.png)

*Main window — dark theme.*

![Update selection window: show feature updates, security only, automatic restart after updates](docs/screenshot-update-selection.png)

*Update selection — feature-update toggle, security-only preset and optional automatic restart.*

![Diagnostics and Repair window](docs/screenshot-diagnostics.png)

*Diagnostics and Repair — discovery results, self-check issues, backup status and repair options.*

![Settings window](docs/screenshot-settings.png)

*Settings — language, theme, startup/background, desktop launcher and monthly reminder. Older screenshots may show the previous Save label.*

![Settings window, dark theme](docs/screenshot-settings-dark.png)

*Settings — dark theme.*

![Data and History window](docs/screenshot-data-history.png)

*Data and History — data directory, log location, storage statistics and clear-log action.*

## Real Windows 11 VM acceptance (v0.12.2 and v0.12.1)

### v0.12.2 first-run onboarding and friendly entry

v0.12.2 was exercised in the same style of real administrator VM (VMware Workstation 17.6.3; Windows 11 Pro 26H2 build 26300.9457, en-US; BIOS/MBR; Windows installed on D:; UAC at defaults EnableLUA=1, ConsentPromptBehaviorAdmin=5, PromptOnSecureDesktop=1). The friendly entry `1-一键安装并启动.cmd` was launched from the extracted package on en-US; the real UAC prompt was approved via host keyboard automation (not bypassed), and the onboarding/summary/skip dialogs were clicked via high-integrity VM UI automation. T150-T152 used a healthy 47-file intermediate build; T154/T155 used the final 63-file build (SHA-256 E712816FBC91FFFEC51595A548A59EA045C5FD406C42A17875875B64E59465AB), including a guest-Enter keyboard acceptance. The release build (77 payload files + manifest = 78 archive entries, 8,602,845 bytes, SHA-256 D66AE484D1AB560E12DD12AC007247187E00E46C832B3A1202B150F4754967A7; Release id 506421574; tag v0.12.2 annotated 9baf8d9 -> commit 7cab4a7) adds docs/screenshots/acceptance logs; recorded in T153.

- **T150 default onboarding:** friendly entry → UAC → deploy; the first-run setup dialog appeared with all three defaults checked (Lock Windows Update now, Create a desktop shortcut for the current user, Start in the tray when signing in to Windows); **Get started** was clicked. Completion summary showed Windows Update: locked, Desktop shortcut: created, Start at sign-in: enabled. State: overallState=Locked, backup.json present, desktop `WinUpdateLock.lnk` created pointing at `D:\Program Files\WinUpdateLock`, `WinUpdateLock-Startup` present, health Healthy=True v0.12.2, settingsExists=False; uninstall removed tasks/shortcut/data/runtime and kept the package. (The setup/done screenshots in docs are from the final 63-file build T155.)
- **T151 skip setup:** fresh first install; all three defaults were checked; **Skip setup** was clicked; info message “First-run setup was skipped. Click 'Lock Update' on the main window; you can enable the desktop shortcut and start at sign-in in Settings...” appeared. State: overallState=Unlocked, no backup, no shortcut, Startup MISSING, settingsExists=False; uninstall was clean; T154 confirms a skipped install is not offered onboarding again on a later upgrade.
- **T152 old v0.11.2 upgrade regression:** old v0.11.2 tasks, old-style ASCII shortcut and ProgramData marker were created, then the new package was run via the friendly entry with real UAC. Only the normal migration notice appeared (no onboarding); AutoRelock/Reminder/Startup migrated to trusted absolute PowerShell/runtime paths/WorkingDirectory with triggers/principals preserved, the old shortcut was rewritten, and the old marker was preserved; overallState=Unlocked, no backup; uninstall cleaned tasks/shortcut/data/runtime.
- **T154 upgrade/skip gating (final build):** after a review found onboarding could reappear on existing unconfigured/skipped installs, the gate now also requires that no protected runtime and no data directory/pointer existed before deployment. Real VM: v0.12.1 clean install left unconfigured → v0.12.2 package showed only the normal deployment notice, no onboarding; marker-only old data (no runtime) → v0.12.2 package showed only the normal notice, marker preserved; both states Unlocked with no backup/Startup/shortcut. Evidence: `v0122-v0121-unconfigured.txt`, `v0122-upgrade-unconfigured-verified.txt`, `v0122-marker2-verified.txt`, `v0122-upgrade-unconfigured.png`, `v0122-marker-only.png`.
- **T155 final-build keyboard path (final build):** clean first install; real UAC; onboarding initial focus on Get started; guest Enter (no mouse click) started the defaults; summary Enter accepted OK. State: 63-file manifest v0.12.2, health Healthy=True, overallState=Locked, backup present, desktop shortcut and Startup task targeting `D:\Program Files\WinUpdateLock`; uninstall clean. Evidence: `v0122-final-enter-test.log`, `v0122-final-verified2.txt`, `v0122-final-uninstall.log`; screenshots `screenshot-vm-firstrun-setup.png` / `screenshot-vm-firstrun-done.png`.
- **T149 isolated action helper:** Invoke-UpdateFirstRunActions stub tests passed for all-success, per-action errors (each error recorded), and no-actions-selected (no actions called, state query still run). No real system changes.
- **T153 final build/release verification:** complete. Final build 77 payload files + manifest = 78 archive entries (8,602,845 bytes, SHA-256 D66AE484D1AB560E12DD12AC007247187E00E46C832B3A1202B150F4754967A7); GitHub Release id 506421574; tag v0.12.2 (annotated 9baf8d9 -> commit 7cab4a7); assets and .sha256 uploaded and re-downloaded/re-hashed; topics retained. T154/T155 used the 63-file build E712816F…; the release build adds docs/screenshots/acceptance logs, with identical runtime code.
- **UI automation caveat:** UAC was approved via host keyboard automation and onboarding dialogs were clicked via VM UI automation, not manual clicks; this is test automation, not a product bypass. The VM UI language was en-US; onboarding/summary/skip screenshots are English. 855/855 English resources were covered; Chinese strings were reviewed via resource coverage, not by real clicks in a Chinese-locale VM.
- **Test-harness incident:** duplicate +10-minute scheduled test triggers caused a concurrent-first-run error (PID 3540); resetting the snapshot and keeping a single first-run trigger made T152 pass. This was test-script duplication, not a product defect; the product rejects concurrent first-run by design with a clear message.

![First-run setup dialog with default options](docs/screenshot-vm-firstrun-setup.png)

*First-run setup on the en-US VM: Lock Windows Update now, Create a desktop shortcut for the current user, and Start in the tray when signing in to Windows are checked by default; Get started / Skip setup.*

![First-run setup completion summary](docs/screenshot-vm-firstrun-done.png)

*Completion summary: Windows Update locked, desktop shortcut created, start at sign-in enabled; options can be changed later in Settings.*

![First-run setup skip info](docs/screenshot-vm-firstrun-skip.png)

*Skip setup: nothing applied; info points to the main-window Lock update button and Settings (state remains Unlocked).*

![Old v0.11.2 upgrade notice](docs/screenshot-vm-upgrade-v0122.png)

*Old v0.11.2 upgrade regression: normal migration notice only, no onboarding; tasks and shortcut migrated to the protected runtime.*

### v0.12.1 first-run, migration, uninstall and shortcut checks

v0.12.1 was exercised in a real administrator Windows 11 VM: VMware Workstation 17.6.3, Windows 11 Pro 26H2 (build 26300.9457, en-US), BIOS/MBR, Windows installed on D:, UAC at its defaults (EnableLUA=1, ConsentPromptBehaviorAdmin=5, PromptOnSecureDesktop=1), and 4 vCPU/4 GB. UAC prompts were approved by the user in the VMware console, not bypassed. Because Windows was on D:, the real Program Files resolution produced `D:\Program Files\WinUpdateLock` and data at `D:\ProgramData\WinUpdateLock`.

- **Clean first-run (T143):** a Medium-integrity process launched `UpdateLock.GUI.cmd` and triggered the real UAC prompt; after user approval, the High-integrity bootstrap deployed to `D:\Program Files\WinUpdateLock`. Result: owner Administrators; ACL SYSTEM/Administrators FullControl, Users ReadAndExecute; reparse=False; manifest 27 files v0.12.1; Healthy=True and ManifestValid=True; deployment notice shown; runtime GUI and Settings (with OK) observed; data directory present.
- **Clean uninstall from the package (T144):** exit 0; the Windows Update restore path ran (no backup was present, so defaults were restored); runtime and data removed; no failures; the green package was retained.
- **Old v0.11.2 migration (T145):** old v0.11.2 created AutoRelock/Reminder/Startup tasks, a data marker and an old-style shortcut. Because old v0.11.2 cannot save its hardcoded Chinese shortcut name on English Windows, the test used an equivalent ASCII `WinUpdateLock.lnk`; the new package migrated all three tasks to trusted absolute PowerShell plus runtime paths and WorkingDirectory while preserving triggers and principals, rewrote the shortcut to the runtime, and preserved the ProgramData marker; the old clone remained but was no longer referenced. The migration notice is shown below.
- **English-Windows shortcut fix (T146):** v0.12.1 fresh installs/saves create ASCII `WinUpdateLock.lnk`; legacy `Windows更新开关.lnk` is still detected/migrated, and settings/uninstall handle both names. On the English VM, the runtime launcher test removed and recreated an existing migrated ASCII shortcut (not a from-no-shortcut fresh state) and confirmed the ASCII shortcut was owned and the legacy Chinese file was absent; fresh-install creation with no pre-existing shortcut was not separately VM-tested. Old v0.11.2 itself still cannot create its Chinese-named shortcut on English Windows (old-version limitation).
- **Runtime self-uninstall (T147):** uninstall from the runtime exited 0; Reminder/Startup tasks were removed, AutoRelock canceled, the shortcut and data removed, and the runtime deleted after exit via inline EncodedCommand; the green package remained.
- **Settings OK (T142, isolated GUI):** zh-CN shows 确定 and en-US shows OK; clicking OK saves CloseToTray and closes; Enter=AcceptButton and Esc=Cancel mappings are covered; theme/language immediate-save behavior is unchanged. The VM Settings screenshot confirms OK in the real runtime UI.

![Real UAC prompt during clean first-run](docs/screenshot-vm-uac.png)

*Real UAC prompt during clean first-run from a Medium-integrity process: Windows PowerShell, Verified publisher: Microsoft Windows; the user clicked Yes.*

![Deployment success notice on the VM](docs/screenshot-vm-deploy-notice.png)

*Deployment success notice: protected runtime deployed to D:\Program Files\WinUpdateLock; the package may now be moved or deleted.*

![Settings window on the VM showing OK](docs/screenshot-vm-settings-ok.png)

*Runtime Settings on the English Windows VM with the renamed OK button (v0.12.1).*

![Migration notice on the VM](docs/screenshot-vm-migration-notice.png)

*Old v0.11.2 migration notice: runtime deployed and old scheduled tasks and desktop shortcuts migrated to the protected runtime.*

#### VM evidence

- Full VM record and environment: [docs/vm-acceptance/README.md](docs/vm-acceptance/README.md); test matrix: [docs/TESTING.md](docs/TESTING.md) (T142-T155). The VM record, logs and screenshots are included in the green package payload under `docs\vm-acceptance\` and `docs\screenshot-vm-*.png`.
- v0.12.2 logs: [v0122-run2-verified.txt](docs/vm-acceptance/v0122-run2-verified.txt), [v0122-run2-ui-auto.log](docs/vm-acceptance/v0122-run2-ui-auto.log), [v0122-run2-uninstall.log](docs/vm-acceptance/v0122-run2-uninstall.log), [v0122-firstrun.log](docs/vm-acceptance/v0122-firstrun.log), [v0122-skip-verified.txt](docs/vm-acceptance/v0122-skip-verified.txt), [v0122-ui-skip.log](docs/vm-acceptance/v0122-ui-skip.log), [v0122-old2-state.txt](docs/vm-acceptance/v0122-old2-state.txt), [v0122-old2-verified.txt](docs/vm-acceptance/v0122-old2-verified.txt), [v0122-old2-firstrun.log](docs/vm-acceptance/v0122-old2-firstrun.log), [v0122-old2-uninstall.log](docs/vm-acceptance/v0122-old2-uninstall.log).
- v0.12.1 logs: [clean-verified.txt](docs/vm-acceptance/clean-verified.txt), [old-state2.txt](docs/vm-acceptance/old-state2.txt), [old-verified.txt](docs/vm-acceptance/old-verified.txt), [launcher-test.log](docs/vm-acceptance/launcher-test.log), [uninstall-clean.log](docs/vm-acceptance/uninstall-clean.log), [uninstall-runtime.log](docs/vm-acceptance/uninstall-runtime.log), [firstrun-clean.log](docs/vm-acceptance/firstrun-clean.log), [firstrun-old.log](docs/vm-acceptance/firstrun-old.log), [uac-test.log](docs/vm-acceptance/uac-test.log), [uac-elevated.txt](docs/vm-acceptance/uac-elevated.txt).
- The v0.12.1 VM acceptance used a v0.12.1 intermediate build; T148 final build/release verification for v0.12.1 is complete (45 payload files + manifest = 46 archive entries, 2,979,925-byte ZIP, SHA-256 3A45E9594498DC29A2DD550FA4BECC6322BA477F3A0E165981109BFEA9396622; GitHub Release id 506379723; tag v0.12.1 -> commit b3baf04). The v0.12.2 VM acceptance used a 47-file-manifest intermediate build; T153 final build/release verification is complete (77 payload + manifest = 78 entries, 8,602,845 bytes, SHA-256 D66AE484D1AB560E12DD12AC007247187E00E46C832B3A1202B150F4754967A7; Release id 506421574; tag v0.12.2 -> 7cab4a7).
- Not exercised in these VMs: Windows Update lock/update/install flows (uninstall used the no-backup/defaults restore path), Startup/Reminder execution after migration, live old v0.11.x tag updater, self-update network download/restart, standard-user UAC/multi-user, Chinese-locale legacy Chinese shortcut creation/migration, multi-monitor/DPI and code signing. See Validation status.

## Limitations and validation status

### Signing, first-run trust, and self-update

- **Unsigned release; code signing deferred.** The build environment has no usable code-signing certificate/tool, so v0.12.2 is not signed. Windows may show an unknown publisher or SmartScreen warning; SmartScreen/antivirus guidance is in the quick start. The real VM acceptance was performed with this unsigned build. Code signing remains future work.
- **Self-update signatures are not verified; hashes are integrity only.** The built-in updater does not verify a publisher signature. On the preferred path it verifies the optional Release `.zip.sha256` sidecar and always validates the mandatory `release-manifest.json` against the target version; the tag-archive fallback still requires a valid manifest. None of these proves who built the package. Only use the official Releases page. If you are still on v0.11.x, its old tag updater may install the newer v0.12.x tag archive into the old clone before the new bootstrap migrates; that live old-tag path was not tested, while the manual v0.11.2→v0.12.2 green-package migration was tested in the VM. Running the official green package manually is the recommended controlled path.
- **Self-update is not an atomic runtime swap.** The updater replaces runtime files inside the running GUI process and then requires exit/reopen. Cancellation, timeout or failure can leave an incomplete runtime; the updater attempts rollback from `app-backups`, and you can rerun the official green package to repair. Real network download/restart and the tag-archive fallback were not exercised in the VM; the 0.12.0→0.12.1 Release-asset path was tested only in isolation.
- **First-run package trust is critical.** The first-run bootstrap requests elevation and installs code into trusted Program Files, then re-points persistent tasks. The real VM clean first-run verified the admin UAC/Program Files/ACL path, but the package remains unsigned and a modified or re-uploaded ZIP would receive the same privileges. The mandatory manifest and canonical SHA-256 checks detect corruption/mismatch and enforce listed files/no unlisted scripts, but they are not a publisher signature. Use only the official Releases green ZIP; do not use mirrors, chat attachments, or repackaged copies. Standard-user UAC credential entry and multi-user scope were not tested.
- **The package is a bootstrap/installer.** After deployment it can be moved or deleted; persistent tasks and owned shortcuts point at the protected runtime. A retained package copy is still a potential elevated installer; keep it in a trusted place or delete it. The package folder is never auto-deleted by the uninstaller.
- **Local administrators are trusted.** Program Files and ProgramData ACLs protect against standard-user tampering; a compromised administrator or SYSTEM account can modify the runtime, data or scheduled tasks. This tool is not an anti-malware boundary.
- **Trusted runtime root and 64-bit requirement.** The runtime root is resolved from the trusted Windows Program Files known folder/registry, not environment variables, and is not portable to another folder. It requires 64-bit Windows and 64-bit Windows PowerShell 5.1; 32-bit PowerShell is unsupported. Data can be custom, but runtime files cannot. The target must be empty or an existing WinUpdateLock runtime; unrelated non-empty content stops deployment. Manually deleting/corrupting the runtime breaks tasks/launchers; reinstall from the official green package. The package/old clone can be deleted only after successful deployment/migration. The VM validated non-C: resolution: Windows on D: produced `D:\Program Files\WinUpdateLock` and `D:\ProgramData\WinUpdateLock`. Other editions/locales and BIOS/MBR vs UEFI environments were not validated; the VM itself used BIOS/MBR.

- **Elevation-chain environment hardening.** UpdateLock.Core.ps1 sanitizes PSModulePath to system-only module folders before any module auto-load or self-elevation; the .cmd launchers also reset PSModulePath before starting PowerShell. PowerShell, schtasks, cmd, shutdown and explorer paths come from Environment.SystemDirectory or known folders instead of the user-overridable SystemRoot/ProgramFiles variables. This blocks same-user module-directory hijacking of elevated migration (docs/TESTING.md T141). Residual: a same-user medium-integrity process that persistently tampers with other user environment variables (for example the initial .cmd %SystemRoot% or a ProgramData override; ProgramData still passes owner/ACL/path checks) remains inside the UAC same-user trust boundary; the unsigned first-run package still requires trusting its source. Prefer double-clicking the .cmd launchers rather than running them directly as administrator, so Core sanitizes the environment and requests elevation through the trusted system path.

### Administrator, UAC, and account scope

- **Administrator rights/UAC are required** for first-run deployment, the GUI, normal CLI operations, task/shortcut changes and uninstall. Run from 64-bit Windows PowerShell 5.1. The v0.12.2 VM acceptance used an Administrator account; UAC prompts were approved via host keyboard automation (not bypassed), and onboarding/summary/skip dialogs were clicked via high-integrity VM UI automation. A standard user must provide administrator credentials at UAC; that flow and multi-admin/multi-user scope were not tested. If you enter a different administrator account, current-user login-startup/reminder tasks and current-user desktop shortcuts may bind to that elevated account rather than the standard user.
- UAC prompts may still appear when launching the GUI repeatedly before waking an existing instance. If UAC is disabled, processes run elevated directly. Public-desktop launchers are visible to all users; all desktop launcher launches still need administrator approval.
- Settings apply to all users of the machine; login-startup and reminder tasks apply only to the user who enabled them; public desktop launchers apply to all users.
- Existing persistent product `WinUpdateLock-*` tasks and strictly owned desktop/Start Menu/pinned-taskbar shortcuts are migrated with verification guards on first run; unowned custom shortcuts/tasks are left alone. The transient SYSTEM helper task runs from an ACL-hardened data-directory copy, not Program Files, and is not a persistent migrated task; migration does not proactively rewrite an old helper task, and uninstall removes the `WinUpdateLock-SystemTaskAction` task. A pending marker retries migration; keep the old clone until migration succeeds.
- **Standard-user package path and multi-user scope (not VM-tested):** if you place the green package inside a standard user's profile, an administrator account may not be able to read it; put it in a location readable by the elevated account. Task names are machine-wide; current-user Startup/Reminder tasks and current-user/public shortcuts can be overwritten by another user/admin. The design targets a single administrator owner/single-user setup. Standard-user credential entry and multi-user/multi-admin scenarios were not exercised in the VM; UAC prompts were approved via host keyboard automation and onboarding via VM UI automation, not manual/product-bypass actions.
- **Old-client security window:** tasks/launchers that pointed at a user-writable v0.11.x clone before migration were a pre-existing exposure that the new version cannot retroactively eliminate. After upgrading, verify tasks/shortcuts point into trusted Program Files and avoid running old clones from untrusted folders. The manual v0.11.2→v0.12.1 migration was tested in the VM; the live old tag-updater path and old v0.11.x uninstaller were not. Old v0.11.2 cannot save its hardcoded Chinese shortcut name on English Windows; v0.12.1 fixes fresh ASCII creation and still recognizes/migrates legacy names.
- **Migration concurrency:** Startup and Reminder tasks do not take the operation lock, so a very short replacement race remains while deployment holds the deployment mutex; migration verification and the pending marker reduce impact, and unresolved errors block launch. Avoid editing or running tasks during deployment.
- **Onboarding limitations:** onboarding appears only on a genuinely new first install (no prior runtime and no prior data directory/pointer before deployment; no migrated tasks/shortcuts, no backup/settings/Startup/launcher, no errors/warnings); it does not reappear for old v0.11.2 with data, v0.12.1-unconfigured upgrades, or skipped installs (T152/T154; gating fixed after review). Skip setup applies nothing and leaves Windows Update Unlocked; the user must lock manually or use Settings. Onboarding options are all changeable later in Settings. Onboarding was exercised only in an en-US VM via high-integrity UI automation; Chinese-locale real click-through was not tested (resource coverage only). Two of the three defaults (lock, desktop shortcut, startup) are verified in T150; the skip path in T151.
- **VM acceptance and remaining UAC gaps:** a real admin Windows 11 VM completed clean first-run onboarding default/skip, keyboard acceptance, old v0.11.2 migration, upgrade gating, clean package uninstall, runtime self-uninstall and friendly-entry checks (T143-T155); results are in the VM acceptance section and Validation status. Not tested: standard-user UAC credential entry, multi-admin/multi-user, Chinese-locale onboarding clicks, code signing, live old tag-updater, live self-update network, and the other gaps listed under Validation status.

### Watchdog, emergency lock, and GUI jobs

- **Emergency lock skips Windows Update tasks.** When autolock cannot acquire the operation mutex or normal locking fails, emergency lock locks services, policies and service-key ACLs and validates all target services' start types, ACLs, stopped state and policies; it does not disable update tasks and does not use the shared SYSTEM helper. If update tasks remain enabled, the state can be **Mixed**; run Diagnostics and Repair afterwards. A successful emergency lock removes the watchdog; a failed one keeps it for retry.
- The AutoRelock watchdog, monthly reminder and login-startup tasks, plus strictly owned launcher shortcuts, point at the trusted runtime root (normally `C:\Program Files\WinUpdateLock`). The temporary SYSTEM helper task runs an ACL-hardened `SystemTaskAction.ps1` copy in the data directory, not from Program Files, and is not a persistent task. Removing the green package/old clone does not break persistent components; moving/deleting the protected runtime does.
- **Autolock and migration guards:** the autolock entry has a guard that runs a healthy installed runtime directly before attempting package deployment, and falls back to emergency lock if deployment is blocked/fails. Task migration verifies interpreter, runtime path and working directory; shortcut migration requires strict ownership and verifies the updated target; triggers/principals are retained. Failed owned tasks/shortcuts may be removed and reported, and a pending marker retries migration on the next runtime launch while GUI/CLI launch stops on unresolved errors. The old helper is not a persistent migrated task.
- **Direct runtime launch health caveat:** launching the installed runtime directly (GUI, CLI, desktop launcher, startup task) does not rerun package deployment or full manifest/ACL health verification on every start; it only processes a pending migration marker. Runtime health is checked during deployment/self-update and by autolock's healthy-runtime fast path. If runtime files are corrupted or modified after deployment, reinstall from the official green package; do not hand-edit Program Files.
- **Start-UiJob holds the machine-wide operation lock for every GUI background job, including the read-only software-update check (appcheck).** A slow update check can hold the mutex up to its 600-second timeout and block lock/unlock/update operations in other sessions. The autolock emergency path is designed to bypass this. Other jobs' default timeouts are listed under Background jobs.
- Cancelling/timing out a background job cannot interrupt an already-blocked Windows Update COM call immediately; the app stops the job asynchronously and force-stops the job host after a 20-second grace period. A started Windows Update installation may partially complete; recovery re-locks but is not a rollback. A cancelled/timed-out software-update install may leave program files incomplete; retry with a complete app update/package.
- An update selection/install window is a temporary unlock. If the GUI is force-killed or exited from the tray, the watchdog re-locks after the timeout and retries every 5 minutes up to 24 hours; the selection window closes when it detects the lock. If the GUI is alive, finish or cancel the update to restore the lock immediately.
- Task enumeration in a non-administrator context cannot reliably distinguish “the update-task folder does not exist” from “the folder exists but the current account cannot see it”; production administrator environments should re-check task visibility. The app treats incomplete enumeration as a failure/stop condition for critical operations.

### Data directory, migration, and uninstall

- **`-DataPath` is an isolated-test-only parameter with an elevated owner requirement.** It must point to an existing, trusted local directory under `%TEMP%` and satisfy the same path whitelist as `data-dir.json`. Under real UAC/elevation, the target must be owned by Administrators/SYSTEM; a folder created by a standard user under `%TEMP%` is rejected by the owner check. Normal uninstall never uses `-DataPath`; `-SkipWindowsUpdateRestore` is test/maintenance only.
- **Custom data-directory rules:** the target must be an empty folder on a local fixed NTFS/ReFS disk. Network/removable/FAT/exFAT drives, system/program directories, system/shared-data roots and their parents, protected known folders (Common Start Menu, Templates, Public Documents/Pictures/Music/Videos, Users\Default, etc.) and their subpaths, reparse-point paths and data trees containing reparse points are rejected. Custom data directories and the default pointer directory are ACL-hardened; admin data operations trust only Administrators/SYSTEM-owned data/pointers/backups/settings/caches/markers. The target must be available at logon and while tasks run; if it is unavailable, operations report an error instead of silently using the default. To recover, restore the disk/folder or remove the pointer.
- **Log location:** `LogDir` must be a drive-absolute path or UNC path; root-relative paths are rejected. Uninstall deletes only `update-lock.log` from a custom log location, not other files there.
- **Uninstall can fail closed.** If restore verification fails (for example, a backup-enabled task remains disabled, a service/ACL/policy remains locked, enumeration is incomplete, or no usable task backup exists while tasks are disabled), uninstall keeps the protected runtime and data and exits non-zero. Task/shortcut cleanup failures also block runtime and data deletion; an unsafe runtime root does the same. Fix the reported issues and retry. `-KeepData` / `-KeepFiles` / `-SkipWindowsUpdateRestore` are maintenance/testing options; do not skip restore on a normal uninstall if you want Windows Update functional.
- **Runtime removal is runtime-aware.** Run from the green package (outside the runtime), uninstall deletes the runtime directly after stopping and verifies it is gone. Run from inside the runtime, it schedules an inline PowerShell `-EncodedCommand` cleanup after exit; no cleanup `.ps1` is written to `%TEMP%`. Direct runtime deletion can fail after data deletion; such a failure is reported and exits non-zero. The package directory is never auto-deleted.
- **Pinned/Start Menu shortcuts use strict ownership.** Uninstall scans desktop, public desktop, Start Menu/Common Programs and the pinned-taskbar folder; it removes only shortcuts that launch `UpdateLock.GUI` and match a product name/description/icon. Unrelated pinned or Start Menu shortcuts are left alone. The VM acceptance removed a real desktop shortcut (T144/T147); Start Menu/pinned-taskbar removal itself was covered by isolated ownership tests, not real pinned items. The T146 launcher test recreated an existing migrated ASCII shortcut; v0.12.2 T150 separately verified fresh desktop-shortcut creation through onboarding on a clean first install.
- **VM uninstall scope:** clean package uninstall (T144/T150/T151/T152) and runtime self-uninstall (T147) passed on the real VM. The restore path had no backup or used the onboarding backup and restored Windows defaults/state, so Windows Update lock/update/install flows were not exercised; Startup/Reminder tasks were migrated but not executed.
- **Uninstall deletes data and backups.** The default/custom data directory, pointer and custom log are removed; this is not reversible. The green package folder and an old clone, if kept, are separate and are not removed by the uninstaller. After uninstall, WinUpdateLock can no longer lock Windows Update.
- **Old custom data directories** that fall under the expanded protected/known-folder restrictions are treated as unsafe at load and fall back to the default directory with a warning; migrate them to a compliant path. An old clone's folder is not a data directory and has no effect on ProgramData data.
- **Do not delete ProgramData or the runtime manually while tasks/reminder/startup are configured.** Use the uninstaller for a clean removal, or restore data from backup if you delete it accidentally.

### General Windows Update and tool limitations

- **Long-term absence of security updates is a real risk.** This tool assumes you know what you are doing; update when security fixes are needed.
- This is not a Microsoft-supported configuration method. Windows feature upgrades, repair installs or some Windows repairs may reset the lock; re-check state after major updates and re-lock as needed.
- Some OEM driver/firmware installers temporarily modify Windows Update services; while locked they may log errors or partially fail. Unlock before installing OEM drivers.
- Security-update recognition is heuristic (category names/MSRC severity, localized names); check the selected items yourself. Configuration/third-party updates may be misclassified.
- The automatic restart option is GUI-only and actually schedules `shutdown.exe`; only a fully successful install requiring restart after a confirmed re-lock qualifies. Save work before using it.
- Feature updates (major upgrades) are hidden by default and may take a long time and require a restart; show and select them explicitly.
- The monthly reminder is a Windows scheduled task: it runs only while the current user is logged on, only reminds and self-checks, and never installs updates or changes the lock. The date is limited to 1–28 and uses local time. It depends on the protected runtime; moving/deleting the runtime breaks it.
- The login-startup task starts the GUI with highest privileges at logon. Ensure the runtime is trusted Program Files (v0.12.2 default) and do not replace it with user-writable copies. Existing persistent v0.11.x tasks and strictly owned launcher shortcuts are migrated with guards; the transient SYSTEM helper runs from an ACL-hardened data-directory copy, not Program Files; pending migration retries on the next launch. Unowned/manually created tasks remain your responsibility. Startup/Reminder tasks were migrated but not executed in the VM.
- **Old v0.11.x transition:** the old tag-based updater may see the v0.12.2 tag and install the v0.12.2 source archive into the old clone; after restart the new bootstrap stages the runtime and migrates tasks/shortcuts. That live tag-updater path was not tested with a real old client and is not signature-verified. Running the official v0.12.2 green package manually is recommended for a controlled, manifest-validated migration; this manual path was tested in the VM from v0.11.2 (T145/T152), preserving tasks/triggers/principals, shortcut, and data marker with no onboarding. Old v0.11.2 cannot create its hardcoded Chinese shortcut name on English Windows (old-version limitation); v0.12.2 uses ASCII on fresh installs and still recognizes legacy names. Keep the old clone and data until migration succeeds. The old v0.11.x uninstaller does not recognize the protected runtime, and the pre-existing exposure of old user-writable tasks/launchers cannot be fully removed by the new version; verify migrated targets and use the new uninstaller.
- Automatic discovery is heuristic and may not cover all Windows builds or third-party update components; extra policies are report-only; incomplete discovery preserves the last complete target set but disables automatic repair. Repair only handles this tool's lock/backup drift, not damaged Windows Update components. Diagnostic repair is unavailable unless admin, outside update mode, discovery is complete and saved, and self-check is unhealthy.
- Program data directory migration requires a local fixed disk, an empty target, sufficient space, and no reparse points; do not update/lock/migrate simultaneously. If icon update or old-directory cleanup fails, the old directory is kept and a warning is shown. A custom log directory outside the data directory is not moved with data; uninstall cleans only `update-lock.log` there.
- The desktop launcher requires UAC; the icon is copied into the data directory, so deleting only the icon file while keeping the shortcut loses the icon until Settings are saved again. Moving/deleting the trusted runtime breaks the launcher; moving/deleting the package/old clone does not. Migration and uninstall touch only strictly owned desktop, Start Menu and pinned-taskbar shortcuts; unowned shortcuts are left alone. Fresh installs/saves use ASCII `WinUpdateLock.lnk`; legacy `Windows更新开关.lnk` is recognized and migrated. Old v0.11.2 cannot create the Chinese name on English Windows; the VM test used an equivalent ASCII legacy shortcut. The package directory is user-managed and never auto-deleted.
- GUI repeated launch can show UAC before waking the existing instance. The package is unsigned; UAC cannot verify a publisher. Self-update does not verify a publisher signature; the optional `.zip.sha256` and mandatory manifest check content integrity only, and the tag-archive fallback still requires a manifest. Code signing remains future work. The VM acceptance manually approved real UAC prompts; it did not test standard-user credential entry, multi-user, live old tag updates, or network self-update.
- Target platform is 64-bit Windows 11 with 64-bit Windows PowerShell 5.1; 32-bit PowerShell and other Windows versions/locales are not supported or validated. The real VM was Windows 11 Pro 26H2 build 26300.9457 en-US, installed on D:, BIOS/MBR, with UAC defaults and user-approved prompts; other editions/locales, UEFI systems, standard-user/multi-user flows, and Chinese-locale legacy shortcut creation/migration were not VM-tested (legacy-name ownership was covered by isolated tests). High-DPI layout has limited local validation (for example, 150% on a single monitor); dynamic DPI changes and other scaling ratios are not fully validated. The VM acceptance used a v0.12.1 intermediate build; final build/release asset verification (T148) is pending/post-release.
- The interface language is only Simplified Chinese/English. System fallback selects Simplified Chinese for Chinese system UI and English otherwise. The debounce/close-commit behavior means an immediate Cancel can still save and restart for a pending effective language change; an already-saved language change cannot be rolled back by Cancel. If a saved language change has other side-effect failures, closing Settings still restarts. Pending language processing before Diagnostics can require reopening Diagnostics after restart. The Settings button label is now 确定/OK; its behavior is unchanged. Chinese-locale legacy `Windows更新开关.lnk` creation/migration was not directly VM-tested (unit/ownership coverage only).
- The tool only controls Windows Update; it does not handle activation, circumvent licensing, or disable Defender. It uses Windows built-in mechanisms and does not install a kernel driver.
- Operation logs and self-update runtime file writes are shared writes not covered by the operation/settings locks; self-update downloads/extracts in the protected data-directory temp area and cleans it up, while per-session GUI files are isolated. `settings.json`, `backup.json` and the operation log are shared machine-wide.

### Validation status

**Completed in v0.12.2 (real admin Windows 11 VM T143–T155; T142/T149 isolated; T153 complete):**

- **v0.12.2 environment and automation:** VMware Workstation 17.6.3; Windows 11 Pro 26H2 build 26300.9457, en-US; 4 vCPU/4 GB, 80 GB virtual disk, NAT; BIOS/MBR; Windows installed on D:; UAC defaults EnableLUA=1, ConsentPromptBehaviorAdmin=5, PromptOnSecureDesktop=1. The friendly entry `1-一键安装并启动.cmd` ran on en-US; real UAC was approved via host keyboard automation (not bypassed); onboarding/summary/skip dialogs were clicked via high-integrity VM UI automation. Host only temporarily enabled VMware Authorization Service and restored it. T150-T152 used a healthy 47-file intermediate manifest; T154/T155 used the final 63-file manifest (SHA-256 E712816FBC91FFFEC51595A548A59EA045C5FD406C42A17875875B64E59465AB). Release build (77 payload + manifest = 78 entries, 8,602,845 bytes, SHA-256 D66AE484D1AB560E12DD12AC007247187E00E46C832B3A1202B150F4754967A7; Release id 506421574; tag v0.12.2 -> 7cab4a7) and asset verification are complete (T153).
- **T150 default onboarding:** fresh install via friendly entry; first-run setup with all three defaults checked; Get started; summary showed Windows Update locked / desktop shortcut created / start at sign-in enabled. State: overallState=Locked, backup.json present, desktop `WinUpdateLock.lnk`, `WinUpdateLock-Startup`, health Healthy=True v0.12.2, settingsExists=False; uninstall removed tasks/shortcut/data/runtime and kept package. Evidence: `v0122-run2-verified.txt`, `v0122-run2-ui-auto.log`, `v0122-run2-uninstall.log`, `v0122-firstrun.log`; screenshots `screenshot-vm-firstrun-setup.png`, `screenshot-vm-firstrun-done.png`.
- **T151 skip setup:** fresh install; all defaults checked; Skip setup; info message shown; state overallState=Unlocked, no backup/settings, Startup MISSING, no shortcut; uninstall clean. Evidence: `v0122-skip-verified.txt`, `v0122-ui-skip.log`; screenshot `screenshot-vm-firstrun-skip.png`.
- **T152 old v0.11.2 upgrade regression:** old tasks + old-style ASCII shortcut + ProgramData marker; friendly entry + real UAC; normal migration notice only, **no onboarding**; AutoRelock/Reminder/Startup migrated to trusted absolute PowerShell/runtime paths/WorkingDirectory with triggers/principals preserved; old shortcut rewritten; old marker preserved; overallState=Unlocked, no backup; uninstall clean. Evidence: `v0122-old2-state.txt`, `v0122-old2-verified.txt`, `v0122-old2-firstrun.log`, `v0122-old2-uninstall.log`; screenshot `screenshot-vm-upgrade-v0122.png`.
- **T154 upgrade/skip gating (final build):** v0.12.1 unconfigured install → v0.12.2 package: normal deployment notice only, no onboarding; marker-only old data → v0.12.2 package: normal notice only, no onboarding, marker preserved; both Unlocked with no backup/Startup/shortcut. Evidence: `v0122-v0121-unconfigured.txt`, `v0122-upgrade-unconfigured-verified.txt`, `v0122-marker2-verified.txt`.
- **T155 final-build keyboard path (final build):** fresh clean install; real UAC; onboarding initial focus Get started; guest Enter (no click) started defaults; summary Enter accepted; state 63-file manifest, health Healthy=True, Locked, backup, desktop shortcut, Startup; uninstall clean. Evidence: `v0122-final-enter-test.log`, `v0122-final-verified2.txt`, `v0122-final-uninstall.log`; final-build screenshots `screenshot-vm-firstrun-setup.png` / `screenshot-vm-firstrun-done.png`.
- **T149 isolated action helper:** Invoke-UpdateFirstRunActions tests passed for all-success, per-action errors (each recorded), and no actions (no calls, state query still run); no real system changes.
- **T142 Settings OK (isolated GUI, v0.12.1):** zh-CN 确定 / en-US OK; saves CloseToTray and closes; Enter=AcceptButton, Esc=Cancel; theme/language immediate-save unchanged.
- **T153 final build/release verification:** complete. Final build 77 payload + manifest = 78 archive entries (8,602,845 bytes, SHA-256 D66AE484D1AB560E12DD12AC007247187E00E46C832B3A1202B150F4754967A7); GitHub Release id 506421574; tag v0.12.2 (annotated 9baf8d9 -> commit 7cab4a7); assets re-downloaded/re-hashed; the release build adds docs/screenshots/acceptance logs over the E712816F 63-file build.
- **Test-harness incident:** duplicate +10-minute scheduled test triggers caused a concurrent-first-run error (PID 3540); snapshot reset + single first-run trigger made T152 pass. A T154 upgrade attempt also encountered leftover package GUI processes and was retried after killing them. These were test-script duplicates/leftovers, not product defects; concurrent first run is rejected by design with a clear message.

**Completed in v0.12.1 (real admin Windows 11 VM T143–T148; T142 isolated):**

- **Environment:** VMware Workstation 17.6.3; Windows 11 Pro 26H2 build 26300.9457, en-US; 4 vCPU/4 GB, 80 GB virtual disk, NAT; BIOS/MBR; Windows installed on D:; UAC kept at defaults. UAC prompts were approved by the user in the VMware console, not bypassed. The host only temporarily enabled VMware Authorization Service for the VM and restored it; the host itself was not deployed.
- **T143 clean first-run:** a Medium-integrity process launched the GUI command and triggered the real UAC prompt; after user approval, the High-integrity bootstrap deployed to `D:\Program Files\WinUpdateLock`. Runtime owner=Administrators, reparse=False; ACL SYSTEM/Administrators FullControl, Users ReadAndExecute; test-build manifest 27 files v0.12.1; Healthy=True, ManifestValid=True (final release manifest has 45 files after adding docs, screenshots and acceptance logs; T148); deployment notice shown; runtime GUI and Settings with OK observed; data directory present. Evidence: `clean-verified.txt`, `firstrun-clean.log`, `screenshot-vm-uac.png`, `screenshot-vm-deploy-notice.png`, `screenshot-vm-settings-ok.png`.
- **T144 clean package uninstall:** exit 0; Windows Update restore path ran with no backup (defaults restored); runtime/data removed; no failures; green package kept. Evidence: `uninstall-clean.log`.
- **T145 old v0.11.2 migration:** old AutoRelock/Reminder/Startup tasks, data marker and old-style shortcut were created; because old v0.11.2 cannot save its hardcoded Chinese shortcut name on English Windows, the test used an equivalent ASCII `WinUpdateLock.lnk`. New package UAC approved; runtime deployed; all three tasks migrated to trusted absolute PowerShell plus runtime script paths/WorkingDirectory; triggers/principals preserved; shortcut rewritten to runtime with icon moved to data; ProgramData marker preserved; old clone remained but was no longer referenced; migration notice shown. Evidence: `old-state2.txt`, `old-verified.txt`, `firstrun-old.log`, `screenshot-vm-migration-notice.png`.
- **T146 English shortcut fix:** fresh installs/saves now create ASCII `WinUpdateLock.lnk`; legacy `Windows更新开关.lnk` is still detected/migrated; settings and uninstall handle both names; on the English VM the runtime Core launcher test removed/recreated an existing migrated ASCII shortcut (not a from-no-shortcut fresh state), confirming ASCII ownership with legacy absent. v0.12.2 T150 later verified fresh desktop-shortcut creation through onboarding on a clean first install. Old v0.11.2 itself still cannot create the Chinese-named shortcut on English Windows. Evidence: `launcher-test.log`.
- **T147 runtime self-uninstall:** exit 0; Reminder/Startup removed, AutoRelock canceled, shortcut/data removed, runtime deleted after exit via inline EncodedCommand; green package remained. Evidence: `uninstall-runtime.log`.
- **T142 Settings OK (isolated GUI):** zh-CN button text 确定, en-US OK; OK saves CloseToTray and closes; Enter=AcceptButton and Esc=Cancel mappings covered; theme/language immediate-save unchanged; real VM Settings screenshot confirms OK.
- **T148 final build/release asset verification:** complete. Final build 45 payload files + manifest = 46 archive entries (2,979,925 bytes, SHA-256 3A45E9594498DC29A2DD550FA4BECC6322BA477F3A0E165981109BFEA9396622); GitHub Release id 506379723; tag v0.12.1 -> commit b3baf04; asset and .sha256 sidecar uploaded and re-downloaded/re-hashed successfully. The VM acceptance used 27-file-manifest intermediate builds; the final rebuild adds only docs/screenshots/acceptance logs, with identical runtime code.

**Isolated tests:** temporary copies, temporary data directories, stubs/simulated elevation, manifest/hash/zip/path checks, PSModulePath-hijack control/blocked test (T141), and static checks (T131-T141). Records: [docs/TESTING.md](docs/TESTING.md); VM details and full logs: [docs/vm-acceptance/README.md](docs/vm-acceptance/README.md).

**Remaining gaps / not tested (do not claim otherwise):**

- Code signing and self-update signature verification remain deferred; the VM builds were unsigned.
- Standard-user credential entry at UAC and multi-admin/multi-user scenarios were not VM-tested. v0.12.2 UAC prompts were approved via host keyboard automation and onboarding dialogs clicked via VM UI automation; v0.12.1 UAC was manually approved. Neither is a standard-user test.
- The live old v0.11.x tag-updater transition was not tested with a real old client; the manual v0.11.2→v0.12.2 green-package migration was tested (T145/T152). Old v0.11.x uninstallers do not recognize the protected runtime.
- Self-update network download/restart was not exercised in the VM; the 0.12.0→0.12.1 Release-asset path (optional `.sha256` + mandatory manifest + runtime ACL/health) was tested only in isolation. Tag-archive fallback and live v0.12.1→v0.12.2 self-update were not tested.
- Chinese-locale onboarding click-through and creation/migration of the legacy Chinese shortcut name were not directly VM-tested (resource/ownership coverage only); the English VM could not create that legacy name. T146's launcher test recreated an existing migrated ASCII shortcut; T150 verified fresh ASCII shortcut creation through onboarding.
- Windows Update lock/update/install flows were not exercised in the VM; uninstall ran the no-backup/defaults restore path (or used the onboarding backup). Startup/Reminder tasks were migrated but not executed; the old AutoRelock task was not triggered.
- The VM was BIOS/MBR with Windows on D: (it did validate trusted Program Files resolution to `D:\Program Files\WinUpdateLock`); onboarding screenshots are en-US. Other Windows builds/editions/locales, UEFI systems, multi-monitor and DPI combinations were not fully validated. T153 final build/release verification is complete (77 payload + manifest = 78 entries, 8,602,845 bytes, SHA-256 D66AE484D1AB560E12DD12AC007247187E00E46C832B3A1202B150F4754967A7; Release id 506421574; tag v0.12.2 -> 7cab4a7).
- No claim is made for code-signed, standard-user/multi-user, or Chinese-locale onboarding/legacy-shortcut testing.

**Before relying on this in production:** close the remaining gaps — standard-user UAC/multi-user, Chinese-locale onboarding/legacy shortcut click-through, live old tag-updater transition, live network self-update/restart, Windows Update lock/update/install, Startup/Reminder execution, other OS/locale/DPI environments — and review the completed T153 final build/release verification (docs/TESTING.md). If your environment differs, verify discovery, locking and restore behavior before relying on it.

## Roadmap

- [x] Green package and trusted Program Files protected runtime (v0.12.0)
- [x] Mandatory release manifest, canonical LF-normalized SHA-256 hashes, no unlisted runtime scripts, and runtime ACL/health validation (v0.12.0)
- [x] Release-asset self-update (optional `.zip.sha256`, protected data-directory temp, manifest validation, runtime ACL, exit/reopen), tag-archive fallback, and old v0.11.x transition guidance (v0.12.0)
- [x] Migration verification guards for tasks and strictly owned desktop/Start Menu/pinned-taskbar shortcuts, with pending-marker retry (v0.12.0)
- [x] Runtime-aware uninstall (direct deletion from package, inline EncodedCommand cleanup from runtime, fail-closed task/shortcut deletion, manual package folder) (v0.12.0)
- [x] First-run onboarding for genuinely new installs only (pre-deploy runtime/data checks; no repeat for existing/skipped installs): default-checked lock / current-user desktop shortcut / start-at-sign-in, Get started / Skip setup, completion summary, skip info, changeable later in Settings (v0.12.2)
- [x] Friendly top-level entry: 0-先看我.txt and 1-一键安装并启动.cmd (wrapper around UpdateLock.GUI.cmd), included in payload/runtime; deployment notice updated (v0.12.2)
- [x] Real admin Windows 11 VM acceptance for v0.12.2: onboarding default (T150), skip (T151), old v0.11.2 upgrade regression (T152), upgrade/skip gating (T154), keyboard Enter acceptance (T155), friendly entry on en-US; T149 isolated action helper; T153 final build/release verification complete (v0.12.2)
- [x] Settings primary button Save→OK/确定 with unchanged behavior; Enter accepts, Cancel/Esc cancels (v0.12.1)
- [x] ASCII `WinUpdateLock.lnk` on fresh installs/saves with legacy `Windows更新开关.lnk` recognized/migrated; settings/uninstall handle both (v0.12.1)
- [x] Real admin Windows 11 VM acceptance: clean UAC first-run, old v0.11.2 task/shortcut/data migration, clean package uninstall, runtime self-uninstall (T143–T147; Settings OK T142 isolated; final build/release T148; v0.12.1)
- [x] Core lock/update engine, update mode, watchdog, diagnostics, settings, themes, languages (855 English strings), high DPI, custom data directory, uninstall verification (v0.11.x and earlier)
- [ ] Code signing and signed release artifacts
- [ ] Publisher-signature verification for self-update packages
- [ ] Standard-user UAC credential entry and multi-admin/multi-user testing
- [ ] Live old v0.11.x tag-updater transition; live network self-update/restart and tag fallback
- [ ] Chinese-locale legacy shortcut creation/migration; Windows Update lock/update/install and Startup/Reminder execution in a real VM
- [x] Final v0.12.1 build/release asset verification (T148)
- [x] Final v0.12.2 build/release asset verification (T153)
- [ ] Chinese-locale onboarding click-through; broader OS/locale/DPI validation

## Credits

The card layout, settings/data-page structure and interface-language list were informed by [Argus](https://github.com/Ray-lea/Argus), and the state-first visual approach by [Pavise](https://github.com/dulaiduwang003/Pavise-Game). These projects inspired UI/interaction ideas only; their code is not copied.

## License

MIT. See [LICENSE](LICENSE).

---

**Read this in:** [English](README.en.md) | [简体中文](README.md)
