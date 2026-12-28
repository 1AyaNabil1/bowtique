import SwiftUI

extension View {
    /// The import UI: drop target and highlight, the pinned bar, progress and the toast.
    func importUI(_ m: Model) -> some View {
        self
            .overlay {
                if m.dropTargeted {
                    RoundedRectangle(cornerRadius: 16).fill(.ultraThinMaterial)
                        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(m.tint, style: StrokeStyle(lineWidth: 2, dash: [8, 6])).padding(10))
                        .overlay {
                            VStack(spacing: 6) {
                                Text(m.floating ? "Drop into \(niceName(m.targetFolder)) 🎀" : "Drop to add a look 🎀").font(.title2.weight(.semibold))
                                Text("Pinterest thumbnails are swapped for the biggest size Bowtique finds").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(8).allowsHitTesting(false).transition(.opacity)
                }
            }
            .safeAreaInset(edge: .top) {   // above the content rather than over the heading
                if m.floating {
                    HStack(spacing: 8) {
                        Image(systemName: "pin.fill").font(.caption)
                        Text("Pinned on top — drag pins or ⌘V for \(niceName(m.targetFolder))").font(.caption.weight(.medium))
                        Button("Done") { m.floating = false }.buttonStyle(.bordered).controlSize(.mini)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 6).background(.ultraThinMaterial, in: Capsule()).shadow(radius: 4, y: 2)
                    .padding(.top, 8).transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .overlay(alignment: .bottom) {
                VStack(spacing: 8) {
                    if m.importing > 0 {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(m.importing == 1 ? "Fetching the biggest size…" : "Importing \(m.importing) looks…").font(.callout)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 8).background(.regularMaterial, in: Capsule()).transition(.opacity)
                    }
                    if let t = m.toast {
                        HStack(spacing: 10) {
                            let look = t.file.flatMap { f in m.themes.first { $0.url.path == f.path } }   // nil until the reload has read the new picture
                            if t.file != nil {
                                Group {
                                    if let thumb = look?.thumb { Image(nsImage: thumb).resizable().scaledToFill() }
                                    else { Color.primary.opacity(0.08) }
                                }
                                .frame(width: 40, height: 26).clipShape(RoundedRectangle(cornerRadius: 5)).accessibilityHidden(true)
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(t.title).font(.callout.weight(.semibold))
                                if let d = t.detail { Text(d).font(.caption).foregroundStyle(t.warning ? .orange : .secondary) }
                            }
                            Spacer(minLength: 8)
                            if t.file != nil {
                                Button("Wear it") { if let look { m.wear(look) } }.buttonStyle(.borderedProminent).controlSize(.small).disabled(look == nil)
                                Button(t.warning ? "Remove" : "Undo") { m.removeImport(t) }.buttonStyle(.bordered).controlSize(.small)
                                    .help("Move this picture to the Trash")
                            }
                        }
                        .padding(.horizontal, 14).padding(.vertical, 10).frame(maxWidth: 560)
                        .background(.orange.opacity(t.warning ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 14))
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                        .shadow(radius: 8, y: 4).onHover { if m.toast?.id == t.id { m.hold($0) } }.transition(.move(edge: .bottom).combined(with: .opacity)).id(t.id)
                    }
                }.padding(14)
            }
            .animation(.spring(response: 0.28, dampingFraction: 0.85), value: [m.dropTargeted, m.floating, m.importing > 0, m.toast != nil])
            .onDrop(of: [.fileURL, .url, oldURLType, .html, .image, .plainText], isTargeted: Binding(get: { m.dropTargeted }, set: { m.dropTargeted = $0 })) { _ in m.drop() }
            .onDisappear { m.floating = false }
    }
}
