import SwiftUI
import AppKit
import CryptoKit
import UniformTypeIdentifiers

// MARK: Importing pictures dragged or pasted from Pinterest, a browser or Finder

/// Where imports go unless "Find on Pinterest" was clicked in a collection: Pictures/Bowtique/Pinterest, or the first custom folder.
func importFolder() -> URL {
    if let f = settings.stringArray(forKey: "folders")?.first { return URL(filePath: f, directoryHint: .isDirectory) }
    return picturesFolder.appending(path: "Pinterest")
}

/// "Cozy Vibes" becomes "Cozy Vibes desktop wallpaper aesthetic horizontal"; "horizontal" steers Pinterest towards pictures shaped like a Mac screen.
func searchQuery(_ name: String?) -> String {
    let seed = String(String.UnicodeScalarView((name ?? "").unicodeScalars.filter { CharacterSet.alphanumerics.union(.whitespaces).contains($0) })).trimmingCharacters(in: .whitespaces)
    let base = seed.isEmpty ? "cute aesthetic" : seed, low = base.lowercased()
    var words = [base]
    for (w, skip) in [("desktop", ["desktop", "macbook"]), ("wallpaper", ["wallpaper", "background"]), ("aesthetic", ["aesthetic"])] where !skip.contains(where: { low.contains($0) }) { words.append(w) }
    return (words + ["horizontal"]).joined(separator: " ")
}

/// One way to get a dropped or pasted picture. A browser drag offers several at once, tried best first.
enum Source: Equatable { case file(URL), web(URL), data(Data) }

/// Pinterest's grid drags carry only the pin link, under AppKit's old URL pasteboard type, so that type is accepted and read too.
let oldURLType = UTType(tag: "Apple URL pasteboard type", tagClass: UTTagClass(rawValue: "com.apple.nspboard-type"), conformingTo: .data) ?? .url

/// For each pasteboard item: the full-size Pinterest picture its HTML shows, its links, the file, then the bytes the browser handed over.
func sources(_ pb: NSPasteboard) -> [[Source]] {
    (pb.pasteboardItems ?? []).map { item in
        let file = item.string(forType: .fileURL).flatMap(URL.init(string:)).flatMap { $0.isFileURL ? $0 : nil }
        var s: [Source] = []
        let links = [item.string(forType: .html).flatMap(pinImage)] + [NSPasteboard.PasteboardType.URL, NSPasteboard.PasteboardType(oldURLType.identifier), .string].map { item.string(forType: $0).flatMap { URL(string: $0.trimmingCharacters(in: .whitespacesAndNewlines)) } }
        for case let u? in links where u.scheme?.lowercased() == "https" && !s.contains(.web(u)) { s.append(.web(u)) }
        if let file {   // after the links: a browser's file is the thumbnail; snapshot it now before the browser cleans up its temp file
            let v = !s.isEmpty ? try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]) : nil
            if v?.isRegularFile == true, (v?.fileSize ?? .max) <= 25 << 20, let d = try? Data(contentsOf: file) { s.append(.data(d)) }
            else { s.append(.file(file)) }
        }
        // with a file, the image on the pasteboard is Finder's icon for it, which must never become a look
        if file == nil, let t = item.types.first(where: { UTType($0.rawValue)?.conforms(to: .image) == true }), let d = item.data(forType: t) { s.append(.data(d)) }
        return s
    }.filter { !$0.isEmpty }
}

/// A pin's picture is a size ("originals", "236x"), three 2-letter folders and a 32-character hash. Avatars ("75x75_RS") and other art don't fit.
let pinPath = #"/(?:originals|[0-9]+x)/(?:[0-9a-f]{2}/){3}[0-9a-f]{32}\.(?:jpe?g|png|webp|gif)"#
let pinImageRegex = try! Regex(#"(?i)https://i\.pinimg\.com"# + pinPath)
let pinPathRegex = try! Regex("(?i)" + pinPath)
let pinMetaRegexes: [Regex<AnyRegexOutput>] = {
    let tag = #"(?:property|name)\s*=\s*["'](?:og:image|twitter:image(?::src)?)["']"#, content = #"content\s*=\s*["']([^"']+)["']"#
    return ["(?i)<meta[^>]+\(tag)[^>]+\(content)", "(?i)<meta[^>]+\(content)[^>]+\(tag)"].map { try! Regex($0) }
}()

/// A dragged Pinterest card is <a href="/pin/…"><img src="https://i.pinimg.com/…">; every size in its srcset shares one picture.
func pinImage(in html: String) -> URL? {
    html.firstMatch(of: pinImageRegex).flatMap { URL(string: String(html[$0.range])) }
}

/// Pinterest names a picture by a 32-character hash, the same in every size, so the file name catches repeats.
func pinStem(_ u: URL) -> String? {
    guard u.host?.lowercased() == "i.pinimg.com", u.path.wholeMatch(of: pinPathRegex) != nil else { return nil }
    return "pin_" + u.deletingPathExtension().lastPathComponent.lowercased()
}

/// Bigger versions of a Pinterest thumbnail, best first. The original's extension often differs from the preview's, so JPEG and PNG are both tried.
func candidates(_ u: URL) -> [URL] {
    guard pinStem(u) != nil, var c = URLComponents(url: u, resolvingAgainstBaseURL: false) else { return [u] }
    let parts = c.path.split(separator: "/").map(String.init), name = URL(filePath: parts.last ?? "")   // [size, a, b, c, hash.ext]
    func sized(_ size: String, _ ext: String) -> URL? {
        c.path = "/" + ([size] + parts.dropFirst().dropLast() + [name.deletingPathExtension().lastPathComponent + "." + ext]).joined(separator: "/")
        return c.url
    }
    let ext = name.pathExtension, small = (Int(parts[0].dropLast()) ?? .max) < 736   // "originals" isn't a size
    var seen = Set<String>()   // compared in lower case, but the URLs keep their spelling: paths can be case-sensitive
    return ([sized("originals", ext)] + ["jpg", "png"].filter { $0 != ext.lowercased() }.map { sized("originals", $0) } + [sized("1200x", "jpg"), small ? sized("736x", "jpg") : nil, u])
        .compactMap { $0 }.filter { seen.insert($0.absoluteString.lowercased()).inserted }
}

/// Bowtique only goes online to Pinterest, over https, so a pasted or redirected link can't reach other sites or the local network.
func allowed(_ u: URL?) -> Bool {
    guard let u, u.scheme?.lowercased() == "https", u.user == nil, u.port == nil, let h = u.host?.lowercased() else { return false }
    // shortcut: only these country domains are known; add one if a pasted Pinterest link is refused
    let pinterest = ["com", "ca", "co.uk", "com.au", "de", "fr", "es", "it", "jp", "com.mx", "pt", "ch", "at", "ie", "nz", "se", "dk", "cl", "ph", "co.kr", "ru"].map { "pinterest." + $0 }
    return h == "i.pinimg.com" || h == "pin.it" || pinterest.contains { h == $0 || h.hasSuffix("." + $0) }
}

/// Follows a redirect only to another allowed address (pin.it sends you on to pinterest.com).
final class Redirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(allowed(request.url) ? request : nil)
    }
}
let redirects = Redirects()
let web: URLSession = {
    let c = URLSessionConfiguration.ephemeral   // no cookies, cache or saved logins
    c.httpCookieAcceptPolicy = .never; c.httpShouldSetCookies = false; c.urlCache = nil; c.urlCredentialStorage = nil
    c.timeoutIntervalForRequest = 15; c.timeoutIntervalForResource = 60
    return URLSession(configuration: c)
}()

/// Streams the answer, so an oversized one is cut off as it arrives instead of filling memory or disk.
func fetch(_ u: URL, accept: String, limit: Int) async throws -> Data {
    guard allowed(u) else { throw ThemeError(text: "Bowtique only downloads from Pinterest. Drag the picture itself instead.") }
    var req = URLRequest(url: u)
    req.setValue(accept, forHTTPHeaderField: "Accept")
    let (bytes, response) = try await web.bytes(for: req, delegate: redirects)
    defer { bytes.task.cancel() }
    let status = (response as? HTTPURLResponse)?.statusCode
    if status == 429 { throw URLError(.resourceUnavailable) }   // rate limited: a URLError, so download() stops instead of trying more sizes
    guard status == 200 else { throw ThemeError(text: "Couldn't read that Pin. It may be private or deleted. Try dragging the picture itself.") }
    let tooLarge = ThemeError(text: "That download is too large (over \(limit >> 20) MB).")
    guard response.expectedContentLength <= limit else { throw tooLarge }
    var d = Data(capacity: max(0, Int(response.expectedContentLength)))
    for try await b in bytes { d.append(b); if d.count > limit { throw tooLarge } }
    return d
}

/// The picture a pin page shows, from its og:image tag. Pages run past 1 MB with the tag near the end.
func pinPicture(_ page: URL) async throws -> URL {
    let html = String(decoding: try await fetch(page, accept: "text/html", limit: 4 << 20), as: UTF8.self)
    for r in pinMetaRegexes {
        // every tag is checked, so an avatar in one doesn't hide the picture in the next
        for m in html.matches(of: r) {
            if let s = m.output[1].substring, let u = URL(string: String(s).replacing("&amp;", with: "&")), pinStem(u) != nil { return u }
        }
    }
    throw ThemeError(text: "Couldn't read that Pin link. Try dragging the picture itself.")
}

/// The biggest usable version Pinterest hands out. A missing, unreadable or oversized one is skipped; being offline or rate limited stops at once.
func download(_ u: URL) async throws -> Picture {
    var failure: Error = ThemeError(text: "Couldn't download that picture.")
    for c in candidates(u) {
        do {
            return try normalize(await fetch(c, accept: "image/png, image/jpeg, image/heic;q=0.9, image/webp;q=0.5", limit: 25 << 20), minSide: 300)
        } catch let e as URLError { throw e } catch { failure = error }
    }
    throw failure
}

struct Picture { let data: Data, ext: String, width: Int, height: Int }

/// Checks the bytes are a picture of a sensible size. JPEG, PNG and HEIC are kept as they are; WebP, TIFF, GIF and the rest become
/// PNG (if they may have transparency) or JPEG, because the library reads only those.
func normalize(_ d: Data, minSide: Int) throws -> Picture {
    guard let src = CGImageSourceCreateWithData(d as CFData, nil), let type = CGImageSourceGetType(src) as String?,
          CGImageSourceGetStatusAtIndex(src, 0) == .statusComplete,
          let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
          var w = p[kCGImagePropertyPixelWidth] as? Int, var h = p[kCGImagePropertyPixelHeight] as? Int
    else { throw ThemeError(text: "Couldn't find a picture in that.") }
    if p[kCGImagePropertyOrientation] as? Int ?? 1 >= 5 { swap(&w, &h) }   // stored sideways, shown upright
    guard min(w, h) >= minSide else { throw ThemeError(text: "That picture is only \(w)×\(h), too small for a wallpaper.") }
    guard w <= 100_000_000 / h else { throw ThemeError(text: "That picture is too large.") }   // decoding it would take gigabytes; h >= 1 here, and w * h could overflow
    if let ext = ["public.jpeg": "jpg", "public.png": "png", "public.heic": "heic"][type] { return Picture(data: d, ext: ext, width: w, height: h) }
    let opts = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: max(w, h)] as CFDictionary
    let out = NSMutableData()
    guard let img = CGImageSourceCreateThumbnailAtIndex(src, 0, opts) else { throw ThemeError(text: "Couldn't read that picture.") }
    let alpha = ![.none, .noneSkipFirst, .noneSkipLast].contains(img.alphaInfo)
    guard let dest = CGImageDestinationCreateWithData(out, (alpha ? UTType.png : .jpeg).identifier as CFString, 1, nil) else { throw ThemeError(text: "Couldn't convert that picture.") }
    CGImageDestinationAddImage(dest, img, alpha ? nil : [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
    guard CGImageDestinationFinalize(dest) else { throw ThemeError(text: "Couldn't convert that picture.") }
    return Picture(data: out as Data, ext: alpha ? "png" : "jpg", width: img.width, height: img.height)
}

enum Outcome { case saved(URL, width: Int, height: Int), duplicate(URL) }

func existing(_ stem: String, in folder: URL) -> URL? {
    ["jpg", "jpeg", "png", "heic"].map { folder.appending(path: "\(stem).\($0)") }.first { FileManager.default.fileExists(atPath: $0.path) }
}

func save(_ pic: Picture, stem: String?, into folder: URL) throws -> Outcome {
    let stem = stem ?? "drop_" + SHA256.hash(data: pic.data).prefix(8).map { String(format: "%02x", $0) }.joined()
    if let old = existing(stem, in: folder) { return .duplicate(old) }
    // only the Pinterest folder is made on demand, so it appears once it has a picture; a missing custom folder is an error
    if folder.path == picturesFolder.appending(path: "Pinterest").path { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    guard FileManager.default.fileExists(atPath: folder.path) else { throw ThemeError(text: "Bowtique can't find the folder \(folder.path).") }
    let url = folder.appending(path: "\(stem).\(pic.ext)")
    try pic.data.write(to: url, options: .atomic)   // the name comes from the picture, so even a race would write the same picture
    return .saved(url, width: pic.width, height: pic.height)
}

/// Tries an item's sources in order. A web link falls back to the bytes the browser gave, so a drag still works offline.
func ingest(_ sources: [Source], into folder: URL) async throws -> Outcome {
    var failure: Error?
    // a browser's file next to a link is its thumbnail, so it gets the web floor: offline, it mustn't stand in for the pin
    let fileFloor = sources.contains { if case .web = $0 { return true }; return false } ? 300 : 1
    for s in sources {
        do {
            switch s {
            case .file(let u):
                if (try? u.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { throw ThemeError(text: "That's a folder. Drop the pictures in it instead, or move it into Pictures → Bowtique to make a collection.") }
                return try save(normalize(Data(contentsOf: u, options: .mappedIfSafe), minSide: fileFloor), stem: nil, into: folder)
            case .data(let d): return try save(normalize(d, minSide: 300), stem: nil, into: folder)
            case .web(var u):
                // only a pin's picture, a pin.it link or a pin page goes online; a board, search page or avatar would be downloaded just to fail
                if allowed(u), pinStem(u) == nil {
                    let host = u.host?.lowercased(), path = u.pathComponents.map { $0.lowercased() }   // ["/", "pin", "<id>", …]
                    guard host == "pin.it" || (host != "i.pinimg.com" && path.count > 2 && path[1] == "pin" && path[2] != "create") else { throw ThemeError(text: "That isn't a single Pin. Open the Pin, then drag its picture here or paste its link.") }
                    u = try await pinPicture(u)
                }
                let stem = pinStem(u)
                if let stem, let old = existing(stem, in: folder) { return .duplicate(old) }
                return try save(await download(u), stem: stem, into: folder)
            }
        } catch { failure = failure ?? error }
    }
    throw failure ?? ThemeError(text: "Couldn't find a picture in that.")
}

/// One item at a time keeps memory and duplicate checks simple. Not on the main actor, so the window stays responsive.
func ingestAll(_ items: [[Source]], into folder: URL) async -> (saved: [(url: URL, width: Int, height: Int)], dupes: Int, failures: [String]) {
    var saved: [(url: URL, width: Int, height: Int)] = [], dupes = 0, failures: [String] = []
    for s in items {
        do {
            switch try await ingest(s, into: folder) {
            case .saved(let u, let w, let h): saved.append((u, w, h))
            case .duplicate: dupes += 1
            }
        } catch { failures.append(describe(error)) }
    }
    return (saved, dupes, failures)
}

func describe(_ e: Error) -> String {
    guard let u = e as? URLError else { return e.localizedDescription }
    return [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed].contains(u.code) ? "You're offline. Reconnect to fetch Pinterest links." : "Couldn't reach Pinterest. Try again in a moment."
}

/// `stamp` is the saved file's fileStamp, so Undo can tell it from a different file that has since taken its name.
struct Toast { let id = UUID(); var title: String, detail: String? = nil, file: URL? = nil, stamp: String? = nil, warning = false, seconds = 4.5 }

/// Which file is at this path right now: the same file keeps its device, inode, size and modification time. Nil if it can't be read.
func fileStamp(_ u: URL) -> String? {
    var s = stat()
    return lstat(u.path, &s) == 0 ? "\(s.st_dev) \(s.st_ino) \(s.st_size) \(s.st_mtimespec.tv_sec) \(s.st_mtimespec.tv_nsec)" : nil
}
