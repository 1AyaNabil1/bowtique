#!/bin/zsh
# Imports test pictures into a temporary folder through --import-pin and checks the exit status and the files saved, then runs self-checks of the
# Pinterest address handling, thumbnails and Undo. Offline; changes nothing else.
cd "${0:h}"; app="./build/Bowtique.app/Contents/MacOS/Bowtique"; t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
src="Themes/All Things Girly/Bunnies.jpg"; mkdir "$t/out" "$t/dir" "$t/undo"; ok=1; last=
sips -s format tiff "$src" --out "$t/a.tiff" >/dev/null; sips -c 1600 900 "$src" --out "$t/tall.jpg" >/dev/null
sips -c 900 1600 "$src" --out "$t/wide.jpg" >/dev/null; sips -z 200 300 "$src" --out "$t/small.jpg" >/dev/null
# the same wide picture with an EXIF "rotate 90°" tag spliced in after the JPEG's first two bytes, so it shows upright as 900×1600
{ printf '\377\330\377\341\000\042Exif\000\000MM\000\052\000\000\000\010\000\001\001\022\000\003\000\000\000\001\000\006\000\000\000\000\000\000'; tail -c +3 "$t/wide.jpg"; } > "$t/rot6.jpg"
# pictures with transparency (the app icon's), as TIFF and GIF
sips -s format png AppIcon.icns --out "$t/icon.png" >/dev/null; sips -s format tiff "$t/icon.png" --out "$t/icon.tiff" >/dev/null; sips -s format gif "$t/icon.png" --out "$t/icon.gif" >/dev/null
# a valid 12000×12000 one-bit PNG: tiny on disk, but over the 100 megapixel limit
/usr/bin/python3 -I - "$t/huge.png" <<'EOF'
import struct, sys, zlib
def chunk(k, d): return struct.pack(">I", len(d)) + k + d + struct.pack(">I", zlib.crc32(k + d))
rows = zlib.compress((b"\0" * 1501) * 12000, 1)
open(sys.argv[1], "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 12000, 12000, 1, 0, 0, 0, 0)) + chunk(b"IDAT", rows) + chunk(b"IEND", b""))
EOF
check() {   # wanted pattern, file or link, folder. Saved and duplicate exit 0, failed exits 1; only a save adds a file
  local f=${3:-$t/out} out rc want=0; local before=$(ls "$f" 2>/dev/null | wc -l); [[ "$1" == failed* ]] && want=1
  out=$("$app" --import-pin "$2" -folders "(\"$f\")" 2>/dev/null); rc=$?
  local after=$(ls "$f" 2>/dev/null | wc -l); last=${${(s: :)out}[2]}
  [[ "$out" == ${~1} && $rc == $want ]] || { echo "FAIL  $2: got '$out' (exit $rc), wanted '$1' (exit $want)"; ok=0; return }
  local added=$((after - before)); [[ "$1" == saved* ]] && want=1 || want=0   # the files added: one for a save, none otherwise
  [[ $added == $want && ( $want == 0 || -s "$f/$last" ) ]] && echo "ok    $out" || { echo "FAIL  $2: the folder held $before files and now holds $after"; ok=0; }
}
check 'saved drop_*.jpg 3840 2160' "$src"                   # JPEG kept as it is
check 'duplicate drop_*.jpg' "$src"                          # same picture twice
check 'saved drop_*.jpg 3840 2160' "$t/a.tiff"               # TIFF converted to JPEG
check 'saved drop_*.jpg 900 1600' "$t/tall.jpg"              # portrait size reported
check 'saved drop_*.jpg 900 1600' "$t/rot6.jpg"              # a sideways-stored picture is reported as it shows...
cmp -s "$t/rot6.jpg" "$t/out/$last" || { echo "FAIL  the rotated JPEG was not saved byte for byte"; ok=0; }   # ...and kept untouched
for f in icon.tiff icon.gif; do
  check 'saved drop_*.png *' "$t/$f"                         # transparency is kept, so PNG
  sips -g hasAlpha "$t/out/$last" | grep -q 'hasAlpha: yes' || { echo "FAIL  $f lost its transparency"; ok=0; }
done
check 'failed: Couldn*' README.md                            # not a picture
check "failed: That's a folder.*" "$t/dir"                   # a folder
check 'failed: That picture is too large.' "$t/huge.png"     # over the size limit
check 'failed: Bowtique can*' "$src" "$t/missing"            # a missing custom folder is an error...
[[ -e "$t/missing" ]] && { echo "FAIL  the missing folder was created"; ok=0; }   # ...and is not made
# links that must be turned away before any request: the message differs from the "offline" or "couldn't reach" ones
check "failed: That isn't a single Pin*" "https://www.pinterest.com/ideas/"
check "failed: That isn't a single Pin*" "HTTPS://WWW.PINTEREST.COM/ideas/"
check "failed: That isn't a single Pin*" "https://www.pinterest.com/search/pins/?q=cozy%20desktop"
check "failed: That isn't a single Pin*" "https://www.pinterest.co.uk/someone/some-board/"
check "failed: That isn't a single Pin*" "https://www.pinterest.com/pin/"
check "failed: That isn't a single Pin*" "https://www.pinterest.com/pin/create/button/"
check "failed: That isn't a single Pin*" "https://i.pinimg.com/75x75_RS/ab/cd/ef/0123456789abcdef0123456789abcdef.jpg"   # an avatar
check 'failed: Bowtique only downloads from Pinterest*' "https://example.com/a.jpg"
# self-checks that --import-pin can't show, built from the app's own sources
sed '/^\/\/ The same actions without the window/,$d' Bowtique.swift > "$t/main.swift"; cat >> "$t/main.swift" <<'EOF'
_ = NSApplication.shared
let args = CommandLine.arguments, fm = FileManager.default
func expect(_ ok: Bool, _ what: String) { print(ok ? "ok   " : "FAIL ", what); if !ok { exit(1) } }
let hash = "0123456789abcdef0123456789abcdef", cdn = "https://i.pinimg.com"
let avatar = "\(cdn)/75x75_RS/ab/cd/ef/\(hash).jpg", pin = "\(cdn)/236x/ab/cd/ef/\(hash).JPG"
expect(pinImage(in: "<img src=\"\(avatar)\"><img src=\"\(pin)\">")?.absoluteString == pin, "pinImage skips an avatar and keeps the spelling of the picture")
expect(pinImage(in: "<img src=\"\(avatar)\">") == nil && pinStem(URL(string: avatar)!) == nil && candidates(URL(string: avatar)!).count == 1, "an avatar is no pin picture and is not upgraded")
expect(pinStem(URL(string: "HTTPS://I.PINIMG.COM/originals/ab/cd/ef/\(hash.uppercased()).PNG")!) == "pin_" + hash, "an upper-case address is recognised")
func chain(_ s: String) -> [String] { candidates(URL(string: "\(cdn)/\(s)")!).map { String($0.absoluteString.dropFirst(cdn.count + 1)).replacingOccurrences(of: "/ab/cd/ef/\(hash)", with: "") } }
expect(chain("236x/ab/cd/ef/\(hash).webp") == ["originals.webp", "originals.jpg", "originals.png", "1200x.jpg", "736x.jpg", "236x.webp"], "a WebP thumbnail tries a JPEG original and 736x")
expect(chain("736x/ab/cd/ef/\(hash).jpeg") == ["originals.jpeg", "originals.jpg", "originals.png", "1200x.jpg", "736x.jpeg"], "a 736 wide .jpeg does not repeat 736x")
expect(pinStem(URL(string: "\(cdn)/originals/ab/cd/ef/\(hash).gif")!) == "pin_" + hash && chain("736x/ab/cd/ef/\(hash).gif") == ["originals.gif", "originals.jpg", "originals.png", "1200x.jpg", "736x.gif"], "a GIF pin is recognised and upgraded")
expect(niceName(URL(filePath: "/x/drop_my_sunset_photos.jpg")) == "Drop_my_sunset_photos" && niceName(URL(filePath: "/x/drop_0123456789abcdef.jpg")) == "Picture 01234", "only a hash name is shortened")
expect(chain("originals/ab/cd/ef/\(hash).PNG") == ["originals.PNG", "originals.jpg", "1200x.jpg"], "extensions are compared in any case, with no repeats")
let tall = Theme(URL(filePath: args[1]))!
expect(tall.thumb.size.height > tall.thumb.size.width, "the thumbnail of a picture stored sideways is upright")
let f = URL(filePath: args[2], directoryHint: .isDirectory).appending(path: "bowtique-test-\(UUID().uuidString).png"), m = Model()
try! Data([1, 2, 3]).write(to: f)
let stamp = fileStamp(f)
_ = try! Library().load()
expect(stamp != nil && fileStamp(f) == stamp, "a file's stamp survives being read by the library")
try! Data([4, 5, 6]).write(to: f, options: .atomic)   // another program replaces it with a file of the same size
m.removeImport(Toast(title: "x", file: f, stamp: stamp))
expect(fm.fileExists(atPath: f.path) && m.message?.contains("left it alone") == true, "Undo leaves a replaced file alone")
m.message = nil; m.removeImport(Toast(title: "x", file: f, stamp: nil))
expect(fm.fileExists(atPath: f.path) && m.message != nil, "Undo leaves a file it has no stamp for alone")
m.message = nil; m.removeImport(Toast(title: "x", file: f, stamp: fileStamp(f)))
expect(!fm.fileExists(atPath: f.path) && m.message == nil, "Undo trashes the file it saved")
try? fm.removeItem(at: fm.homeDirectoryForCurrentUser.appending(path: ".Trash/" + f.lastPathComponent))   // this test's own file
let board = Source.web(URL(string: "https://www.pinterest.com/ideas/")!), small = URL(filePath: args[3]), big = URL(filePath: args[4]), done = DispatchSemaphore(value: 0)
let pbWeb = NSPasteboard.withUniqueName(), pbItem = NSPasteboardItem()
pbItem.setString("https://www.pinterest.com/ideas/", forType: .URL); pbItem.setString(small.absoluteString, forType: .fileURL)
pbWeb.writeObjects([pbItem]); let webSources = sources(pbWeb).first ?? []; pbWeb.releaseGlobally()
let pbFile = NSPasteboard.withUniqueName(); pbFile.writeObjects([small as NSURL]); let fileSources = sources(pbFile).first ?? []; pbFile.releaseGlobally()
expect(webSources.contains { if case .data = $0 { return true }; return false } && fileSources == [.file(small)], "browser drag files next to a link are snapshotted; plain file drops stay lazy")
Task.detached {   // a board link fails before any request, standing in for a pin link that fails offline
    let a = try? await ingest([board, .file(small)], into: f.deletingLastPathComponent())
    let b = try? await ingest([.file(small)], into: f.deletingLastPathComponent())
    let c = try? await ingest([board, .file(big)], into: f.deletingLastPathComponent())
    expect(a == nil && b != nil && c != nil, "a browser's small file next to a failed link isn't saved; on its own it is")
    done.signal()
}
done.wait()
EOF
if xcrun swiftc -swift-version 5 -target arm64-apple-macos26.0 "$t/main.swift" *+Bowtique.swift -o "$t/check" 2>"$t/build.log"; then
  "$t/check" "$t/rot6.jpg" "$t/undo" "$t/small.jpg" "$src" -folders "(\"$t/undo\")" 2>/dev/null || ok=0
else cat "$t/build.log"; ok=0; fi
[[ $ok == 1 ]] && echo PASS || { echo FAIL; exit 1; }
