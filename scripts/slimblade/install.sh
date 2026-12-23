#!/bin/sh
set -eu
cd "$(dirname "$0")"
name="SlimBlade Gestures"
label=local.dotfiles.slimblade-gestures
app="$HOME/Applications/$name.app"
agent="$HOME/Library/LaunchAgents/$label.plist"
log="$HOME/Library/Logs/$label.log"
domain="gui/$(id -u)"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/$name.app/Contents/MacOS" "$HOME/Applications" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
swiftc -warnings-as-errors Gesture.swift Shortcut.swift Tests.swift -o "$tmp/tests"
"$tmp/tests"
swiftc -O -warnings-as-errors Gesture.swift Shortcut.swift main.swift -o "$tmp/$name.app/Contents/MacOS/$name"
info="$tmp/$name.app/Contents/Info.plist"
plutil -create xml1 "$info"
plutil -insert CFBundleExecutable -string "$name" "$info"
plutil -insert CFBundleName -string "$name" "$info"
plutil -insert CFBundleIdentifier -string "$label" "$info"
plutil -insert CFBundlePackageType -string APPL "$info"
plutil -insert CFBundleVersion -string 1 "$info"
plutil -insert LSUIElement -bool true "$info"
codesign --force --sign - "$tmp/$name.app"
codesign --verify --strict "$tmp/$name.app"
plutil -create xml1 "$tmp/agent.plist"
plutil -insert Label -string "$label" "$tmp/agent.plist"
plutil -insert ProgramArguments -array "$tmp/agent.plist"
plutil -insert ProgramArguments.0 -string "$app/Contents/MacOS/$name" "$tmp/agent.plist"
plutil -insert RunAtLoad -bool true "$tmp/agent.plist"
plutil -insert StandardOutPath -string "$log" "$tmp/agent.plist"
plutil -insert StandardErrorPath -string "$log" "$tmp/agent.plist"
if [ -e "$app" ]; then
    test "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = "$label"
fi
if launchctl print "$domain/$label" >/dev/null 2>&1; then
    launchctl bootout "$domain/$label"
fi
if [ -e "$app" ]; then mv "$app" "$tmp/old.app"; fi
mv "$tmp/$name.app" "$app"
install -m 600 "$tmp/agent.plist" "$agent"
launchctl bootstrap "$domain" "$agent"
