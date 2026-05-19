#!/bin/zsh
pkill -f '/Users/up/Projects/mousedrives/.build/release/mousedrives run' || true
pkill -f '/Users/up/Projects/mousedrives/.build/debug/mousedrives run' || true
pkill -f '/Applications/MouseDrives.app/Contents/MacOS/MouseDrives' || true
echo "MouseDrives stopped."
