#if os(macOS)
import SwiftUI

/// Preview-only view that simulates the native macOS status bar menu appearance
struct NativeMenuPreview: View {
    let items: [String]
    let shortcuts: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header (disabled item style)
            Text("Clipboard History")
                .font(.system(size: 13))
                .foregroundColor(.secondary)
                .padding(.horizontal, 20)
                .padding(.vertical, 4)

            MenuDivider()

            // Clipboard items
            if items.isEmpty {
                Text("No items yet")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 4)
            } else {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    NativeMenuItemWithSubmenu(
                        title: formatClipboardItem(item, index: index, shortcut: shortcuts[safe: index] ?? "\(index + 1)")
                    )
                }
            }

            MenuDivider()

            // Clear history
            NativeMenuItem(title: "Clear History")

            MenuDivider()

            // Settings
            NativeMenuItem(title: "Settings...", shortcut: "⌘,")

            MenuDivider()

            // Quit
            NativeMenuItem(title: "Quit extendo", shortcut: "⌘Q")
        }
        .padding(.vertical, 4)
        .frame(width: 320)
        .background(VisualEffectBackground())
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color.primary.opacity(0.1), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
    }

    private func formatClipboardItem(_ item: String, index: Int, shortcut: String) -> String {
        let truncated = item.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n", with: " ")
        let maxLen = 40
        let text = truncated.count > maxLen ? String(truncated.prefix(maxLen)) + "..." : truncated
        return "⌘⌥\(shortcut): \(text)"
    }
}

struct NativeMenuItem: View {
    let title: String
    var shortcut: String? = nil
    var isDisabled: Bool = false

    @State private var isHovered = false

    var body: some View {
        HStack {
            Text(title)
                .font(.system(size: 13))
                .foregroundColor(isDisabled ? .secondary : .primary)
            Spacer()
            if let shortcut = shortcut {
                Text(shortcut)
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 4)
        .background(isHovered && !isDisabled ? Color.accentColor : Color.clear)
        .foregroundColor(isHovered && !isDisabled ? .white : .primary)
        .onHover { isHovered = $0 }
    }
}

struct NativeMenuItemWithSubmenu: View {
    let title: String

    @State private var isHovered = false
    @State private var showSubmenu = false

    var body: some View {
        HStack {
            Text(title)
                .font(.system(size: 13))
                .lineLimit(1)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(isHovered ? .white.opacity(0.7) : .secondary)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 4)
        .background(isHovered ? Color.accentColor : Color.clear)
        .foregroundColor(isHovered ? .white : .primary)
        .onHover { hovering in
            isHovered = hovering
            showSubmenu = hovering
        }
        .overlay(alignment: .topTrailing) {
            if showSubmenu {
                SubmenuPreview()
                    .offset(x: 200, y: -4)
            }
        }
    }
}

struct SubmenuPreview: View {
    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Remove from History")
                    .font(.system(size: 13))
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 4)
            .background(isHovered ? Color.accentColor : Color.clear)
            .foregroundColor(isHovered ? .white : .primary)
            .onHover { isHovered = $0 }
        }
        .padding(.vertical, 4)
        .frame(width: 180)
        .background(VisualEffectBackground())
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color.primary.opacity(0.1), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
    }
}

struct MenuDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.1))
            .frame(height: 1)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
    }
}

struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .menu
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

/// Full simulated macOS menu bar (status bar area)
struct SimulatedMenuBar: View {
    var isDark: Bool = false
    var showMenuOpen: Bool = false

    private var bgColor: Color {
        isDark ? Color(white: 0.15) : Color(white: 0.96)
    }

    private var fgColor: Color {
        isDark ? .white.opacity(0.85) : .black.opacity(0.85)
    }

    var body: some View {
        ZStack(alignment: .top) {
            // Menu bar
            HStack(spacing: 0) {
                // Left side - App menus
                HStack(spacing: 16) {
                    Image(systemName: "apple.logo")
                        .font(.system(size: 14, weight: .medium))
                    Text("Finder")
                        .font(.system(size: 13, weight: .semibold))
                    Text("File")
                        .font(.system(size: 13))
                    Text("Edit")
                        .font(.system(size: 13))
                    Text("View")
                        .font(.system(size: 13))
                }
                .padding(.leading, 16)

                Spacer()

                // Right side - Status items
                HStack(spacing: 14) {
                    // Third party apps
                    Image(systemName: "rectangle.on.rectangle")
                        .font(.system(size: 12))

                    // Our extendo icon (highlighted if menu open)
                    ZStack {
                        if showMenuOpen {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(isDark ? Color.white.opacity(0.2) : Color.black.opacity(0.1))
                                .frame(width: 28, height: 22)
                        }
                        ExtendoIcon()
                    }

                    // System icons
                    Image(systemName: "wifi")
                        .font(.system(size: 14))
                    Image(systemName: "battery.75")
                        .font(.system(size: 16))

                    // Control Center
                    Image(systemName: "switch.2")
                        .font(.system(size: 12))

                    // Clock
                    Text("Mon Feb 3  4:30 PM")
                        .font(.system(size: 13))
                }
                .padding(.trailing, 12)
            }
            .frame(height: 25)
            .background(bgColor)
            .foregroundColor(fgColor)

            // Dropdown menu (if shown)
            if showMenuOpen {
                NativeMenuPreview(
                    items: [
                        "https://github.com/openai/whisper",
                        "func calculateTotal(_ items: [Item]) -> Decimal",
                        "Meeting notes: Q4 planning",
                        "ssh-rsa AAAAB3NzaC1yc2EA...",
                        "SELECT * FROM users WHERE..."
                    ],
                    shortcuts: ["1", "2", "3", "4", "5"]
                )
                .offset(y: 25)
                .offset(x: 80) // Position under the icon
            }
        }
    }
}

/// Preview of the status bar icon in both light and dark modes
struct StatusBarIconPreview: View {
    var body: some View {
        VStack(spacing: 24) {
            // Icon detail
            VStack(spacing: 8) {
                Text("Icon Detail (2x)")
                    .font(.headline)

                HStack(spacing: 20) {
                    VStack {
                        ExtendoIcon()
                            .font(.system(size: 36, weight: .bold))
                            .foregroundColor(.black)
                            .frame(width: 44, height: 44)
                            .background(Color(white: 0.95))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        Text("Light")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    VStack {
                        ExtendoIcon()
                            .font(.system(size: 36, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 44, height: 44)
                            .background(Color(white: 0.2))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        Text("Dark")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .padding()
    }
}

struct ExtendoIcon: View {
    var body: some View {
        Text("e")
            .font(.system(size: 18, weight: .bold))
            .scaleEffect(x: 1.5, y: 1.0)
    }
}

// MARK: - Array Extension for Safe Subscript

private extension Array {
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

// MARK: - Previews

// `.previewText` is `#if DEBUG`-only on `ClipboardItem`, so the Release
// archive can't see these `#Preview` blocks.
#if DEBUG
#Preview("Status Bar Menu - Full") {
    VStack {
        NativeMenuPreview(
            items: [
                "https://github.com/openai/whisper",
                "func calculateTotal(_ items: [Item]) -> Decimal",
                "Meeting notes: Q4 planning - discuss roadmap priorities",
                "ssh-rsa AAAAB3NzaC1yc2EAAAADAQAB...",
                "SELECT * FROM users WHERE created_at > '2024-01-01'"
            ],
            shortcuts: ["1", "2", "3", "4", "5"]
        )
    }
    .padding(60)
    .background(Color(nsColor: .windowBackgroundColor).opacity(0.5))
}

#Preview("Status Bar Menu - Empty") {
    VStack {
        NativeMenuPreview(
            items: [],
            shortcuts: []
        )
    }
    .padding(60)
    .background(Color(nsColor: .windowBackgroundColor).opacity(0.5))
}

// MARK: - App Store Screenshot Sizes
// 16-inch MacBook Pro: 3456 x 2234 (scaled to 1728 x 1117 @2x)
// 13-inch MacBook: 2880 x 1800 (scaled to 1440 x 900 @2x)

private let appStore16inch = CGSize(width: 1728, height: 1117)
private let appStore13inch = CGSize(width: 1440, height: 900)

#Preview("App Store - Menu Dropdown (16-inch)") {
    AppStoreScreenshot(size: appStore16inch) {
        SimulatedMenuBar(isDark: false, showMenuOpen: true)
    }
}

#Preview("App Store - Menu Dropdown (13-inch)") {
    AppStoreScreenshot(size: appStore13inch) {
        SimulatedMenuBar(isDark: false, showMenuOpen: true)
    }
}

#Preview("App Store - Popup Panel (16-inch)") {
    AppStoreScreenshot(size: appStore16inch) {
        ClipboardPopupView(
            items: [
                .previewText("https://github.com/openai/whisper"),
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

#Preview("App Store - Settings (16-inch)") {
    AppStoreScreenshot(size: appStore16inch) {
        VStack {
            SettingsView()
                .background(Color(nsColor: .windowBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .shadow(color: .black.opacity(0.3), radius: 20, y: 10)
        }
    }
}

#Preview("Menu Bar Icon") {
    StatusBarIconPreview()
}

/// Container for App Store sized screenshots
struct AppStoreScreenshot<Content: View>: View {
    let size: CGSize
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack {
            // Desktop background gradient
            LinearGradient(
                colors: [
                    Color(red: 0.2, green: 0.4, blue: 0.6),
                    Color(red: 0.4, green: 0.2, blue: 0.5)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // Content centered
            content()
        }
        .frame(width: size.width, height: size.height)
    }
}
#endif // DEBUG
#endif // os(macOS)
