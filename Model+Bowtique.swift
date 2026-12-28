import SwiftUI
import AppKit

// Model's import actions. Its import state lives in the class itself, since extensions can't hold stored properties.
extension Model {
    /// Opens a Pinterest search and keeps the window above the browser, so pins can be dragged straight in.
    func findOnPinterest(_ folder: URL?) {
        floating = true; target = folder
        var c = URLComponents(string: "https://www.pinterest.com/search/pins/")!
        c.queryItems = [URLQueryItem(name: "q", value: searchQuery(folder.map(niceName)))]
        if let u = c.url { NSWorkspace.shared.open(u) }
    }
    func paste() { importItems(sources(.general), nothing: "Nothing to paste. Copy a picture or a Pin link first.") }
    func drop() -> Bool {
        let items = sources(NSPasteboard(name: .drag))
        // plain files, such as a look a friend shared, keep their names and go to Shared with Me unless the window is pinned for a collection
        let files = items.compactMap { s -> URL? in if s.count == 1, case .file(let u) = s[0] { return u }; return nil }
        if !floating, !files.isEmpty, files.count == items.count { add(files); return true }
        importItems(items, nothing: "Couldn't read that drop. Try dragging the picture itself.")
        return !items.isEmpty
    }

    /// Saves the items one at a time, off the main thread, then reloads once.
    func importItems(_ items: [[Source]], nothing: String) {
        guard !items.isEmpty else { return show(Toast(title: nothing, seconds: 5)) }
        // the library lists files by their real path (/tmp is /private/tmp), so saved files must match it for the toast, Wear it and Undo
        let folder = (try? targetFolder.resourceValues(forKeys: [.canonicalPathKey]).canonicalPath).map { URL(filePath: $0, directoryHint: .isDirectory) } ?? targetFolder
        let name = niceName(folder)
        importing += items.count
        let previous = lastImport
        lastImport = Task { @MainActor in
            await previous?.value   // one batch at a time, so two quick drops can't both pass the duplicate check
            let (saved, dupes, failures) = await ingestAll(items, into: folder)
            self.importing -= items.count
            if !saved.isEmpty { self.reload() }
            let skipped = [dupes > 0 ? "\(dupes) already there" : nil, failures.isEmpty ? nil : "\(failures.count) couldn't be read"].compactMap { $0 }.joined(separator: " · ")
            if saved.count == 1, items.count == 1, let p = saved.first {
                let size = "\(p.width)×\(p.height)"
                let note = p.height > p.width ? "Tall phone image (\(size)) — may crop heavily on Mac" : p.width < 1280 ? "Low-res (\(size)) — may look soft on Retina" : nil
                self.show(Toast(title: "Added to \(name) 🎀", detail: note ?? size, file: p.url, stamp: fileStamp(p.url), warning: note != nil, seconds: note == nil ? 4.5 : 6))
            } else if !saved.isEmpty {
                self.show(Toast(title: "Added \(saved.count) look\(saved.count == 1 ? "" : "s") to \(name) 🎀", detail: skipped.isEmpty ? nil : skipped))
            } else if failures.isEmpty {
                self.show(Toast(title: "Already in \(name) 🎀", seconds: 2.5))
            } else {
                self.show(Toast(title: failures[0], detail: items.count > 1 ? skipped : nil, seconds: 6))
            }
        }
    }
    func show(_ t: Toast) {
        toast = t; hold(false)
        AccessibilityNotification.Announcement([t.title, t.detail].compactMap { $0 }.joined(separator: ". ")).post()
    }
    /// The toast waits while the pointer is on it, since it holds the only Undo.
    func hold(_ hovering: Bool) {
        toastTimer?.cancel()
        guard !hovering, let t = toast else { return }
        let w = DispatchWorkItem { [weak self] in self?.toast = nil }
        toastTimer = w
        DispatchQueue.main.asyncAfter(deadline: .now() + t.seconds, execute: w)
    }
    func wear(_ t: Theme) {
        toast = nil; hold(false)   // a button press ends the hover without the pointer leaving
        run { try apply(t) }
    }
    /// Undo for an import. A picture a desktop uses, or one Restore would put back, stays, and so does a file that isn't the one saved.
    func removeImport(_ t: Toast) {
        toast = nil; hold(false)
        guard let u = t.file else { return }
        do {
            if NSScreen.screens.contains(where: { wallpaper($0)?.path == u.path }) || walls.contains(where: { $0.key.hasSuffix("|" + u.path) || $0.value == u.path }) {
                throw ThemeError(text: "That picture is in use as a wallpaper. Restore your original look first, then delete it in Finder.")
            }
            guard let stamp = t.stamp, fileStamp(u) == stamp else {
                throw ThemeError(text: "That picture changed or moved after it was added, so Bowtique left it alone. Delete it in Finder if you want it gone.")
            }
            try FileManager.default.trashItem(at: u, resultingItemURL: nil)
        } catch { message = error.localizedDescription }
        reload()
    }
}
