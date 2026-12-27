#!/bin/zsh
# Builds "build/Bowtique.app" and the zip to share (needs only the command line tools)
set -e
cd "${0:h}"; app="build/Bowtique.app"; tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
cp Bowtique.swift "$tmp/main.swift"
xcrun swiftc -O -swift-version 5 -target arm64-apple-macos26.0 "$tmp/main.swift" -o "$tmp/Bowtique"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$tmp/Bowtique" "$app/Contents/MacOS/Bowtique"
cp AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
rsync -a --delete --exclude .DS_Store Themes "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Bowtique</string>
<key>CFBundleIdentifier</key><string>io.github.1ayanabil1.bowtique</string>
<key>CFBundleName</key><string>Bowtique</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
</dict></plist>
P
codesign --force --sign - "$app"
ditto -c -k --keepParent "$app" build/Bowtique.zip
