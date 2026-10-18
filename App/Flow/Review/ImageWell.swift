import SwiftUI
import FlowCore
import AppKit
import UniformTypeIdentifiers

/// Takes images by drop or by file panel, and shows what it holds.
///
/// A plan carries words. A picture is the fastest way to show a bug, a layout
/// or a screen that is wrong, so both the New Plan box and the comment box use
/// this one view.
struct ImageWell: View {

    @Binding var urls: [URL]
    var disabled = false

    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if urls.isEmpty {
                prompt
            } else {
                thumbnails
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(background)
        .overlay(border)
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            guard !disabled else { return false }
            load(providers)
            return true
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Images")
    }

    private var prompt: some View {
        HStack(spacing: 8) {
            Image(systemName: "photo.on.rectangle.angled")
                .foregroundStyle(.secondary)
            Text("Drop images here")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Choose…", action: choose)
                .controlSize(.small)
                .disabled(disabled)
        }
    }

    private var thumbnails: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(urls, id: \.self) { url in
                        Thumbnail(url: url, onRemove: { remove(url) }, disabled: disabled)
                    }
                }
                .padding(.vertical, 2)
            }
            HStack(spacing: 8) {
                Text("\(urls.count) image\(urls.count == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Add…", action: choose)
                    .controlSize(.small)
                    .disabled(disabled)
            }
        }
    }

    private var background: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(targeted ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.06))
    }

    private var border: some View {
        RoundedRectangle(cornerRadius: 8)
            .strokeBorder(
                targeted ? Color.accentColor : Color.secondary.opacity(0.3),
                style: StrokeStyle(lineWidth: 1, dash: urls.isEmpty ? [4, 3] : [])
            )
    }

    // MARK: Actions

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.png, .jpeg, .gif, .webP]
        panel.prompt = "Attach"
        guard panel.runModal() == .OK else { return }
        add(panel.urls)
    }

    /// A drop hands over one provider per file, each answering off the main
    /// actor, so the results are collected before the list changes.
    private func load(_ providers: [NSItemProvider]) {
        for provider in providers {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in add([url]) }
            }
        }
    }

    private func add(_ new: [URL]) {
        let images = new.filter(AttachmentStore.isImage)
        urls += images.filter { !urls.contains($0) }
    }

    private func remove(_ url: URL) {
        urls.removeAll { $0 == url }
    }
}

/// One picture, with a button to take it back out.
private struct Thumbnail: View {

    let url: URL
    let onRemove: () -> Void
    let disabled: Bool

    var body: some View {
        ZStack(alignment: .topTrailing) {
            ImageThumbnail(url: url, height: 62)
            if !disabled {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .black.opacity(0.6))
                }
                .buttonStyle(.plain)
                .padding(3)
                .accessibilityLabel("Remove \(url.lastPathComponent)")
            }
        }
    }
}

/// One picture on disk, drawn at a fixed height. Shared by the image well, the
/// drafting view and a comment card, so a picture looks the same everywhere.
struct ImageThumbnail: View {

    let url: URL
    var height: CGFloat = 62

    var body: some View {
        content
            .frame(width: height * 4 / 3, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(.secondary.opacity(0.25))
            )
            .help(url.lastPathComponent)
            .accessibilityLabel("Image \(url.lastPathComponent)")
    }

    @ViewBuilder
    private var content: some View {
        if let nsImage = NSImage(contentsOf: url) {
            Image(nsImage: nsImage)
                .resizable()
                .aspectRatio(contentMode: .fill)
        } else {
            Rectangle()
                .fill(.quaternary)
                .overlay(Image(systemName: "photo").foregroundStyle(.secondary))
        }
    }
}
