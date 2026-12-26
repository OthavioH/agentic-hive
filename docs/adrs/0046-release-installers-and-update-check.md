---
status: accepted
---

# Release installers and the startup update check

Releases were only portable archives (`.zip`, `.tar.gz`). Users had to extract them, keep `backend/` next to the app, and find out about new versions by themselves. Each version extracted to its own folder. Because the harness configs store the absolute path of `hive_mcp`, every upgrade left the `hive` MCP server outdated.

## Decision

- **Windows: an Inno Setup installer built with `ISCC` and our own script** (`frontend/windows/packaging/agentic_hive.iss`). We chose this over packaging tools such as Fastforge, which rebuild the app and would drop the backend that `tool/build_backend_bundle.dart` adds to the Bundle. It is a per-user install (`PrivilegesRequired=lowest`) in `%LOCALAPPDATA%\Programs\Agentic Hive`: no UAC prompt, and the path stays the same across upgrades. The `AppId` GUID must never change. MSIX is not used, because Windows refuses to install an unsigned MSIX.
- **Linux: a `.deb` built with `dpkg-deb`** (`frontend/linux/packaging/build_deb.sh`), installed in `/opt/agentic-hive` with an `agentic-hive` command in `/usr/bin`. The `.tar.gz` stays for other distributions.
- **No AppImage.** An AppImage is mounted at a different `/tmp/.mount_*` path on every launch. That would make the `hive_mcp` path in the harness configs wrong after every restart. We would need a stable path first.
- **Every installer is installed on the CI runner and smoke tested** (`tool/smoke_bundle.dart` on the installed folder) before it is published.
- **Builds stay unsigned** until the project is accepted by the SignPath Foundation. The README holds the code signing policy.
- **Update check in the frontend.** When the backend connection is up, the app asks the GitHub Releases API for the project's releases. If one is newer than the running version, it shows a banner that opens the release page in the browser. The check reads nothing local and writes no state, so it lives in the frontend, like the notifications of ADR 0038. It uses the releases list rather than `/releases/latest`, because that endpoint skips pre-releases. Only `https://github.com/` release pages are opened. A failed check shows nothing. The app never downloads or runs an update by itself.
- **The `.deb` install also gets the upgrade command.** `build_deb.sh` writes an `install_source` file containing `deb` next to the executable. When that file is present, the banner also shows a `wget … && sudo apt install ./…` command for the release's `-linux-x64.deb` asset, with a copy button. The user runs the command; the app never runs `sudo`. The asset URL must be a GitHub `https` link and the file name must contain no shell syntax, or the banner shows only the link. Other installs get only the link.
- **The check is a global setting, `updateChecks`,** stored by the backend and on by default. It is the only outgoing request the app makes on its own. The README privacy policy says so, and turning the setting off stops it. A changed value applies on the next app start. A dismissed banner stays hidden until the app restarts.
