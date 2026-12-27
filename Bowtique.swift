import SwiftUI
import AppKit

// Bowtique: sets the wallpaper and macOS's own "Icon, widget & folder color" to match it. Nothing else.
let picturesFolder = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0].appending(path: "Bowtique")
let settings = UserDefaults.standard
let backup = UserDefaults(suiteName: "bowtique.backup")!

/// Every folder inside Pictures/Bowtique is a collection. `defaults write io.github.1ayanabil1.bowtique folders -array <path> ...` uses other folders instead.
func collectionFolders() throws -> [URL] {
    if let f = settings.stringArray(forKey: "folders"), !f.isEmpty { return f.map { URL(filePath: $0, directoryHint: .isDirectory) } }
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
    return (settings.dictionary(forKey: "names") as? [String: String])?[n] ?? n.prefix(1).uppercased() + n.dropFirst()
}

let iconKeys = ["AppleIconAppearanceTheme", "AppleIconAppearanceTintColor", "AppleIconAppearanceCustomTintColor"]

struct ThemeError: LocalizedError { let text: String; var errorDescription: String? { text } }

struct Theme: Identifiable {
    let url: URL, thumb: NSImage, color: NSColor
    var id: URL { url }
    var name: String { niceName(url) }

    init?(_ url: URL) {
        let opts = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 640] as CFDictionary
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let img = CGImageSourceCreateThumbnailAtIndex(src, 0, opts) else { return nil }
        self.url = url; thumb = NSImage(cgImage: img, size: .zero); color = mainColor(img)
    }
}

struct Shelf: Identifiable {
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
    static let other: UInt32 = 10, tintedLight: UInt32 = 7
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
    let c = t.color, tinted = pref(iconKeys[0])?.hasPrefix("Tinted") == true
    if let look {
        if !tinted { look.set("setIconAppearanceTheme:", IconLook.tintedLight) }
        look.set("setIconTintColorName:", IconLook.other)
        look.set(color: CGColor(srgbRed: c.redComponent, green: c.greenComponent, blue: c.blueComponent, alpha: 0.916))
        look.save()
    } else {
        if !tinted { setPref(iconKeys[0], "TintedLight") }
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
    /// macOS has one icon color for the whole Mac, so follow the theme of whichever desktop is in view.
    func desktopChanged() {
        refreshCurrent()
        guard matchDesktops, iconsThemed, let t = themes.first(where: isOn) else { return }
        do { try applyColor(t) } catch { message = error.localizedDescription }
        canRestore = canRestoreNow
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
        current = NSScreen.main.flatMap(wallpaper)
        canRestore = canRestoreNow
    }
    func reload() {
        queue.async { [library] in
            let result = Result { try library.load() }
            DispatchQueue.main.async {
                self.loading = false
                switch result {
                case .success(let s): self.shelves = s
                case .failure(let e): self.shelves = []; self.message = "Bowtique can't read its pictures. If you said no when macOS asked, allow it in System Settings > Privacy & Security > Files and Folders.\n\n\(e.localizedDescription)"
                }
                self.refreshCurrent()
            }
        }
    }
    func openPictures() {
        do { if let f = try collectionFolders().first { NSWorkspace.shared.open(settings.stringArray(forKey: "folders") == nil ? picturesFolder : f) } }
        catch { message = error.localizedDescription }
    }
}

struct Card: View {
    let theme: Theme, on: Bool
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
                if on { Image(systemName: "checkmark.circle.fill").foregroundStyle(color) }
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
                Toggle("Change icon and folder color when I switch desktops", isOn: $m.matchDesktops).padding(.top, 4)
                    .help("Works while Bowtique is open. You can close this window.")
            }.frame(maxWidth: .infinity, alignment: .leading).padding([.horizontal, .top], 22)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 18)], alignment: .leading, spacing: 18) {
                ForEach(m.shelves) { shelf in
                    Section {
                        ForEach(shelf.themes) { t in
                            Button { m.run { try apply(t) } } label: { Card(theme: t, on: m.isOn(t)) }
                                .buttonStyle(.plain)
                                .accessibilityLabel(t.name).accessibilityAddTraits(m.isOn(t) ? .isSelected : [])
                        }
                    } header: {
                        Text(shelf.name).font(.title3.bold()).padding(.top, 10).accessibilityAddTraits(.isHeader)
                    }
                }
            }.padding(22)
        }
        .overlay {
            if m.loading { ProgressView("Getting your looks ready…") }
            else if m.shelves.isEmpty {
                ContentUnavailableView("No pictures yet", systemImage: "photo", description: Text("Add a folder of pictures to Pictures > Bowtique."))
            }
        }
        .background(m.tint.opacity(0.10))
        .toolbar {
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

struct BowtiqueApp: App {
    @NSApplicationDelegateAdaptor private var delegate: Delegate
    private let model = Model()
    var body: some Scene { Window("Bowtique", id: "main") { ContentView(m: model) }.defaultSize(width: 780, height: 680) }
}
final class Delegate: NSObject, NSApplicationDelegate {
    func applicationDidBecomeActive(_ n: Notification) {
        for w in NSApp.windows { w.collectionBehavior.insert(.moveToActiveSpace) }   // the window comes to the desktop you're on
    }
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
    case "--restore": _ = NSApplication.shared; try restore()
    default: BowtiqueApp.main()
    }
} catch { FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8)); exit(1) }
