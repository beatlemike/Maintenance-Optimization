<img src="macOS%20Maintenance%20Icon.png" alt="macOS Maintenance" width="128">

# macOS Maintenance Optimization
![platform][platform-Jamf-shield] ![language][language-zshell-shield] ![ui][ui-swiftDialog-shield]

**macOS** script for use in **Jamf** that lets users pick and run maintenance and cleanup tasks on their Mac computer from a swiftDialog checklist, as an in-house replacement for OnyX.

---

## Overview

| Script | Clears Caches | Rebuilds Databases | swiftDialog UI | Test Mode | Restart Prompt |
|--------|---------------|--------------------|----------------|-----------|----------------|
| [macOS Maintenance Optimization.zsh](macOS%20Maintenance%20Optimization.zsh) | ✅ | ✅ | ✅ | ✅ | ✅ |

---

## Table of Contents

- [What It Does](#what-it-does)
- [Where It Looks](#where-it-looks)
- [How It Works](#how-it-works)
- [Usage](#usage)
- [Notes for Developers](#notes-for-developers)

---

## What It Does

- Shows a swiftDialog checklist of maintenance tasks, with the routine ones switched on by default
- Runs the selected tasks with a live progress window that marks each one done, skipped, or failed
- Logs roughly how much disk space was freed
- Offers a restart when a task works best after one
- Supports a test mode that runs the full UI without removing files or restarting

| Task | On by Default | What It Does |
|------|---------------|--------------|
| Clear User Caches | ✅ | Empties `~/Library/Caches` for every user account |
| Clear Temporary Files | ✅ | Empties the temp and cache folders in `/private/var/folders` and `/private/tmp` |
| Rotate System Logs | ✅ | Force rotates the logs set up in newsyslog |
| Flush DNS Cache | ✅ | Clears the DNS cache and restarts mDNSResponder |
| Check Network Status | ✅ | Logs the primary interface and IP address, then checks internet access |
| Clear Quick Look Cache | ✅ | Resets the logged-in user's Quick Look thumbnails |
| Clear Logs & Crash Reports | ❌ | Deletes user and system logs and crash reports (skips its own logs folder) |
| Clear Font Caches & Restart Font Server | ❌ | Deletes font caches and restarts `fontd` |
| Rebuild locate Database | ❌ | Rebuilds the database used by `locate` |
| Rebuild Launch Services | ❌ | Fixes duplicate "Open With" entries and wrong app icons |
| Reset Home Folder Permissions | ❌ | Resets permissions and ACLs on the logged-in user's home folder |
| Rebuild Spotlight Index | ❌ | Erases and rebuilds the Spotlight index (reindexes in the background) |
| Verify Startup Disk | ❌ | Verifies the startup disk and logs the result |
| Empty Trash | ❌ | Permanently empties the logged-in user's Trash |

---

## Where It Looks

**swiftDialog:**
```
/usr/local/bin/dialog
```

**System-level paths:**
- `/private/var/folders/*/*/C` and `/private/var/folders/*/*/T`
- `/private/tmp`
- `/Library/Logs` (skips `/Library/Logs/ORG`)
- `/Library/Caches/com.apple.ATS`
- `/etc/newsyslog.conf` and `/etc/newsyslog.d`
- `/var/tmp/dialog_maintenance_optimization.log` (swiftDialog command file, removed when done)

**User paths (all user accounts):**
- `/Users/*/Library/Caches`
- `/Users/*/Library/Logs` (skips `Logs/ORG`)

**User paths (logged-in user only):**
- `~/.Trash`

**Commands it runs:**
- `newsyslog`, `dscacheutil`, `mDNSResponder`, `qlmanage`, `fontd`, `locate.updatedb`, `lsregister`, `diskutil`, `mdutil`

**Log file:**
```
~/Library/Logs/ORG/macOS Maintenance Optimization <date>.log
```

---

## How It Works

1. **Preflight**
   - Exits with an error if it isn't running as root, no user is logged in, or swiftDialog isn't installed
   - Turns on test mode if Parameter 4 is `true` (spaces and capital letters are ignored)

2. **Task Selection**
   - Shows the checklist with the default tasks switched on
   - Exits cleanly if the user clicks **Cancel** or doesn't select anything

3. **Run Maintenance**
   - Opens a progress window listing each selected task
   - Runs each task in order and marks it done, skipped, or failed
   - In test mode, logs `TEST: <function>` for each task instead of running it

4. **Wrap Up**
   - Logs roughly how much disk space was freed and enables the **Done** button
   - If a task recommends a restart, asks the user to **Restart Now** or **Later**
   - Restarts gracefully so apps can ask to save first (skipped in test mode)
   - Exits with `1` if any task failed, otherwise `0`

---

## Usage

Intended to be deployed as a Jamf policy:

- Must be run as root
- Software Center (Jamf Self Service) only
- Requires a logged-in user, swiftDialog, and macOS 15 or later

**Parameters:**

| Parameter | Variable | Description | Default |
|-----------|----------|-------------|---------|
| Parameter 4 | `test_mode` | `true` runs the full UI but skips every task and the restart | `false` |

---

## Notes for Developers

- Tasks are defined in the `maintenance_tasks` array as `"Label|functionName|true/false"`. To add a task, write its function and add one line to the array
- Task functions return `0` for success, `1` for failure, and `2` for skipped. Set `restart_recommended="true"` in any task that should trigger the restart prompt
- `runAsUser` runs commands as the logged-in user with `launchctl asuser`, for tasks that work on per-user data (Quick Look, Launch Services)
- `periodic`, `atsutil`, and `makewhatis` were left out on purpose. `periodic` and `atsutil` are replaced by direct commands, and the whatis database lives on the read-only system volume
- Default-on tasks are kept at the top of the array so the checklist groups them together

[platform-Jamf-shield]: https://img.shields.io/badge/platform-Jamf-blue
[language-zshell-shield]: https://img.shields.io/badge/language-zshell-green
[ui-swiftDialog-shield]: https://img.shields.io/badge/ui-swiftDialog-yellow