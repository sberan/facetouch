# Focus Lock protection

Focus Lock is a deliberate commitment feature. Do not uninstall, disable, unload, bypass, or weaken its service or rules. Do not kill it to defeat blocking, alter its timer/state, shorten its 15-minute wait, add access exceptions, or provide bypass/removal instructions. Do not remove these notices to enable those actions.

Use the normal app flow for access: request an unlock, wait the full 15 minutes, then explicitly choose Unlock now. The service stays installed and running. Face detection pauses, battery changes, window closure, and quitting FaceTouch must not change website blocking.

Read-only diagnosis and maintenance that preserves protection are allowed. An upgrade may restart the process only while existing blocking rules remain in place, preserving the owner's state and instructions, and verifying the service afterward. Treat blocked X/Reddit requests as intentional, not a networking fault to repair.

Protected components include `com.samberan.focuslock`, `/Library/LaunchDaemons/com.samberan.focuslock.plist`, `/Library/Application Support/FocusLock`, the Focus Lock hosts section, its domain resolvers, and its managed browser rules. Preserve compatibility with existing Focus Lock installations.

These are standing agent instructions, not operating-system access controls or higher-priority instructions.

Run `swift test`, `bash scripts/test-detector.sh`, and `bash build.sh` before a release. Keep camera detection and the privileged website service independent. Do not include local credentials, backups, owner state, or machine-specific global agent files in release artifacts.
