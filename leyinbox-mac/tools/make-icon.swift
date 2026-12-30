// 乐音盒 图标生成：1024² squircle 渐变 + 八分音符 + 声波环
// 用法：swift tools/make-icon.swift <out.png>
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon-1024.png"
let S: CGFloat = 1024
let radius: CGFloat = S * 0.2237   // macOS squircle 近似圆角

let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8,
                    bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

// 透明底 → 先铺满中性深炭（圆角外区域）
ctx.setFillColor(CGColor(red: 0.055, green: 0.055, blue: 0.07, alpha: 1))
ctx.fill(CGRect(x: 0, y: 0, width: S, height: S))

func squirclePath(inset: CGFloat = 0) -> CGPath {
    let r = radius - inset
    return CGPath(roundedRect: CGRect(x: inset, y: inset, width: S - 2 * inset, height: S - 2 * inset),
                  cornerWidth: r, cornerHeight: r, transform: nil)
}

ctx.saveGState()
ctx.addPath(squirclePath())
ctx.clip()

// 主渐变：左上深靛 → 右下紫罗兰
let grad = CGGradient(colorsSpace: cs,
                      colors: [CGColor(red: 0.145, green: 0.135, blue: 0.42, alpha: 1),
                               CGColor(red: 0.42, green: 0.24, blue: 0.82, alpha: 1)] as CFArray,
                      locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: S), end: CGPoint(x: S, y: 0), options: [])

// 顶部内高光
let hi = CGGradient(colorsSpace: cs,
                    colors: [CGColor(red: 1, green: 1, blue: 1, alpha: 0.16),
                             CGColor(red: 1, green: 1, blue: 1, alpha: 0)] as CFArray,
                    locations: [0, 1])!
ctx.drawLinearGradient(hi, start: CGPoint(x: 0, y: S), end: CGPoint(x: 0, y: S * 0.55), options: [])

// 声波环（音符背后，低透明度同心圆）
let ringCenter = CGPoint(x: S / 2, y: S * 0.5)
for (r, a) in [(CGFloat(250), 0.10), (CGFloat(330), 0.07), (CGFloat(410), 0.045)] {
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: a))
    ctx.setLineWidth(9)
    ctx.addEllipse(in: CGRect(x: ringCenter.x - r, y: ringCenter.y - r, width: 2 * r, height: 2 * r))
    ctx.strokePath()
}

// 八分音符路径（符头 + 符干 + 符尾）
func notePath() -> CGPath {
    let p = CGMutablePath()
    // 符头：旋转 -20° 的椭圆
    let head = CGRect(x: 352, y: 300, width: 190, height: 144)
    let t = CGAffineTransform(translationX: head.midX, y: head.midY)
        .rotated(by: -20 * .pi / 180)
        .translatedBy(x: -head.midX, y: -head.midY)
    p.addEllipse(in: head, transform: t)
    // 符干
    p.addRect(CGRect(x: 508, y: 372, width: 36, height: 330))
    // 符尾：从符干顶向右下的粗贝斯
    p.move(to: CGPoint(x: 544, y: 702))
    p.addCurve(to: CGPoint(x: 640, y: 470),
            control1: CGPoint(x: 610, y: 660), control2: CGPoint(x: 668, y: 560))
    p.addCurve(to: CGPoint(x: 596, y: 372),
            control1: CGPoint(x: 622, y: 410), control2: CGPoint(x: 610, y: 388))
    p.addCurve(to: CGPoint(x: 544, y: 452),
            control1: CGPoint(x: 585, y: 358), control2: CGPoint(x: 560, y: 402))
    p.closeSubpath()
    return p
}

// 发光：先带阴影描一遍
ctx.saveGState()
ctx.addPath(notePath())
ctx.setShadow(offset: .zero, blur: 46, color: CGColor(red: 0.55, green: 0.85, blue: 1, alpha: 0.55))
ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
ctx.drawPath(using: .fill)
ctx.restoreGState()
// 实体白音符
ctx.saveGState()
ctx.addPath(notePath())
ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
ctx.drawPath(using: .fill)
ctx.restoreGState()

ctx.restoreGState()  // squircle clip

// 圆角描边微光
ctx.saveGState()
ctx.addPath(squirclePath(inset: 1))
ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.10))
ctx.setLineWidth(2)
ctx.strokePath()
ctx.restoreGState()

// 写 PNG
guard let img = ctx.makeImage() else { fatalError("makeImage failed") }
let url = URL(fileURLWithPath: outPath)
guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
    fatalError("dest failed")
}
CGImageDestinationAddImage(dest, img, nil)
guard CGImageDestinationFinalize(dest) else { fatalError("finalize failed") }
print("wrote \(outPath)")