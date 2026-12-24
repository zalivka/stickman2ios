import CoreGraphics
import Foundation
import UIKit

enum OutroSlateRenderer {
    static let fps = 60
    static var defaultFrameCount: Int {
        AppSettings.defaultExportOutroSeconds * fps
    }

    private static let appIcon: UIImage = {
        guard let url = Bundle.main.url(forResource: "outro_app_icon", withExtension: "png", subdirectory: "chrome")
            ?? Bundle.main.url(forResource: "outro_app_icon", withExtension: "png")
        else {
            fatalError("OutroSlateRenderer missing chrome/outro_app_icon.png")
        }
        guard let data = try? Data(contentsOf: url),
              let image = UIImage(data: data)
        else {
            fatalError("OutroSlateRenderer unreadable chrome/outro_app_icon.png")
        }
        return image
    }()

    static func render(width: CGFloat, height: CGFloat) throws -> CGImage {
        if width <= 0 || height <= 0 {
            throw JpegWriteError.failed("OutroSlateRenderer invalid size \(width)x\(height)")
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: width, height: height)
        let renderer = UIGraphicsImageRenderer(size: size, format: format)

        let image = renderer.image { rendererCtx in
            let ctx = rendererCtx.cgContext
            UIColor(red: 48/255, green: 59/255, blue: 73/255, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))

            // Reference layouts: docs/monetization_assets/outro-{vertical,wide}.svg.
            let stacked = width <= height
            let page = stacked ? CGSize(width: 480, height: 640) : CGSize(width: 1280, height: 720)
            let iconRect = stacked ? CGRect(x: 22, y: 38, width: 436, height: 436)
                                   : CGRect(x: 22, y: 104, width: 512, height: 512)
            let maxIconOutputPixels: CGFloat = 768
            let scale = min(width / page.width, height / page.height, maxIconOutputPixels / iconRect.width)
            ctx.translateBy(x: (width - page.width * scale) / 2, y: (height - page.height * scale) / 2)
            ctx.scaleBy(x: scale, y: scale)
            ctx.interpolationQuality = .high
            appIcon.draw(in: iconRect)

            let creditSize: CGFloat = stacked ? 28 : 44
            let creditFont = UIFont(name: "ArialMT", size: creditSize) ?? .systemFont(ofSize: creditSize)
            let credit = NSAttributedString(string: "Made with", attributes: [
                .font: creditFont, .foregroundColor: UIColor.white
            ])
            let creditX = stacked ? (page.width - credit.size().width) / 2 : 524
            credit.draw(at: CGPoint(x: creditX, y: (stacked ? 54 : 238) - creditFont.ascender))

            let pointSize: CGFloat = stacked ? 61 : 100
            let font = UIFont(name: "Arial-BoldMT", size: pointSize) ?? .boldSystemFont(ofSize: pointSize)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font, .kern: -0.03 * pointSize, .foregroundColor: UIColor.white
            ]
            let first = NSAttributedString(string: "Drawing", attributes: attributes)
            let second = NSMutableAttributedString(string: "Cartoons ", attributes: attributes)
            var accent = attributes
            accent[.foregroundColor] = UIColor(red: 117/255, green: 218/255, blue: 1, alpha: 1)
            second.append(NSAttributedString(string: "PRO", attributes: accent))

            func draw(_ line: NSAttributedString, x: CGFloat, baseline: CGFloat) {
                let left = stacked ? (page.width - line.size().width) / 2 : x
                line.draw(at: CGPoint(x: left, y: baseline - font.ascender))
            }
            draw(first, x: 519, baseline: stacked ? 504 : 344)
            draw(second, x: 522, baseline: stacked ? 567 : 448)
        }

        guard let cgImage = image.cgImage else {
            throw JpegWriteError.failed("OutroSlateRenderer produced no CGImage")
        }
        return cgImage
    }
}
