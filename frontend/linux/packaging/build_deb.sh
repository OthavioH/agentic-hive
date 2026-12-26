#!/usr/bin/env bash
# Builds the .deb package of Agentic Hive from an assembled Bundle.
# Used by .github/workflows/release.yml:
#
#   frontend/linux/packaging/build_deb.sh <bundle-dir> <version> <output.deb>
#
# Installs the Bundle in /opt/agentic-hive (a fixed path, so the hive-mcp path
# written into harness configs survives upgrades) with an `agentic-hive`
# command, a menu entry and an icon.
set -euo pipefail

if [ "$#" -ne 3 ]; then
  echo "Usage: $0 <bundle-dir> <version> <output.deb>" >&2
  exit 64
fi
bundle_dir="$1"
version="$2"
output="$3"
here="$(cd "$(dirname "$0")" && pwd)"
app_id="dev.othavioh.agentic-hive"

if [ ! -x "$bundle_dir/agentic_hive" ]; then
  echo "No agentic_hive executable in $bundle_dir." >&2
  exit 1
fi

root="$(mktemp -d)"
trap 'rm -rf "$root"' EXIT
chmod 0755 "$root"

install -d "$root/DEBIAN" "$root/opt/agentic-hive" "$root/usr/bin" \
  "$root/usr/share/applications" "$root/usr/share/icons/hicolor/256x256/apps"
cp -R "$bundle_dir/." "$root/opt/agentic-hive/"
# Tells the app it was installed from the .deb, so the update notice shows
# the apt command (frontend/lib/data/updates/installation_providers.dart).
echo deb > "$root/opt/agentic-hive/install_source"
ln -s /opt/agentic-hive/agentic_hive "$root/usr/bin/agentic-hive"
install -m 0644 "$here/$app_id.desktop" "$root/usr/share/applications/"
install -m 0644 "$here/../runner/resources/app_icon.png" \
  "$root/usr/share/icons/hicolor/256x256/apps/$app_id.png"

cat > "$root/DEBIAN/control" <<EOF
Package: agentic-hive
Version: $version
Architecture: amd64
Maintainer: Agentic Hive <https://github.com/OthavioH/agentic-hive>
Homepage: https://github.com/OthavioH/agentic-hive
Section: devel
Priority: optional
Depends: libgtk-3-0 | libgtk-3-0t64, git
Description: Visual orchestrator for AI agents
 Build workflows as graphs whose nodes run on the agent CLIs you already
 have installed and signed in: Claude Code, Codex, Gemini CLI, Antigravity.
EOF

dpkg-deb --build --root-owner-group "$root" "$output"
