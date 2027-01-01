import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let rgb = CGColorSpaceCreateDeviceRGB()
func ink(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
  CGColor(red: r, green: g, blue: b, alpha: 1)
}
for base in [16, 32, 128, 256, 512] {
  for scale in 1...2 {
    let n = base * scale
    let c = CGContext(
      data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: rgb,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
    func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ color: CGColor)
    {
      c.addPath(
        CGPath(
          roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r,
          transform: nil))
      c.setFillColor(color)
      c.fillPath()
    }
    c.saveGState()
    c.addPath(
      CGPath(
        roundedRect: CGRect(x: 75, y: 75, width: 874, height: 874), cornerWidth: 198,
        cornerHeight: 198, transform: nil))
    c.clip()
    let grad = CGGradient(
      colorsSpace: rgb, colors: [ink(0.07, 0.65, 0.59), ink(0.01, 0.19, 0.24)] as CFArray,
      locations: [0, 1])!
    c.drawLinearGradient(
      grad, start: CGPoint(x: 220, y: 949), end: CGPoint(x: 720, y: 75),
      options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    c.restoreGState()
    let white = ink(0.99, 0.99, 0.95)
    let dark = ink(0.01, 0.32, 0.33)
    let mint = ink(0.59, 0.98, 0.77)
    box(249, 216, 457, 601, 53, white)
    box(317, 676, 315, 36, 16, dark)
    box(317, 582, 221, 36, 16, dark)
    box(317, 488, 145, 36, 16, dark)
    box(480, 253, 332, 249, 69, mint)
    c.setFillColor(mint)
    c.move(to: CGPoint(x: 550, y: 290))
    c.addLine(to: CGPoint(x: 550, y: 177))
    c.addLine(to: CGPoint(x: 674, y: 277))
    c.fillPath()
    for x in [546, 624, 702] { box(CGFloat(x), 355, 44, 44, 22, dark) }
    let out = URL(
      fileURLWithPath: ".build/Icon.iconset/icon_\(base)x\(base)\(scale == 2 ? "@2x" : "").png")
    let dest = CGImageDestinationCreateWithURL(
      out as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, c.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(dest))
  }
}

// Package the PNG representations as an ICNS file without requiring Xcode.
func chunk(_ type: String, _ body: Data) -> Data {
  var length = UInt32(body.count + 8).bigEndian
  return Data(type.utf8) + withUnsafeBytes(of: &length) { Data($0) } + body
}
let representations = [
  ("icp4", 16, ""), ("icp5", 32, ""), ("ic07", 128, ""), ("ic08", 256, ""),
  ("ic09", 512, ""), ("ic10", 512, "@2x"), ("ic11", 16, "@2x"), ("ic12", 32, "@2x"),
  ("ic13", 128, "@2x"), ("ic14", 256, "@2x"),
]
var icons = Data()
for (type, side, suffix) in representations {
  let path = ".build/Icon.iconset/icon_\(side)x\(side)\(suffix).png"
  icons += chunk(type, try Data(contentsOf: URL(fileURLWithPath: path)))
}
try chunk("icns", icons).write(to: URL(fileURLWithPath: ".build/PaperSide.icns"))
