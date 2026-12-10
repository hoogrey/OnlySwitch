import CoreGraphics
import Foundation

enum DockPreviewImageInspection {
    enum Result: String { case allTransparent, uniform, varied }

    static func classify(_ image: CGImage) -> Result? {
        let width = image.width, height = image.height
        guard width > 0, height > 0, width <= 4_000_000 / height else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        if stride(from: 3, to: pixels.count, by: 4).allSatisfy({ pixels[$0] == 0 }) { return .allTransparent }
        let uniform = stride(from: 4, to: pixels.count, by: 4).allSatisfy { index in
            pixels[index] == pixels[0] && pixels[index + 1] == pixels[1] &&
                pixels[index + 2] == pixels[2] && pixels[index + 3] == pixels[3]
        }
        return uniform ? .uniform : .varied
    }
}
