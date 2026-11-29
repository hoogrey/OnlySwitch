import CoreGraphics
import Testing
@testable import AppFeature

struct DockPreviewImageInspectionTests {
    private func image(_ draw: (CGContext) -> Void) -> CGImage {
        let context = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 64,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        draw(context)
        return context.makeImage()!
    }

    @Test func transparentUniformAndVariedImages() {
        let transparent = image { _ in }
        let uniform = image { ctx in ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 16, height: 16)) }
        let varied = image { ctx in ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 16)) }
        #expect(DockPreviewImageInspection.classify(transparent) == .allTransparent)
        #expect(DockPreviewImageInspection.classify(uniform) == .uniform)
        #expect(DockPreviewImageInspection.classify(varied) == .varied)
    }
    @Test func oneVisiblePixelInLargeImageIsNotTransparent() {
        let context = CGContext(data: nil, width: 640, height: 400, bitsPerComponent: 8, bytesPerRow: 2560,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 17, y: 23, width: 1, height: 1))
        #expect(DockPreviewImageInspection.classify(context.makeImage()!) == .varied)
    }

}
