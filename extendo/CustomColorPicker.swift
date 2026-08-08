#if os(macOS)
import SwiftUI
import AppKit

/// HSBA working representation for the in-app color picker. Kept as a plain
/// struct so slider edits don't lose hue information the way round-tripping
/// through RGB would (e.g. hue collapses to 0 at zero saturation).
struct HSBAColor: Equatable {
    var hue: Double        // 0–1
    var saturation: Double // 0–1
    var brightness: Double // 0–1
    var alpha: Double      // 0–1

    init(hue: Double, saturation: Double, brightness: Double, alpha: Double = 1) {
        self.hue = hue
        self.saturation = saturation
        self.brightness = brightness
        self.alpha = alpha
    }

    init(color: Color) {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? .black
        ns.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        hue = Double(h)
        saturation = Double(s)
        brightness = Double(b)
        alpha = Double(a)
    }

    var color: Color {
        Color(hue: hue, saturation: saturation, brightness: brightness, opacity: alpha)
    }

    /// Fully-saturated, fully-bright version of the current hue — the base
    /// layer of the saturation/brightness pad.
    var pureHue: Color {
        Color(hue: hue, saturation: 1, brightness: 1)
    }

    var hexString: String {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? .black
        return PopupColorHex.hexString(
            r: Double(ns.redComponent),
            g: Double(ns.greenComponent),
            b: Double(ns.blueComponent)
        )
    }
}

/// In-app replacement for the system `ColorPicker`: a swatch button that
/// opens a popover with a saturation/brightness pad, hue slider, optional
/// opacity slider, hex field, and preset swatches.
struct CustomColorPicker: View {
    @Binding var color: Color
    var supportsOpacity: Bool = false

    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            swatch
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            ColorPickerPopover(color: $color, supportsOpacity: supportsOpacity)
        }
    }

    private var swatch: some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(Color(nsColor: .separatorColor))
            .frame(width: 44, height: 24)
            .overlay(
                ZStack {
                    if supportsOpacity {
                        CheckerboardBackground(squareSize: 5)
                    }
                    Rectangle().fill(color)
                }
                .clipShape(RoundedRectangle(cornerRadius: 5))
                .padding(1)
            )
    }
}

/// Popover body. Works in HSBA internally and pushes each edit back out as
/// a SwiftUI `Color`.
struct ColorPickerPopover: View {
    @Binding var color: Color
    let supportsOpacity: Bool

    @State private var hsba: HSBAColor
    @State private var hexText: String

    init(color: Binding<Color>, supportsOpacity: Bool) {
        _color = color
        self.supportsOpacity = supportsOpacity
        let initial = HSBAColor(color: color.wrappedValue)
        _hsba = State(initialValue: initial)
        _hexText = State(initialValue: initial.hexString)
    }

    private static let presetHexes: [String] = [
        "#FFFFFF", "#C8C8C8", "#8E8E93", "#48484A", "#000000",
        "#FF3B30", "#FF9500", "#FFCC00", "#34C759", "#00C7BE",
        "#007AFF", "#5856D6", "#AF52DE", "#FF2D55", "#A2845E",
    ]

    var body: some View {
        VStack(spacing: 10) {
            SaturationBrightnessPad(hsba: $hsba)
                .frame(width: 220, height: 150)

            HueSlider(hue: $hsba.hue)
                .frame(width: 220, height: 14)

            if supportsOpacity {
                HStack(spacing: 8) {
                    AlphaSlider(hsba: $hsba)
                        .frame(height: 14)
                    Text("\(Int((hsba.alpha * 100).rounded()))%")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.secondary)
                        .frame(width: 36, alignment: .trailing)
                }
                .frame(width: 220)
            }

            // Preset swatches
            let columns = Array(repeating: GridItem(.fixed(18), spacing: 6), count: 10)
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(Self.presetHexes, id: \.self) { hex in
                    presetSwatch(hex: hex)
                }
            }
            .frame(width: 220)

            HStack(spacing: 8) {
                TextField("#RRGGBB", text: $hexText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(width: 90)
                    .onSubmit { applyHexText() }
                Spacer(minLength: 0)
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color(nsColor: .separatorColor))
                    .frame(width: 44, height: 20)
                    .overlay(
                        ZStack {
                            CheckerboardBackground(squareSize: 5)
                            Rectangle().fill(hsba.color)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                        .padding(1)
                    )
            }
            .frame(width: 220)
        }
        .padding(14)
        .onChange(of: hsba) { _, newValue in
            color = newValue.color
            hexText = newValue.hexString
        }
    }

    private func presetSwatch(hex: String) -> some View {
        let rgba = PopupColorHex.components(from: hex)!
        let swatchColor = Color(.sRGB, red: rgba.r, green: rgba.g, blue: rgba.b, opacity: 1)
        let isSelected = hsba.hexString == hex
        return Button {
            var next = HSBAColor(color: swatchColor)
            next.alpha = hsba.alpha
            hsba = next
        } label: {
            RoundedRectangle(cornerRadius: 4)
                .fill(swatchColor)
                .frame(width: 18, height: 18)
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(
                            isSelected ? Color.accentColor : Color.primary.opacity(0.2),
                            lineWidth: isSelected ? 2 : 0.5
                        )
                )
        }
        .buttonStyle(.plain)
    }

    private func applyHexText() {
        guard let rgba = PopupColorHex.components(from: hexText) else {
            hexText = hsba.hexString
            return
        }
        var next = HSBAColor(color: Color(.sRGB, red: rgba.r, green: rgba.g, blue: rgba.b, opacity: 1))
        next.alpha = hsba.alpha
        hsba = next
    }
}

// MARK: - Picker controls

/// 2D saturation (x) / brightness (y) pad with a draggable thumb.
private struct SaturationBrightnessPad: View {
    @Binding var hsba: HSBAColor

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Rectangle().fill(hsba.pureHue)
                LinearGradient(
                    colors: [.white, .white.opacity(0)],
                    startPoint: .leading, endPoint: .trailing
                )
                LinearGradient(
                    colors: [.black.opacity(0), .black],
                    startPoint: .top, endPoint: .bottom
                )
                thumb
                    .position(
                        x: hsba.saturation * geo.size.width,
                        y: (1 - hsba.brightness) * geo.size.height
                    )
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        hsba.saturation = (value.location.x / geo.size.width).clamped01
                        hsba.brightness = (1 - value.location.y / geo.size.height).clamped01
                    }
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color.primary.opacity(0.15), lineWidth: 0.5)
        )
    }

    private var thumb: some View {
        Circle()
            .stroke(.white, lineWidth: 2)
            .frame(width: 14, height: 14)
            .shadow(color: .black.opacity(0.4), radius: 1)
    }
}

/// Horizontal hue rainbow with a draggable thumb.
private struct HueSlider: View {
    @Binding var hue: Double

    private static let hueGradient = LinearGradient(
        colors: (0...6).map { Color(hue: Double($0) / 6.0, saturation: 1, brightness: 1) },
        startPoint: .leading, endPoint: .trailing
    )

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Capsule().fill(Self.hueGradient)
                sliderThumb(fill: Color(hue: hue, saturation: 1, brightness: 1))
                    .position(x: thumbX(in: geo.size), y: geo.size.height / 2)
            }
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        hue = ((value.location.x - geo.size.height / 2)
                               / (geo.size.width - geo.size.height)).clamped01
                    }
            )
        }
    }

    private func thumbX(in size: CGSize) -> CGFloat {
        // Keep the round thumb inside the capsule at both extremes.
        size.height / 2 + hue * (size.width - size.height)
    }
}

/// Opacity slider: checkerboard under a clear→opaque ramp of the current color.
private struct AlphaSlider: View {
    @Binding var hsba: HSBAColor

    var body: some View {
        GeometryReader { geo in
            ZStack {
                CheckerboardBackground(squareSize: 5)
                    .clipShape(Capsule())
                LinearGradient(
                    colors: [hsba.color.opacity(0), Color(hue: hsba.hue, saturation: hsba.saturation, brightness: hsba.brightness, opacity: 1)],
                    startPoint: .leading, endPoint: .trailing
                )
                .clipShape(Capsule())
                sliderThumb(fill: hsba.color)
                    .position(
                        x: geo.size.height / 2 + hsba.alpha * (geo.size.width - geo.size.height),
                        y: geo.size.height / 2
                    )
            }
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        hsba.alpha = ((value.location.x - geo.size.height / 2)
                                      / (geo.size.width - geo.size.height)).clamped01
                    }
            )
        }
    }
}

/// Shared round slider thumb.
private func sliderThumb(fill: Color) -> some View {
    Circle()
        .fill(fill)
        .overlay(Circle().stroke(.white, lineWidth: 2))
        .frame(width: 14, height: 14)
        .shadow(color: .black.opacity(0.4), radius: 1)
}

/// Gray checkerboard used behind translucent colors.
private struct CheckerboardBackground: View {
    let squareSize: CGFloat

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
            let cols = Int(ceil(size.width / squareSize))
            let rows = Int(ceil(size.height / squareSize))
            for row in 0..<rows {
                for col in 0..<cols where (row + col) % 2 == 0 {
                    let rect = CGRect(
                        x: CGFloat(col) * squareSize,
                        y: CGFloat(row) * squareSize,
                        width: squareSize,
                        height: squareSize
                    )
                    context.fill(Path(rect), with: .color(.gray.opacity(0.35)))
                }
            }
        }
    }
}

private extension CGFloat {
    var clamped01: Double { Double(Swift.max(0, Swift.min(1, self))) }
}
#endif // os(macOS)
