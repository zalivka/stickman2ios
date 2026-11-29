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
            // bundled resource: a failure here ships broken, fires on first debug run
            fatalError("OutroSlateRenderer missing chrome/outro_app_icon.png")
        }
        guard let data = try? Data(contentsOf: url),
              let image = UIImage(data: data)
        else {
            // bundled resource: a failure here ships broken, fires on first debug run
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
            let w = size.width
            let h = size.height
            let s = min(w / 1280.0, h / 720.0)

            let bgColor = UIColor(red: 0.06, green: 0.07, blue: 0.09, alpha: 1.0)
            bgColor.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))

            // App Icon centered at 42% from top (matching 58% from bottom in 720p reference)
            let iconSize: CGFloat = 196 * s
            let iconCenterY = h * 0.42
            let iconRect = CGRect(
                x: (w - iconSize) / 2,
                y: iconCenterY - iconSize / 2,
                width: iconSize,
                height: iconSize
            )
            let cornerRadius = iconSize * 0.225
            let iconPath = UIBezierPath(roundedRect: iconRect, cornerRadius: cornerRadius)

            ctx.saveGState()
            iconPath.addClip()
            appIcon.draw(in: iconRect)
            ctx.restoreGState()

            ctx.saveGState()
            UIColor(white: 1.0, alpha: 0.18).setStroke()
            iconPath.lineWidth = max(1, 3 * s)
            iconPath.stroke()
            ctx.restoreGState()

            // "MADE WITH" at 66% from top (34% from bottom)
            drawCenteredText(
                "MADE WITH",
                font: UIFont.systemFont(ofSize: max(9, 22 * s), weight: .bold),
                color: UIColor(red: 1.0, green: 0.48, blue: 0.08, alpha: 1.0),
                centerY: h * 0.66,
                width: w,
                kern: 5.0 * s
            )

            // "Drawing Cartoons PRO" at 76% from top (24% from bottom)
            drawCenteredText(
                "Drawing Cartoons PRO",
                font: UIFont.systemFont(ofSize: max(16, 54 * s), weight: .heavy),
                color: .white,
                centerY: h * 0.76,
                width: w,
                kern: 0.5 * s
            )

            // Skeleton bone divider at 85.5% from top (14.5% from bottom)
            let boneY = h * 0.855
            let boneHalfLen: CGFloat = 95 * s
            let orange = UIColor(red: 1.0, green: 0.44, blue: 0.0, alpha: 0.9)
            ctx.saveGState()
            ctx.setStrokeColor(orange.cgColor)
            ctx.setLineWidth(max(1.5, 5 * s))
            ctx.move(to: CGPoint(x: w / 2 - boneHalfLen, y: boneY))
            ctx.addLine(to: CGPoint(x: w / 2 + boneHalfLen, y: boneY))
            ctx.strokePath()

            for x in [w / 2 - boneHalfLen, w / 2, w / 2 + boneHalfLen] {
                let r: CGFloat = ((x == w / 2) ? 6 : 8) * s
                let nodeRect = CGRect(x: x - r, y: boneY - r, width: r * 2, height: r * 2)
                ctx.setFillColor(bgColor.cgColor)
                ctx.fillEllipse(in: nodeRect)
                ctx.setStrokeColor(orange.cgColor)
                ctx.setLineWidth(max(1.2, 4 * s))
                ctx.strokeEllipse(in: nodeRect)
            }
            ctx.restoreGState()
        }

        guard let cgImage = image.cgImage else {
            throw JpegWriteError.failed("OutroSlateRenderer produced no CGImage")
        }
        return cgImage
    }

    private static func drawCenteredText(
        _ text: String,
        font: UIFont,
        color: UIColor,
        centerY: CGFloat,
        width: CGFloat,
        kern: CGFloat
    ) {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: style,
            .kern: kern
        ]
        let str = NSAttributedString(string: text, attributes: attrs)
        let size = str.size()
        let rect = CGRect(x: 0, y: centerY - size.height / 2, width: width, height: size.height)
        str.draw(in: rect)
    }
}
