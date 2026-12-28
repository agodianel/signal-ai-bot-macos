#!/bin/sh
# Builds "Signal Bot.app" into this folder. Needs Xcode.
set -e
cd "$(dirname "$0")"
# Replacing the app while it is open stops it from using the Keychain until it is reopened.
if pgrep -f "$PWD/Signal Bot.app/Contents/MacOS/" >/dev/null; then
    echo "Signal Bot is open. Choose Quit Signal Bot from its menu bar icon, then run this again." >&2
    exit 1
fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
xcodebuild -project SignalBot.xcodeproj -scheme SignalBot -configuration Release -derivedDataPath "$work" -quiet build
[ ! -e "Signal Bot.app" ] || mv "Signal Bot.app" "$work/old.app"
ditto "$work/Build/Products/Release/Signal Bot.app" "Signal Bot.app"
echo "Built Signal Bot.app"
