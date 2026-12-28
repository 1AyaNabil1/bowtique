import SwiftUI
import AppKit
import Carbon.HIToolbox
import CryptoKit
import UniformTypeIdentifiers

// Bowtique: sets the wallpaper and macOS's own "Icon, widget & folder color" to match it. Nothing else.
// It goes online only to check GitHub for updates and to fetch a Pinterest picture you drop or paste.
let picturesFolder = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0].appending(path: "Bowtique")
let sharedFolder = picturesFolder.appending(path: "Shared with Me")
let settings = UserDefaults.standard
let backup = UserDefaults(suiteName: "bowtique.backup")!

/// Every folder inside Pictures/Bowtique is a collection. `defaults write io.github.1ayanabil1.bowtique folders -array <path> ...` uses other folders instead.
func collectionFolders() throws -> [URL] {
    if let f = settings.stringArray(forKey: "folders"), !f.isEmpty {
        return f.map { URL(filePath: $0, directoryHint: .isDirectory) } + (FileManager.default.fileExists(atPath: sharedFolder.path) ? [sharedFolder] : [])
    }
    return try FileManager.default.contentsOfDirectory(at: picturesFolder, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)
        .filter { try $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true }
        .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
}

/// First launch: copy the built-in pictures to Pictures/Bowtique. Wallpapers must not live inside the app, or moving it would break them.
/// Each picture is copied once, so one you delete stays deleted.
func installPictures() throws {
    let fm = FileManager.default
    guard settings.stringArray(forKey: "folders") == nil, let from = Bundle.main.resourceURL?.appending(path: "Themes"), fm.fileExists(atPath: from.path) else { return }
    var done = Set(settings.stringArray(forKey: "installed") ?? [])
    for c in try fm.contentsOfDirectory(atPath: from.path) where !c.hasPrefix(".") {
        for f in try fm.contentsOfDirectory(atPath: from.appending(path: c).path) where !f.hasPrefix(".") && !done.contains("\(c)/\(f)") {
            let to = picturesFolder.appending(path: c)
            try fm.createDirectory(at: to, withIntermediateDirectories: true)
            if !fm.fileExists(atPath: to.appending(path: f).path) { try fm.copyItem(at: from.appending(path: "\(c)/\(f)"), to: to.appending(path: f)) }
            done.insert("\(c)/\(f)")
        }
    }
    settings.set(done.sorted(), forKey: "installed")
}

/// Optional nicer names for files or folders, saved as the `names` setting.
func niceName(_ u: URL) -> String {
    let n = u.deletingPathExtension().lastPathComponent
    if let name = (settings.dictionary(forKey: "names") as? [String: String])?[n] { return name }
    // imported pictures are named by a hash, so show a short readable name instead
    for (p, label, hex) in [("pin_", "Pin ", 32), ("drop_", "Picture ", 16)] where n.hasPrefix(p) && n.count == p.count + hex && n.dropFirst(p.count).allSatisfy(\.isHexDigit) { return label + n.dropFirst(p.count).prefix(5) }
    return n.prefix(1).uppercased() + n.dropFirst()
}

let iconKeys = ["AppleIconAppearanceTheme", "AppleIconAppearanceTintColor", "AppleIconAppearanceCustomTintColor"]

struct ThemeError: LocalizedError { let text: String; var errorDescription: String? { text } }

/// How the icons, folders and widgets look. The picture stays the same, and the Mac's own Light or Dark Mode never changes.
enum Style: String, CaseIterable {
    case light = "Light", dark = "Dark", auto = "Match My Mac"
    static var current: Style {
        get {
            if let s = settings.string(forKey: "style").flatMap(Style.init) { return s }
            return ["TintedDark": .dark, "TintedAutomatic": .auto][pref(iconKeys[0]) ?? ""] ?? .light
        }
        set { settings.set(newValue.rawValue, forKey: "style") }
    }
    var iconTheme: (UInt32, String) { self == .light ? (7, "TintedLight") : self == .dark ? (8, "TintedDark") : (6, "TintedAutomatic") }
}

struct Theme: Identifiable, Equatable {
    let url: URL, thumb: NSImage, color: NSColor
    var id: URL { url }
    var name: String { niceName(url) }
    // the library makes a new thumbnail only when the file changes, so the same one means the same picture
    static func == (a: Theme, b: Theme) -> Bool { a.url == b.url && a.thumb === b.thumb }

    init?(_ url: URL) {
        let opts = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 640] as CFDictionary
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let img = CGImageSourceCreateThumbnailAtIndex(src, 0, opts) else { return nil }
        self.url = url; thumb = NSImage(cgImage: img, size: .zero); color = mainColor(img)
    }
}

struct Shelf: Identifiable, Equatable {
    let url: URL, themes: [Theme]
    var id: URL { url }
    var name: String { niceName(url) }
}

/// Reads all collections. Decoding 4K pictures is slow, so it runs on several cores and remembers pictures that haven't changed.
final class Library {
    private var cache: [String: Theme] = [:]
    func load() throws -> [Shelf] {
        try installPictures()
        let folders = try collectionFolders().map { d in
            (d, try FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles)
                .filter { ["png", "jpg", "jpeg", "heic"].contains($0.pathExtension.lowercased()) })
        }
        let files = folders.flatMap(\.1), lock = NSLock()
        let old = cache; var new: [String: Theme] = [:]
        func key(_ u: URL) -> String { "\(u.path)|\((try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970 ?? 0)" }
        DispatchQueue.concurrentPerform(iterations: files.count) { i in
            autoreleasepool {
                let k = key(files[i]), t = old[k] ?? Theme(files[i])
                lock.withLock { new[k] = t }
            }
        }
        cache = new
        return folders.map { d, fs in Shelf(url: d, themes: fs.compactMap { new[key($0)] }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) }
            .filter { !$0.themes.isEmpty }
    }
}

/// Writes a fresh JPEG with only the picture in it. Photos can carry the place they were taken, so nothing else is copied.
func cleanJPEG(_ from: URL, to: URL) throws {
    let opts = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 6016] as CFDictionary
    let bad = ThemeError(text: "Bowtique can't use \(from.lastPathComponent). Try a JPG, PNG or HEIC picture.")
    guard let src = CGImageSourceCreateWithURL(from as CFURL, nil), let img = CGImageSourceCreateThumbnailAtIndex(src, 0, opts) else { throw bad }
    let data = NSMutableData()
    guard let d = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { throw bad }
    CGImageDestinationAddImage(d, img, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
    guard CGImageDestinationFinalize(d) else { throw bad }
    try data.write(to: to, options: .atomic)
}

/// Adds pictures someone shared as looks. Never replaces a picture that's already there.
func importPictures(_ files: [URL]) throws {
    try FileManager.default.createDirectory(at: sharedFolder, withIntermediateDirectories: true)
    for f in files {
        let name = f.deletingPathExtension().lastPathComponent
        var to = sharedFolder.appending(path: name + ".jpg"), n = 2
        while FileManager.default.fileExists(atPath: to.path) { to = sharedFolder.appending(path: "\(name) \(n).jpg"); n += 1 }
        try cleanJPEG(f, to: to)
    }
}

/// What the Share button sends: the picture under its look's name.
struct SharedLook: Transferable {
    let theme: Theme
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .jpeg) { look in
            let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let f = dir.appending(path: look.theme.name.replacingOccurrences(of: "/", with: "-") + ".jpg")
            try cleanJPEG(look.theme.url, to: f)
            return SentTransferredFile(f)
        }
    }
}

/// The picture's strongest colour family. A plain average would turn pale pictures muddy.
func mainColor(_ img: CGImage) -> NSColor {
    let n = 160; var px = [UInt8](repeating: 0, count: n * n * 4)
    let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: n, height: n))
    var bins = [[Double]](repeating: [0, 0, 0, 0], count: 24)   // chroma weight, then weighted r g b
    for i in stride(from: 0, to: px.count, by: 4) {
        let c = px[i..<i + 3].map { Double($0) / 255 }, chroma = c.max()! - c.min()!
        guard chroma > 0.02 else { continue }
        let h = NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: 1).hueComponent
        // cream and beige are usually the paper behind the pattern, so the pattern's own color counts for more
        let paper = h > 0.05 && h < 0.19 && chroma / c.max()! < 0.4, w = paper ? chroma * 0.1 : chroma
        let b = Int(h * 24 + 0.5) % 24
        for (k, v) in [w, w * c[0], w * c[1], w * c[2]].enumerated() { bins[b][k] += v }
    }
    let near: [[Double]] = (0..<24).map { b in
        let left = bins[(b + 23) % 24], mid = bins[b], right = bins[(b + 1) % 24]
        return (0..<4).map { left[$0] + mid[$0] + right[$0] }
    }
    let top = near.max { $0[0] < $1[0] }!
    guard top[0] > 0 else { return NSColor(srgbRed: 0.6, green: 0.6, blue: 0.62, alpha: 1) }
    let c = NSColor(srgbRed: top[1] / top[0], green: top[2] / top[0], blue: top[3] / top[0], alpha: 1)
    // pale colors get a little stronger so icons stay readable, but near-greys stay grey
    return NSColor(colorSpace: .sRGB, hue: c.hueComponent, saturation: min(max(c.saturationComponent, min(0.30, c.saturationComponent * 2)), 0.75), brightness: max(c.brightnessComponent, 0.80), alpha: 1)
}

/// The settings object System Settings uses for the icon colour, so open apps recolour at once.
/// It is not public API: if a macOS update removes it, we write the same preferences and they show after logging out.
struct IconLook {
    static let other: UInt32 = 10
    let obj: NSObject
    init?() {
        guard let cls = NSClassFromString("SLSIconAppearanceConfiguration") as? NSObject.Type else { return nil }
        let fetch = NSSelectorFromString("fetchCurrentIconAppearanceConfiguration")
        guard cls.responds(to: fetch), let o = cls.perform(fetch)?.takeUnretainedValue() as? NSObject,
              ["iconAppearanceTheme", "setIconAppearanceTheme:", "iconTintColorName", "setIconTintColorName:", "setOtherIconTintColor:", "save"]
                .allSatisfy({ o.responds(to: NSSelectorFromString($0)) }) else { return nil }
        obj = o
    }
    func get(_ s: String) -> UInt32 {
        let q = NSSelectorFromString(s)
        return unsafeBitCast(obj.method(for: q), to: (@convention(c) (NSObject, Selector) -> UInt32).self)(obj, q)
    }
    func set(_ s: String, _ v: UInt32) {
        let q = NSSelectorFromString(s)
        unsafeBitCast(obj.method(for: q), to: (@convention(c) (NSObject, Selector, UInt32) -> Void).self)(obj, q, v)
    }
    func set(color: CGColor?) {
        let q = NSSelectorFromString("setOtherIconTintColor:")
        unsafeBitCast(obj.method(for: q), to: (@convention(c) (NSObject, Selector, CGColor?) -> Void).self)(obj, q, color)
    }
    func save() { obj.perform(NSSelectorFromString("save")) }
}

func pref(_ k: String) -> String? {
    CFPreferencesCopyValue(k as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? String
}
func setPref(_ k: String, _ v: String?) {
    CFPreferencesSetValue(k as CFString, v as CFString?, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
}
func syncPrefs() { CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) }

func colorFrom(_ s: String?) -> CGColor? {
    let v = (s ?? "").split(separator: " ").compactMap { Double($0) }
    return v.count == 4 ? CGColor(srgbRed: v[0], green: v[1], blue: v[2], alpha: v[3]) : nil
}
func screenID(_ s: NSScreen) -> String { "\(s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] ?? 0)" }

/// The picture on this display's desktop in view. macOS answers with the parent folder when that file is gone, so folders mean "unknown".
func wallpaper(_ s: NSScreen) -> URL? {
    var isDir: ObjCBool = false
    guard let u = NSWorkspace.shared.desktopImageURL(for: s), FileManager.default.fileExists(atPath: u.path, isDirectory: &isDir), !isDir.boolValue else { return nil }
    return u
}
// Backup: the icon color from before the first theme, and for each theme the picture it replaced ("display|theme" -> old picture),
// so every desktop can get its own old picture back.
// shortcut: the same theme on two desktops of one display remembers only the latest old picture; macOS has no public desktop ID to tell them apart
var walls: [String: String] {
    get { backup.dictionary(forKey: "walls") as? [String: String] ?? [:] }
    set { backup.set(newValue, forKey: "walls") }
}
var iconsThemed: Bool { backup.string(forKey: "applied") != nil }
var canRestoreNow: Bool { iconsThemed || NSScreen.screens.contains { s in wallpaper(s).map { walls[screenID(s) + "|" + $0.path] != nil } ?? false } }

func apply(_ t: Theme) throws {
    var w = walls
    for s in NSScreen.screens {
        guard let old = wallpaper(s), old.path != t.url.path else { continue }
        let id = screenID(s) + "|"
        w[id + t.url.path] = w[id + old.path] ?? old.path   // theme after theme keeps the real original
    }
    let fill: [NSWorkspace.DesktopImageOptionKey: Any] = [.imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue, .allowClipping: true]
    for s in NSScreen.screens { try NSWorkspace.shared.setDesktopImageURL(t.url, for: s, options: fill) }
    walls = w
    try applyColor(t)
}

func applyColor(_ t: Theme) throws {
    let look = IconLook()
    // back up unless the current color is one we set; a color picked in System Settings since then is the new original
    if !iconsThemed || backup.string(forKey: "applied") != pref(iconKeys[2]) {
        for k in iconKeys { backup.set(pref(k), forKey: k) }
        if let look { for k in ["iconAppearanceTheme", "iconTintColorName"] { backup.set(Int(look.get(k)), forKey: k) } }
    }
    let c = t.color, icon = Style.current.iconTheme
    if let look {
        look.set("setIconAppearanceTheme:", icon.0)
        look.set("setIconTintColorName:", IconLook.other)
        look.set(color: CGColor(srgbRed: c.redComponent, green: c.greenComponent, blue: c.blueComponent, alpha: 0.916))
        look.save()
    } else {
        setPref(iconKeys[0], icon.1)
        setPref(iconKeys[1], "Other")
        setPref(iconKeys[2], String(format: "%.6f %.6f %.6f 0.916000", c.redComponent, c.greenComponent, c.blueComponent))
    }
    syncPrefs()
    backup.set(pref(iconKeys[2]), forKey: "applied")
    if look == nil { throw ThemeError(text: "The wallpaper is set. The icon and folder color will change after you log out and back in.") }
}

/// Puts back the icon color, and the old picture on the desktop in view.
func restore() throws {
    if iconsThemed {
        if let look = IconLook(), backup.object(forKey: "iconTintColorName") != nil {
            look.set("setIconAppearanceTheme:", UInt32(backup.integer(forKey: "iconAppearanceTheme")))
            look.set("setIconTintColorName:", UInt32(backup.integer(forKey: "iconTintColorName")))
            look.set(color: colorFrom(backup.string(forKey: iconKeys[2])))
            look.save()
        }
        for k in iconKeys { setPref(k, backup.string(forKey: k)) }   // a setting that was absent becomes absent again
        syncPrefs()
        for k in iconKeys + ["iconAppearanceTheme", "iconTintColorName", "applied"] { backup.removeObject(forKey: k) }
    }
    for s in NSScreen.screens {
        // the entry stays, because the same theme can be on another desktop that still needs it
        guard let now = wallpaper(s), let old = walls[screenID(s) + "|" + now.path] else { continue }
        guard FileManager.default.fileExists(atPath: old) else {
            throw ThemeError(text: "Your icon color is back, but the old wallpaper was moved or deleted, so this one stays: \(old)")
        }
        try NSWorkspace.shared.setDesktopImageURL(URL(filePath: old), for: s, options: NSWorkspace.shared.desktopImageOptions(for: s) ?? [:])
    }
}

// a plain model object, because @State needs full Xcode and this builds with the command line tools
final class Model: ObservableObject {
    static let shared = Model()
    @Published var style = Style.current { didSet { Style.current = style; styleChanged() } }
    @Published var shelves: [Shelf] = []
    @Published var loading = true
    private let library = Library()
    private let queue = DispatchQueue(label: "pictures", qos: .userInitiated)
    var themes: [Theme] { shelves.flatMap(\.themes) }
    @Published var current: URL?
    @Published var canRestore = false
    @Published var matchDesktops = UserDefaults.standard.object(forKey: "matchDesktops") as? Bool ?? true {
        didSet { UserDefaults.standard.set(matchDesktops, forKey: "matchDesktops"); if matchDesktops { desktopChanged() } }
    }
    private var watcher: NSObjectProtocol?

    init() {
        watcher = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            // let the swipe finish before asking which picture is showing
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self?.desktopChanged() }
        }
    }
    func styleChanged() {
        guard iconsThemed, let t = themes.first(where: isOn) else { return }
        run { try applyColor(t) }
    }
    /// macOS has one icon color for the whole Mac, so follow the theme of whichever desktop is in view.
    func desktopChanged() {
        refreshCurrent()
        guard matchDesktops, iconsThemed, let t = themes.first(where: isOn) else { return }
        run { try applyColor(t) }
    }
    @Published var message: String?

    func isOn(_ t: Theme) -> Bool { t.url.path == current?.path }
    var tint: Color {
        guard let t = themes.first(where: isOn) else { return .pink }
        return Color(nsColor: t.color)
    }
    func run(_ work: () throws -> Void) {
        do { try work() } catch { message = error.localizedDescription }
        // macOS reports a new wallpaper about a second late
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { self.refreshCurrent() }
    }
    func refreshCurrent() {
        let now = NSScreen.main.flatMap(wallpaper), restorable = canRestoreNow
        if now != current { current = now }   // only real changes, as in reload()
        if restorable != canRestore { canRestore = restorable }
    }
    func reload() {
        queue.async { [library] in
            let result = Result { try library.load() }
            DispatchQueue.main.async {
                // every @Published assignment redraws the window, even an equal one, and this runs on each activation
                if self.loading { self.loading = false }
                switch result {
                case .success(let s): if s != self.shelves { self.shelves = s }
                case .failure(let e): self.shelves = []; self.message = "Bowtique can't read its pictures. If you said no when macOS asked, allow it in System Settings > Privacy & Security > Files and Folders.\n\n\(e.localizedDescription)"
                }
                self.refreshCurrent()
            }
        }
    }
    func add(_ files: [URL]) {
        // a picture dragged from a web page can arrive as a link, and Bowtique only goes online for updates
        guard files.allSatisfy(\.isFileURL) else { message = "Save the picture to your Mac first, then drop it here."; return }
        run { try importPictures(files) }
        reload()
    }
    func openPictures() {
        do { if let f = try collectionFolders().first { NSWorkspace.shared.open(settings.stringArray(forKey: "folders") == nil ? picturesFolder : f) } }
        catch { message = error.localizedDescription }
    }

    // Importing
    @Published var dropTargeted = false
    @Published var importing = 0
    @Published var toast: Toast?
    @Published var target: URL?   // the collection whose "Find on Pinterest" was clicked; drops go there until Done
    @Published var floating = false {
        didSet {
            guard floating != oldValue else { return }   // a second "Find on Pinterest" must not record .floating as the level to go back to
            if floating {
                pinned = NSApp.mainWindow ?? NSApp.windows.first(where: { $0.canBecomeMain && !($0 is KeyPanel) })   // Bowtique's own window, not every one of the app's
                levelBefore = pinned?.level ?? .normal
                pinned?.level = .floating
            } else { pinned?.level = levelBefore; pinned = nil; target = nil }
        }
    }
    weak var pinned: NSWindow?
    var levelBefore = NSWindow.Level.normal
    var targetFolder: URL { target ?? importFolder() }
    var toastTimer: DispatchWorkItem?   // used by Model+Bowtique.swift
    var lastImport: Task<Void, Never>?
}

struct Card: View {
    let theme: Theme, on: Bool
    var worn: Bool? = nil   // the quick picker highlights one look while you wear another
    var body: some View {
        let color = Color(nsColor: theme.color)
        VStack(alignment: .leading, spacing: 8) {
            Color.clear.aspectRatio(1.54, contentMode: .fit)
                .overlay { Image(nsImage: theme.thumb).resizable().scaledToFill() }
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(on ? color : Color.primary.opacity(0.12), lineWidth: on ? 4 : 1) }
            HStack {
                Image(systemName: "folder.fill").foregroundStyle(color)
                Text(theme.name).lineLimit(1)
                Spacer()
                if worn ?? on { Image(systemName: "checkmark.circle.fill").foregroundStyle(color) }
            }
        }.contentShape(Rectangle())
    }
}

struct ContentView: View {
    @ObservedObject var m: Model
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text("Pick a look for the desktop you're on").font(.title2.bold())
                Text("To style another desktop, switch to it, then click Bowtique in the Dock.").foregroundStyle(.secondary)
                if let hint = QuickPicker.hint { Text(hint).foregroundStyle(.secondary) }
                Picker("Icons and folders", selection: $m.style) { ForEach(Style.allCases, id: \.self) { Text($0.rawValue) } }
                    .pickerStyle(.segmented).fixedSize().padding(.top, 6)
                    .help("Your picture and your Mac's own Dark Mode setting stay as they are.")
                Toggle("Change icon and folder color when I switch desktops", isOn: $m.matchDesktops).padding(.top, 4)
                    .help("Works while Bowtique is open. You can close this window.")
                UpdateRow(u: Updater.shared)
            }.frame(maxWidth: .infinity, alignment: .leading).padding([.horizontal, .top], 22)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 18)], alignment: .leading, spacing: 18) {
                ForEach(m.shelves) { shelf in
                    Section {
                        ForEach(shelf.themes) { t in
                            Button { m.run { try apply(t) } } label: { Card(theme: t, on: m.isOn(t)) }
                                .buttonStyle(.plain)
                                .accessibilityLabel(t.name).accessibilityAddTraits(m.isOn(t) ? .isSelected : [])
                                .overlay(alignment: .topTrailing) {
                                    ShareLink(item: SharedLook(theme: t), preview: SharePreview(t.name, image: Image(nsImage: t.thumb))) { Image(systemName: "square.and.arrow.up").frame(width: 28, height: 28).background(.regularMaterial, in: Circle()) }
                                        .buttonStyle(.plain).padding(8)
                                        .accessibilityLabel("Share \(t.name)").help("Send this look to a friend. They drop it on their Bowtique window.")
                                }
                        }
                    } header: {
                        HStack {
                            Text(shelf.name).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                            Spacer()
                            Button { m.findOnPinterest(shelf.url) } label: { Label("Find on Pinterest", systemImage: "plus") }
                                .buttonStyle(.borderless).accessibilityLabel("Find \(shelf.name) wallpapers on Pinterest")
                                .help("Search Pinterest for \(shelf.name) wallpapers, then drag the ones you like into this window")
                        }.padding(.top, 10)
                    }
                }
            }.padding(22)
        }
        .overlay {
            if m.loading { ProgressView("Getting your looks ready…") }
            else if m.shelves.isEmpty {
                ContentUnavailableView("No pictures yet", systemImage: "photo", description: Text("Add a folder of pictures to Pictures > Bowtique, or drag pictures from Pinterest here."))
            }
        }
        .importUI(m)
        .background(m.tint.opacity(0.10))
        .toolbar {
            Button { m.findOnPinterest(nil) } label: { Label("Find on Pinterest", systemImage: "plus.circle") }
                .help("Search Pinterest for wallpapers, then drag the ones you like into this window or paste them with ⌘V")
            Button { m.openPictures() } label: { Label("Add Pictures", systemImage: "folder.badge.plus") }
                .help("Open the pictures folder. Any picture you put in a collection becomes a look.")
            Button { m.run(restore) } label: { Label("Restore My Original Look", systemImage: "arrow.uturn.backward") }
                .disabled(!m.canRestore).help("Bring back your old icon color, and the old wallpaper on this desktop")
        }
        .tint(m.tint)
        .frame(minWidth: 520, minHeight: 420)
        .onAppear { m.reload() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in m.reload() }
        .alert("Bowtique", isPresented: Binding(get: { m.message != nil }, set: { if !$0 { m.message = nil } })) {
            Button("OK") {}
        } message: { Text(m.message ?? "") }
    }
}

// MARK: Quick picker

/// Control-Option-Command-B opens a strip of looks over whatever you're doing. Works while Bowtique is running, even with its window closed.
final class QuickPicker: ObservableObject {
    static let shared = QuickPicker()
    static var hint: String? { shared.registered ? "Press ⌃⌥⌘B anywhere to change your look quickly." : nil }
    @Published var query = "" { didSet { index = 0 } }
    @Published var index = 0
    private(set) var registered = false
    private var key: EventHotKeyRef?, panel: KeyPanel?
    var found: [Theme] { Model.shared.themes.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) } }

    func register() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in QuickPicker.shared.toggle(); return noErr }, 1, &type, nil, nil)
        registered = RegisterEventHotKey(UInt32(kVK_ANSI_B), UInt32(controlKey | optionKey | cmdKey), EventHotKeyID(signature: 0x424F5754, id: 1), GetApplicationEventTarget(), 0, &key) == noErr
    }
    func toggle() {
        if let p = panel { panel = nil; p.close(); return }
        query = ""; index = found.firstIndex(where: Model.shared.isOn) ?? 0
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
        let size = NSSize(width: min(980, screen.visibleFrame.width - 40), height: 250)
        let p = KeyPanel(contentRect: NSRect(x: screen.frame.midX - size.width / 2, y: screen.visibleFrame.midY - size.height / 2, width: size.width, height: size.height),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .floating; p.isOpaque = false; p.backgroundColor = .clear; p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = NSHostingView(rootView: QuickView(q: self, m: Model.shared))
        p.onKey = { [weak self] in self?.press($0) }
        p.onLeave = { [weak self] in if self?.panel != nil { self?.toggle() } }
        panel = p; p.makeKeyAndOrderFront(nil)
    }
    func choose(_ t: Theme) { if panel != nil { toggle() }; Model.shared.run { try apply(t) } }
    private func press(_ e: NSEvent) {
        switch Int(e.keyCode) {
        case kVK_Escape: toggle()
        case kVK_LeftArrow: index = max(0, index - 1)
        case kVK_RightArrow: index = min(max(0, found.count - 1), index + 1)
        case kVK_UpArrow: Model.shared.style = .light
        case kVK_DownArrow: Model.shared.style = .dark
        case kVK_Return, kVK_ANSI_KeypadEnter: if found.indices.contains(index) { choose(found[index]) }
        case kVK_Delete: query = String(query.dropLast())
        default:
            if e.modifierFlags.isDisjoint(with: [.command, .control]), let c = e.characters, c.allSatisfy({ $0.isLetter || $0.isNumber || $0 == " " }) { query += c }
        }
    }
}
final class KeyPanel: NSPanel {
    var onKey: (NSEvent) -> Void = { _ in }, onLeave: () -> Void = {}
    override var canBecomeKey: Bool { true }
    override func sendEvent(_ e: NSEvent) { if e.type == .keyDown { onKey(e) } else { super.sendEvent(e) } }
    override func resignKey() { super.resignKey(); onLeave() }
}
struct QuickView: View {
    @ObservedObject var q: QuickPicker
    @ObservedObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(q.query.isEmpty ? "Type to search" : q.query).font(.title3.bold()).foregroundStyle(q.query.isEmpty ? .secondary : .primary)
                Spacer()
                Text("←→ choose   ↑ light icons   ↓ dark icons   ↩ wear it   esc close").foregroundStyle(.secondary)
            }
            if q.found.isEmpty { Text("No looks with that name").frame(maxWidth: .infinity, maxHeight: .infinity) }
            ScrollViewReader { r in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 14) {
                        ForEach(Array(q.found.enumerated()), id: \.element.id) { i, t in
                            Button { q.choose(t) } label: { Card(theme: t, on: i == q.index, worn: m.isOn(t)).frame(width: 210) }
                                .buttonStyle(.plain).accessibilityLabel(t.name).accessibilityAddTraits(i == q.index ? .isSelected : [])
                        }
                    }
                }
                .onAppear { if q.found.indices.contains(q.index) { r.scrollTo(q.found[q.index].id, anchor: .center) } }
                .onChange(of: q.index) { if q.found.indices.contains(q.index) { r.scrollTo(q.found[q.index].id, anchor: .center) } }
            }
        }
        .padding(18).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
        .tint(m.tint)
    }
}

// MARK: Updates

/// Published next to each release as update.json. The signature covers the version and the zip's checksum, so only the holder of the private key can make one.
struct Update: Codable {
    let version, sha256, signature: String
    static let key = "/7fyezxaUYunKEWHFT4+GQ0YGnxNiv5lT7pbhymue0E="
    var isGenuine: Bool {
        guard let k = Data(base64Encoded: Update.key), let s = Data(base64Encoded: signature), let pub = try? Curve25519.Signing.PublicKey(rawRepresentation: k) else { return false }
        return pub.isValidSignature(s, for: Data("bowtique\n\(version)\n\(sha256)".utf8))
    }
}
final class Updater: ObservableObject {
    static let shared = Updater()
    @Published var ready: Update?
    @Published var installing = false
    @Published var automatic = settings.object(forKey: "autoUpdate") as? Bool ?? true { didSet { settings.set(automatic, forKey: "autoUpdate"); if automatic { check() } } }
    private let feed = URL(string: settings.string(forKey: "updateFeed") ?? "https://github.com/1AyaNabil1/bowtique/releases/latest/download/")!
    private let web = URLSession(configuration: .ephemeral)
    private var timer: Timer?
    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"

    func start() {
        if automatic { check() }
        timer = .scheduledTimer(withTimeInterval: 86400, repeats: true) { [weak self] _ in if self?.automatic == true { self?.check() } }
    }
    /// Being offline is normal, so a failed check stays quiet and tries again tomorrow.
    func check() {
        web.dataTask(with: feed.appending(path: "update.json")) { data, _, _ in
            guard let data, let u = try? JSONDecoder().decode(Update.self, from: data), u.isGenuine,
                  u.version.compare(Updater.version, options: .numeric) == .orderedDescending else { return }
            DispatchQueue.main.async { self.ready = u }
        }.resume()
    }
    func install() {
        guard let u = ready, !installing else { return }
        installing = true
        web.downloadTask(with: feed.appending(path: "Bowtique.zip")) { file, _, error in
            let result = Result { try self.replace(with: file, u, error) }   // the download is deleted when this closure returns
            DispatchQueue.main.async {
                self.installing = false
                switch result {
                case .success: self.reopen()
                case .failure(let e): Model.shared.message = "The update didn't install, and nothing changed. \(e.localizedDescription)"
                }
            }
        }.resume()
    }
    private func replace(with file: URL?, _ u: Update, _ error: Error?) throws {
        guard let file else { throw error ?? ThemeError(text: "The download failed.") }
        let fm = FileManager.default, app = Bundle.main.bundleURL
        guard !app.path.contains("/AppTranslocation/"), fm.isWritableFile(atPath: app.deletingLastPathComponent().path) else {
            throw ThemeError(text: "Move Bowtique to your Applications folder, open it from there and try again.")
        }
        guard SHA256.hash(data: try Data(contentsOf: file)).map({ String(format: "%02x", $0) }).joined() == u.sha256 else { throw ThemeError(text: "The download was damaged.") }
        let dir = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? fm.removeItem(at: dir) }
        let unzip = try Process.run(URL(filePath: "/usr/bin/ditto"), arguments: ["-x", "-k", file.path, dir.path])
        unzip.waitUntilExit()
        let new = dir.appending(path: "Bowtique.app"), info = NSDictionary(contentsOf: new.appending(path: "Contents/Info.plist"))
        guard unzip.terminationStatus == 0, info?["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier, info?["CFBundleShortVersionString"] as? String == u.version else {
            throw ThemeError(text: "The download isn't the right app.")
        }
        _ = try fm.replaceItemAt(app, withItemAt: new, options: .usingNewMetadataOnly)   // or the old download's "from the internet" flag carries over and macOS blocks the update
    }
    private func reopen() {
        let p = Process(); p.executableURL = URL(filePath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 $0 2>/dev/null; do sleep 0.2; done; exec open \"$1\"", "\(getpid())", Bundle.main.bundleURL.path]
        do { try p.run(); NSApp.terminate(nil) } catch { Model.shared.message = "The update is in. Quit Bowtique and open it again to use it." }
    }
}
struct UpdateRow: View {
    @ObservedObject var u: Updater
    var body: some View {
        Toggle("Check for updates every day", isOn: $u.automatic).help("Asks GitHub for the newest version. Nothing about you is sent.")
        if let new = u.ready {
            HStack {
                Text("Bowtique \(new.version) is here 🎀").bold()
                Button(u.installing ? "Updating…" : "Update and Reopen") { u.install() }.disabled(u.installing).buttonStyle(.borderedProminent)
            }.padding(.top, 6)
        }
    }
}

struct BowtiqueApp: App {
    @NSApplicationDelegateAdaptor private var delegate: Delegate
    var body: some Scene {
        Window("Bowtique", id: "main") { ContentView(m: .shared) }.defaultSize(width: 780, height: 680)
            // nothing in the window takes text, so ⌘V can mean "import what I copied"
            .commands { CommandGroup(replacing: .pasteboard) { Button("Paste Image or Pin Link") { Model.shared.paste() }.keyboardShortcut("v") } }
    }
}
final class Delegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ n: Notification) { QuickPicker.shared.register() }
    func applicationDidFinishLaunching(_ n: Notification) { Updater.shared.start() }
    func applicationDidBecomeActive(_ n: Notification) {
        for w in NSApp.windows where !(w is KeyPanel) { w.collectionBehavior.insert(.moveToActiveSpace) }   // the window comes to the desktop you're on
    }
    // the shortcut and the color matching keep working with the window closed
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { false }
    func application(_ a: NSApplication, open files: [URL]) { Model.shared.add(files) }
}

// The same actions without the window, used by test.sh
let args = CommandLine.arguments
do {
    switch args.count > 1 ? args[1] : "" {
    case "--list":
        for t in try Library().load().flatMap(\.themes) { print(t.name, String(format: "%.3f %.3f %.3f", t.color.redComponent, t.color.greenComponent, t.color.blueComponent), separator: "\t") }
    case "--apply":
        _ = NSApplication.shared
        guard args.count > 2, let t = try Library().load().flatMap(\.themes).first(where: { $0.name.lowercased() == args[2].lowercased() }) else { throw ThemeError(text: "No theme with that name") }
        try apply(t)
    case "--import": try importPictures(args.dropFirst(2).map { URL(filePath: $0) })
    case "--import-pin":   // used by test-import.sh: Bowtique --import-pin <file or https link> -folders '("/some/folder")'
        guard args.count > 2, let u = args[2].lowercased().hasPrefix("https://") ? URL(string: args[2]) : URL(filePath: args[2]).absoluteURL else { throw ThemeError(text: "Give a file or an https link") }
        let pb = NSPasteboard.withUniqueName(), done = DispatchSemaphore(value: 0)
        pb.writeObjects([u as NSURL])
        let items = sources(pb)
        pb.releaseGlobally()
        Task.detached {
            do {
                switch try await ingest(items.first ?? [], into: importFolder()) {
                case .saved(let u, let w, let h): print("saved", u.lastPathComponent, w, h)
                case .duplicate(let u): print("duplicate", u.lastPathComponent)
                }
            } catch { print("failed:", describe(error)); exit(1) }
            done.signal()
        }
        done.wait()
    case "--restore": _ = NSApplication.shared; try restore()
    default: BowtiqueApp.main()
    }
} catch { FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8)); exit(1) }
