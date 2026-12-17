#!/bin/bash
# Keeps this clone of Strummr in sync with GitHub: it pulls every minute in the
# background, so updates pushed to the repo show up in Xcode on their own.
#
# Pulls are fast-forward only: if you've changed a file Strummr's update also
# changes, the pull stops instead of overwriting your work (see the log).
#
#   Turn on:  bash scripts/install-autopull.sh
#   Turn off: bash scripts/install-autopull.sh --uninstall
#   Log:      ~/Library/Logs/strummr-autopull.log

set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
LABEL="com.albieoutside.strummr-autopull"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG="$HOME/Library/Logs/strummr-autopull.log"
DOMAIN="gui/$(id -u)"

if [[ "${1:-}" == "--uninstall" ]]; then
    launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
    rm -f "$PLIST"
    echo "Auto-pull is off."
    exit 0
fi

# Pull once now. This also saves your GitHub login to the keychain, so the
# background pulls can use it.
git -C "$REPO" pull --ff-only

mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>/usr/bin/git</string>
        <string>-C</string>
        <string>$REPO</string>
        <string>pull</string>
        <string>--ff-only</string>
        <string>--quiet</string>
    </array>
    <key>StartInterval</key>
    <integer>60</integer>
    <key>RunAtLoad</key>
    <true/>
    <key>StandardOutPath</key>
    <string>$LOG</string>
    <key>StandardErrorPath</key>
    <string>$LOG</string>
</dict>
</plist>
EOF

launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
launchctl bootstrap "$DOMAIN" "$PLIST"
echo "Auto-pull is on: $REPO updates from GitHub every minute."
echo "Log: $LOG"
