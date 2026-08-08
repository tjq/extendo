#if os(macOS)
import SwiftUI
import UniformTypeIdentifiers

/// Helper to export SwiftUI views as images
@MainActor
struct PreviewExporter {

    /// Exports a SwiftUI view to a PNG file
    static func export<V: View>(_ view: V, size: CGSize, to filename: String) {
        let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        renderer.scale = 2.0 // @2x for Retina

        if let image = renderer.nsImage {
            saveImage(image, filename: filename)
        }
    }

    private static func saveImage(_ image: NSImage, filename: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = filename

        if panel.runModal() == .OK, let url = panel.url {
            if let tiffData = image.tiffRepresentation,
               let bitmap = NSBitmapImageRep(data: tiffData),
               let pngData = bitmap.representation(using: .png, properties: [:]) {
                try? pngData.write(to: url)
                print("Saved to: \(url.path)")
            }
        }
    }
}

/// A preview wrapper with an export button
struct ExportablePreview<Content: View>: View {
    let name: String
    let size: CGSize
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            // Export toolbar
            HStack {
                Text(name)
                    .font(.headline)
                Spacer()
                Text("\(Int(size.width * 2)) × \(Int(size.height * 2))")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Button("Export PNG") {
                    exportImage()
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(8)
            .background(Color(nsColor: .controlBackgroundColor))

            // Preview content
            content()
                .frame(width: size.width, height: size.height)
        }
    }

    private func exportImage() {
        let view = content().frame(width: size.width, height: size.height)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2.0

        if let image = renderer.nsImage {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.png]
            panel.nameFieldStringValue = "\(name.replacingOccurrences(of: " ", with: "-")).png"

            if panel.runModal() == .OK, let url = panel.url {
                if let tiffData = image.tiffRepresentation,
                   let bitmap = NSBitmapImageRep(data: tiffData),
                   let pngData = bitmap.representation(using: .png, properties: [:]) {
                    try? pngData.write(to: url)
                }
            }
        }
    }
}

// MARK: - Exportable App Store Previews

// The #Preview macros reference `.previewText`, which is `#if DEBUG`-only.
// Without this gate the Release archive fails to compile.
#if DEBUG
#Preview("Export: Menu Dropdown 16-inch") {
    ExportablePreview(name: "Menu-Dropdown-16inch", size: CGSize(width: 1728, height: 1117)) {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.2, green: 0.4, blue: 0.6), Color(red: 0.4, green: 0.2, blue: 0.5)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            SimulatedMenuBar(isDark: false, showMenuOpen: true)
        }
    }
}

#Preview("Export: Popup 16-inch") {
    ExportablePreview(name: "Popup-16inch", size: CGSize(width: 1728, height: 1117)) {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.2, green: 0.4, blue: 0.6), Color(red: 0.4, green: 0.2, blue: 0.5)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            ClipboardPopupView(
                items: [
                    .previewText("https://github.com/tjq"),
                    .previewText("func calculateTotal(_ items: [Item]) -> Decimal"),
                    .previewText("Meeting notes: Q4 planning - discuss roadmap priorities"),
                    .previewText("ssh-rsa AAAAB3NzaC1yc2EAAAADAQAB..."),
                    .previewText("SELECT * FROM users WHERE created_at > '2024-01-01'"),
                ],
                selectedIndex: 1,
                searchQuery: "",
                blobDirectory: nil,
                onSearchChange: { _ in },
                onSelect: { _ in },
                onTogglePin: { _ in }
            )
        }
    }
}

#Preview("Export: Settings 16-inch") {
    ExportablePreview(name: "Settings-16inch", size: CGSize(width: 1728, height: 1117)) {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.2, green: 0.4, blue: 0.6), Color(red: 0.4, green: 0.2, blue: 0.5)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            VStack(spacing: 0) {
                HStack {
                    HStack(spacing: 8) {
                        Circle().fill(Color.red.opacity(0.9)).frame(width: 12, height: 12)
                        Circle().fill(Color.yellow.opacity(0.9)).frame(width: 12, height: 12)
                        Circle().fill(Color.green.opacity(0.9)).frame(width: 12, height: 12)
                    }
                    Spacer()
                    Text("Settings")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    HStack(spacing: 8) {
                        Circle().fill(Color.clear).frame(width: 12, height: 12)
                        Circle().fill(Color.clear).frame(width: 12, height: 12)
                        Circle().fill(Color.clear).frame(width: 12, height: 12)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(nsColor: .windowBackgroundColor))
                Divider()
                SettingsView()
            }
            .background(Color(nsColor: .windowBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .shadow(color: .black.opacity(0.3), radius: 20, y: 10)
        }
    }
}
#endif // DEBUG
#endif // os(macOS)
