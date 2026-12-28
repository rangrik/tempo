#!/bin/bash
# Retakes the site's pictures from a build of Tempo, with made-up agents.
#   site/pictures/take.sh build/Tempo.app
# The build must know --replay. It touches no real Tempo folder.
# Keep your hands off the mouse: a click in another app folds the window to its pill.
# Check that no Claude or ChatGPT icon is in them: their makers limit where those may be shown.
# Tempo names the app instead on a Mac without it, or in a copy whose `AppIcon.image` gives nil.
set -euo pipefail
unset SDKROOT
here=$(cd "$(dirname "$0")" && pwd) app=$1 work=$(mktemp -d)
node "$here/make-agents.mjs" "$work/agents"
echo 'import AppKit
let pid = Int(CommandLine.arguments[1])!
let all = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as! [[String: Any]]
if let one = all.first(where: { $0["kCGWindowOwnerPID"] as? Int == pid && $0["kCGWindowLayer"] as? Int == 3 }) { print(one["kCGWindowNumber"]!) }' > "$work/window.swift"
swiftc "$work/window.swift" -o "$work/window" &
compiling=$!
pictures=(rail find) samples=(typical find) running=()
trap 'kill "${running[@]}"' EXIT
for sample in "${samples[@]}"; do
  "$app/Contents/MacOS/Tempo" --replay "$work/agents" --sample "$sample" &>/dev/null &
  running+=($!)
done
sleep 3
wait $compiling
for i in 0 1; do
  screencapture -x -o -l"$("$work/window" "${running[$i]}")" "$here/${pictures[$i]}.png"
done
