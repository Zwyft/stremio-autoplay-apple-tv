import SwiftUI
import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins

enum QRCodeGenerator {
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
        let context = CIContext(options: nil)
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
