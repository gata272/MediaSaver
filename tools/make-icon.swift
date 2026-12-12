// Renders the 1024x1024 app icon at build time so no binary file lives in the repo.
// Design: ink media frame and vermilion down-arrow into a tray, on paper background.
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let cs = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                          bytesPerRow: 0, space: cs,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }
let S = CGFloat(size)
// paper background
ctx.setFillColor(red: 0.980, green: 0.973, blue: 0.957, alpha: 1)
ctx.fill(CGRect(x: 0, y: 0, width: S, height: S))
// media frame (ink rounded rectangle)
ctx.setStrokeColor(red: 0.110, green: 0.102, blue: 0.090, alpha: 1)
ctx.setLineWidth(S * 0.055)
let frame = CGRect(x: S * 0.20, y: S * 0.30, width: S * 0.60, height: S * 0.52)
ctx.addPath(CGPath(roundedRect: frame, cornerWidth: S * 0.07, cornerHeight: S * 0.07, transform: nil))
ctx.strokePath()
// sun dot inside the frame (ink)
ctx.setFillColor(red: 0.110, green: 0.102, blue: 0.090, alpha: 1)
ctx.fillEllipse(in: CGRect(x: S * 0.30, y: S * 0.66, width: S * 0.09, height: S * 0.09))
// vermilion down arrow into the tray
ctx.setStrokeColor(red: 0.780, green: 0.243, blue: 0.114, alpha: 1)
ctx.setLineWidth(S * 0.075)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
let arrow = CGMutablePath()
arrow.move(to: CGPoint(x: S * 0.50, y: S * 0.68))
arrow.addLine(to: CGPoint(x: S * 0.50, y: S * 0.40))
arrow.move(to: CGPoint(x: S * 0.38, y: S * 0.52))
arrow.addLine(to: CGPoint(x: S * 0.50, y: S * 0.39))
arrow.addLine(to: CGPoint(x: S * 0.62, y: S * 0.52))
ctx.addPath(arrow)
ctx.strokePath()
// tray line under the frame
let tray = CGMutablePath()
tray.move(to: CGPoint(x: S * 0.28, y: S * 0.20))
tray.addLine(to: CGPoint(x: S * 0.72, y: S * 0.20))
ctx.addPath(tray)
ctx.strokePath()

guard let img = ctx.makeImage() else { exit(1) }
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon-1024.png"
let url = URL(fileURLWithPath: out)
guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { exit(1) }
CGImageDestinationAddImage(dest, img, nil)
guard CGImageDestinationFinalize(dest) else { exit(1) }
print("wrote \(out)")
