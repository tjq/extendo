import AppKit
import Combine
import SwiftUI
import CryptoKit

/// Window controller for the E2EE "Pair a device" flow on the Mac. Generates
/// a fresh 6-digit code, uploads the wrapped-key envelope to CloudKit, and
/// shows the code to the user with a 5-minute countdown. Deletes the envelope
/// on cancel, expiry, or window close so we never leave a live envelope
/// orphaned in iCloud.
final class PairingWindowController: NSWindowController, NSWindowDelegate {
    private let viewModel: PairingViewModel

    init(engine: CloudSyncEngine, primaryKey: SymmetricKey) {
        self.viewModel = PairingViewModel(engine: engine, primaryKey: primaryKey)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 420),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Pair a Device"
        window.center()
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: PairingView(viewModel: viewModel))

        super.init(window: window)
        window.delegate = self
        viewModel.start()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported for PairingWindowController")
    }

    func windowWillClose(_ notification: Notification) {
        viewModel.tearDown()
    }
}

@MainActor
final class PairingViewModel: ObservableObject {
    enum Status {
        case idle
        case uploading
        case live
        case expired
        case error(String)
    }

    @Published private(set) var code: String = "------"
    @Published private(set) var fingerprint: String
    @Published private(set) var status: Status = .idle
    @Published private(set) var remaining: TimeInterval = PairingEnvelope.defaultTTL

    private let engine: CloudSyncEngine
    private let primaryKey: SymmetricKey
    private var expiresAt: Date = .distantPast
    private var timer: Timer?
    private var tornDown: Bool = false

    init(engine: CloudSyncEngine, primaryKey: SymmetricKey) {
        self.engine = engine
        self.primaryKey = primaryKey
        self.fingerprint = CryptoVault.fingerprint(of: primaryKey)
    }

    /// Generates the first code and uploads the first envelope.
    func start() {
        generateAndUpload()
    }

    /// Regenerate the code and replace the envelope — bound to the
    /// "Generate a new code" button.
    func regenerate() {
        generateAndUpload()
    }

    /// Called from window-will-close. Cleans up the timer and removes the
    /// envelope from CloudKit so we don't leave a live wrapped key behind.
    func tearDown() {
        guard !tornDown else { return }
        tornDown = true
        timer?.invalidate()
        timer = nil
        Task { [engine] in
            try? await engine.deletePairingEnvelope()
        }
    }

    private func generateAndUpload() {
        let newCode = PairingEnvelope.generate6DigitCode()
        let envelope: PairingEnvelope
        do {
            envelope = try PairingEnvelope.make(
                primaryKey: primaryKey,
                code: newCode
            )
        } catch {
            status = .error("Couldn't generate envelope: \(error)")
            return
        }

        code = newCode
        expiresAt = envelope.expiresAt
        remaining = envelope.expiresAt.timeIntervalSinceNow
        status = .uploading
        restartTimer()

        Task { [weak self, engine] in
            do {
                try await engine.uploadPairingEnvelope(envelope)
                await MainActor.run {
                    guard let self = self, !self.tornDown else { return }
                    self.status = .live
                }
            } catch {
                await MainActor.run {
                    guard let self = self, !self.tornDown else { return }
                    self.status = .error("Couldn't upload envelope: \(error.localizedDescription)")
                }
            }
        }
    }

    private func restartTimer() {
        timer?.invalidate()
        let t = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tick()
            }
        }
        // RunLoop.common so it keeps firing while the window's title bar
        // is being dragged.
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        remaining = max(0, expiresAt.timeIntervalSinceNow)
        if remaining <= 0 {
            timer?.invalidate()
            timer = nil
            status = .expired
            Task { [engine] in
                try? await engine.deletePairingEnvelope()
            }
        }
    }
}

private struct PairingView: View {
    @ObservedObject var viewModel: PairingViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 4) {
                Text("Pair a Device")
                    .font(.title2.bold())
                Text("On your iPhone, open extendo → About → \"Pair this iPhone with your Mac\" and enter the code below.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }

            Text(formattedCode)
                .font(.system(size: 56, weight: .semibold, design: .monospaced))
                .tracking(8)
                .foregroundStyle(codeColor)
                .padding(.vertical, 8)

            statusRow

            Divider()

            VStack(spacing: 4) {
                Text("Key fingerprint")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(viewModel.fingerprint)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                Text("This should match the fingerprint shown on your iPhone after pairing.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .padding(.top, 2)
            }

            HStack(spacing: 12) {
                Button("Generate a new code") {
                    viewModel.regenerate()
                }
                .keyboardShortcut("r")
                Spacer()
                Button("Done") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
            .padding(.top, 4)
        }
        .padding(24)
        .frame(width: 460)
    }

    private var formattedCode: String {
        // Split as "123 456" for readability without changing the underlying
        // value the user actually types.
        let raw = viewModel.code
        guard raw.count == 6 else { return raw }
        let mid = raw.index(raw.startIndex, offsetBy: 3)
        return raw[..<mid] + " " + raw[mid...]
    }

    private var codeColor: Color {
        switch viewModel.status {
        case .expired, .error: return .secondary
        default: return .primary
        }
    }

    @ViewBuilder
    private var statusRow: some View {
        switch viewModel.status {
        case .idle, .uploading:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Uploading…").foregroundStyle(.secondary)
            }
        case .live:
            HStack(spacing: 8) {
                Image(systemName: "timer")
                    .foregroundStyle(.secondary)
                Text("Expires in \(formattedRemaining)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        case .expired:
            HStack(spacing: 8) {
                Image(systemName: "clock.arrow.circlepath")
                    .foregroundStyle(.orange)
                Text("Code expired — generate a new one")
                    .foregroundStyle(.orange)
            }
        case .error(let message):
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                Text(message)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            }
        }
    }

    private var formattedRemaining: String {
        let total = Int(viewModel.remaining.rounded(.up))
        let minutes = total / 60
        let seconds = total % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
}
