#!/bin/zsh
# Apply light and dark looks, then restore: icon settings and wallpaper must come back exactly, and nothing else may ever change.
cd "${0:h}"; app="./build/Bowtique.app/Contents/MacOS/Bowtique"
defaults read bowtique.backup applied >/dev/null 2>&1 && { echo "A theme is applied; restore your original look first."; exit 1; }
wall() { osascript -l JavaScript -e 'ObjC.import("AppKit"); $.NSWorkspace.sharedWorkspace.desktopImageURLForScreen($.NSScreen.mainScreen).path.js'; }
keys() { for k in "$@"; do echo "$k=$(defaults read -g $k 2>/dev/null || echo absent)"; done; }
mine() { keys AppleIconAppearanceTheme AppleIconAppearanceTintColor AppleIconAppearanceCustomTintColor; wall; }
others() { keys AppleAccentColor AppleHighlightColor AppleInterfaceStyle AppleReduceDesktopTinting; defaults read com.apple.WindowManager | grep -v Heartbeat
  for k in "Default Window Settings" "Startup Window Settings"; do defaults read com.apple.Terminal "$k"; done; }
a=$(mine); o=$(others); ok=1
"$app" --apply "Sunset Deer" -style Light || ok=0; sleep 2; b=$(mine); [[ "$(others)" == "$o" ]] || { echo "something else changed"; ok=0; }
"$app" --apply "Green Trellis" -style Light || ok=0; sleep 2; c=$(mine)
"$app" --apply "House of Dreams" -style Dark || ok=0; sleep 2; e=$(mine); [[ "$(others)" == "$o" ]] || { echo "something else changed"; ok=0; }
[[ "$e" == *TintedDark*/the-house-of-dreams* ]] || { echo "dark must change the icons and keep the picture"; ok=0; }
"$app" --apply "Sunset Deer" -style Light || ok=0; sleep 2
"$app" --restore || ok=0; sleep 2; d=$(mine); [[ "$(others)" == "$o" ]] || { echo "something else changed"; ok=0; }
echo "BEFORE\n$a\nSUNSET DEER\n$b\nGREEN TRELLIS\n$c\nHOUSE OF DREAMS, DARK\n$e\nRESTORED\n$d"
[[ $ok == 1 && "$a" == "$d" && "$a" != "$b" && "$b" != "$c" ]] && echo PASS || { echo FAIL; exit 1; }
