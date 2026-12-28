#!/bin/zsh
# Builds "build/Bowtique.app" and the zip to share (needs only the command line tools)
set -e
version=1.1.1 build=3
cd "${0:h}"; app="build/Bowtique.app"; tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
cp Bowtique.swift "$tmp/main.swift"
xcrun swiftc -O -swift-version 5 -target arm64-apple-macos26.0 "$tmp/main.swift" *+Bowtique.swift -o "$tmp/Bowtique"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$tmp/Bowtique" "$app/Contents/MacOS/Bowtique"
cp AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
rsync -a --delete --exclude .DS_Store Themes "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Bowtique</string>
<key>CFBundleIdentifier</key><string>io.github.1ayanabil1.bowtique</string>
<key>CFBundleName</key><string>Bowtique</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$build</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>CFBundleDocumentTypes</key><array><dict><key>CFBundleTypeName</key><string>Picture</string><key>CFBundleTypeRole</key><string>Viewer</string><key>LSHandlerRank</key><string>Alternate</string><key>LSItemContentTypes</key><array><string>public.jpeg</string><string>public.png</string><string>public.heic</string></array></dict></array>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
</dict></plist>
P
codesign --force --sign - "$app"
ditto -c -k --keepParent "$app" build/Bowtique.zip
# with the signing key, also make the file that tells installed copies about this version
[[ -f "$HOME/Library/Application Support/Bowtique Release/signing.key" ]] && xcrun swift sign.swift $version build/Bowtique.zip > build/update.json || echo "No signing key, so no update.json"
