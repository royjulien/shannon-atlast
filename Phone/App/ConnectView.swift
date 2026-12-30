import AVFoundation
import SwiftUI

/// The first screen: what this is, and the way to your Mac.
struct ConnectView: View {
    let link: MacLink
    @State private var scans = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 12)
            VoiceRing(mode: link.isConnecting ? .working : .loading).frame(maxWidth: 210, maxHeight: 210).aspectRatio(1, contentMode: .fit).frame(maxWidth: .infinity).accessibilityHidden(true)
            Spacer(minLength: 12)
            Text(link.isConnecting ? "Connecting to your Mac" : "Your chats, wherever you are").font(Ink.title(38, .largeTitle)).tracking(-0.4).lineSpacing(-10).fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(link.isConnecting ? "This takes a few seconds." : "Read them, answer, and start new ones. The work happens on your Mac.").foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true).padding(.top, 12)
            if let trouble = link.connectTrouble {
                Text(trouble).font(.callout).foregroundStyle(Ink.danger).fixedSize(horizontal: false, vertical: true).padding(.top, 20)
            }
            if !link.isConnecting {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: "laptopcomputer").accessibilityHidden(true)
                    Text("On your Mac, open Shannon’s Settings and press **iPhone**. A code comes up.\nNo Shannon there yet? It’s free at [royjulien.github.io/shannon-atlast](https://royjulien.github.io/shannon-atlast/).").font(.subheadline).lineSpacing(3).tint(Ink.text).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 28)
                Button { scans = true } label: { Label("Scan the Code", systemImage: "qrcode.viewfinder") }.buttonStyle(WideButton(isMain: true, height: 54)).padding(.top, 24)
                Button("See an Example First") { link.showExample() }.fontWeight(.semibold).foregroundStyle(Ink.muted).frame(maxWidth: .infinity, minHeight: 48).buttonStyle(.plain).padding(.top, 4)
            }
        }
        .padding(.horizontal, 28).padding(.bottom, 8)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Ink.page.ignoresSafeArea())
        .fullScreenCover(isPresented: $scans) { ScanView { code in scans = false; link.connect(to: code) } }
    }
}

/// The camera, looking for Shannon's square.
struct ScanView: View {
    let found: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var allowed = AVCaptureDevice.authorizationStatus(for: .video)

    var body: some View {
        NavigationStack {
            Group {
                if allowed == .authorized {
                    Camera(found: found).ignoresSafeArea()
                        .overlay(alignment: .bottom) {
                            Text("Point it at the square on your Mac").font(.callout.weight(.medium)).padding(.horizontal, 18).padding(.vertical, 12)
                                .glassEffect().padding(.bottom, 32)
                        }
                } else if allowed == .denied || allowed == .restricted {
                    ContentUnavailableView {
                        Text("Shannon can’t use the camera").font(Ink.title(22))
                    } description: { Text("It needs it once, to scan the code on your Mac.") } actions: {
                        Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } }
                            .buttonStyle(WideButton(isMain: true)).frame(maxWidth: 260)
                    }
                } else { Ink.page }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Ink.page.ignoresSafeArea())
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } } }
        }
        .task {
            guard allowed == .notDetermined else { return }
            allowed = await AVCaptureDevice.requestAccess(for: .video) ? .authorized : .denied
        }
    }

    private struct Camera: UIViewRepresentable {
        let found: (String) -> Void
        func makeUIView(context: Context) -> Eye { Eye(found: found) }
        func updateUIView(_ view: Eye, context: Context) {}
        static func dismantleUIView(_ view: Eye, coordinator: ()) { view.stop() }
    }

    private final class Eye: UIView, @preconcurrency AVCaptureMetadataOutputObjectsDelegate {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        private let session = AVCaptureSession()
        private let found: (String) -> Void
        private var isDone = false

        init(found: @escaping (String) -> Void) {
            self.found = found
            super.init(frame: .zero)
            guard let camera = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) else { return }
            session.addInput(input)
            let output = AVCaptureMetadataOutput()
            guard session.canAddOutput(output) else { return }
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            output.metadataObjectTypes = [.qr]
            let preview = layer as? AVCaptureVideoPreviewLayer
            preview?.session = session
            preview?.videoGravity = .resizeAspectFill
            nonisolated(unsafe) let session = session
            DispatchQueue.global(qos: .userInitiated).async { session.startRunning() }
        }
        required init?(coder: NSCoder) { fatalError() }

        func stop() {
            nonisolated(unsafe) let session = session
            DispatchQueue.global().async { session.stopRunning() }
        }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard !isDone, let text = objects.lazy.compactMap({ ($0 as? AVMetadataMachineReadableCodeObject)?.stringValue }).first(where: { Invite(link: $0) != nil }) else { return }
            isDone = true
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            found(text)
        }
    }
}
