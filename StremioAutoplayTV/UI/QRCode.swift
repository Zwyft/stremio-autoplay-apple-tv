import SwiftUI
import UIKit
import Observation
import CoreImage
import CoreImage.CIFilterBuiltins

enum QRCodeGenerator {
    private static let context = CIContext(options: [.useSoftwareRenderer: false])

    /// Draws an offline QR code for a Stremio device-link URL.
    static func image(from text: String, targetSize: CGFloat = 500) -> UIImage? {
        guard !text.isEmpty else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let longest = max(output.extent.width, output.extent.height)
        guard longest > 0 else { return nil }
        let scale = max(1, floor(targetSize / longest))
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cgImage = Self.context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

@MainActor
@Observable
final class QRLoginController {
    private(set) var code: String?
    private(set) var link: String?
    private(set) var image: UIImage?
    private(set) var status = ""
    private(set) var error: String?

    @ObservationIgnored private var task: Task<Void, Never>?

    func start(model: AppModel) {
        stop()
        task = Task { [weak self, weak model] in
            guard let self, let model else { return }
            await self.run(model: model)
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    private func run(model: AppModel) async {
        while !Task.isCancelled {
            code = nil
            link = nil
            image = nil
            error = nil
            status = "Getting a sign-in code…"
            do {
                let created = try await StremioAPI.createDeviceLink()
                if Task.isCancelled { return }
                code = created.code
                link = created.link
                let qrImage = await Task.detached(priority: .userInitiated) {
                    QRCodeGenerator.image(from: created.link)
                }.value
                if Task.isCancelled { return }
                image = qrImage
                status = "Waiting for you to approve on your phone…"
                let deadline = Date().addingTimeInterval(240)
                var approvedKey: String?
                var failures = 0
                while !Task.isCancelled && Date() < deadline {
                    try? await Task.sleep(nanoseconds: 2_500_000_000)
                    if Task.isCancelled { return }
                    do {
                        if let key = try await StremioAPI.readDeviceLinkAuthKey(code: created.code) {
                            approvedKey = key
                            break
                        }
                        failures = 0
                    } catch {
                        if Task.isCancelled { return }
                        failures += 1
                        if failures >= 3 {
                            self.error = error.localizedDescription
                            status = ""
                            return
                        }
                    }
                }
                if Task.isCancelled { return }
                if let key = approvedKey {
                    status = "Approved. Signing you in…"
                    error = nil
                    // Keep account loading alive after this view closes.
                    let signIn = Task { @MainActor in
                        await model.signIn(authKey: key)
                    }
                    await signIn.value
                    if model.isSignedIn { return }
                    if Task.isCancelled { return }
                    self.error = model.errorMessage ?? "Sign-in failed. Get a new code and try again."
                    status = ""
                    return
                }
                status = "Code expired. Getting a new code…"
            } catch {
                if Task.isCancelled { return }
                self.error = error.localizedDescription
                status = ""
                return
            }
        }
    }
}
