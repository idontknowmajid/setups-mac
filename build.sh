#!/bin/zsh
# Builds Setups.app. With "install" it also copies the app to ~/Applications and the scripts to the data folder.
# Set SIGN_ID to a code signing identity to keep the macOS permissions after an update. Without it the app is signed ad hoc.
set -e; cd "$(dirname "$0")"; A=build/Setups.app; D="$HOME/Library/Application Support/Work Setup"
mkdir -p $A/Contents/MacOS $A/Contents/Resources
xcrun swiftc -O -parse-as-library -swift-version 5 Sources/Setups.swift -o $A/Contents/MacOS/Setups
cp Info.plist $A/Contents/; cp AppIcon.icns $A/Contents/Resources/
codesign --force -s "${SIGN_ID:--}" $A
if [ "$1" = install ]; then
  [ -e ~/Applications/Setups.app ] && { echo "~/Applications/Setups.app exists already. Move it away first."; exit 1; }
  mkdir -p "$D" ~/Applications; chmod 700 "$D"; cp scripts/*.js "$D/"; [ -e "$D/setup.json" ] || cp example/setup.json "$D/setup.json"
  ditto $A ~/Applications/Setups.app; echo "Installed. Edit $D/setup.json first (see README)."
fi
