// 把 qlmanage 渲染结果裁成圆角矩形(外部全透明)。
// 用法: swift mask_corner.swift <in.png> <out.png> <corner-radius-fraction>
import AppKit

let args = CommandLine.arguments
guard args.count >= 4,
      let src = NSImage(contentsOfFile: args[1]),
      let cg = src.cgImage(forProposedRect: nil, context: nil, hints: nil),
      let radius = Double(args[3]) else {
    FileHandle.standardError.write("mask_corner: bad args\n".data(using: .utf8)!)
    exit(1)
}
let w = cg.width, h = cg.height
let wf = CGFloat(w)
let inset = args.count >= 5 ? CGFloat(Double(args[4]) ?? 0) : 0
let body = wf * (1 - 2 * inset)
let r = CGFloat(radius) * body
guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                          bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(2) }
ctx.clear(CGRect(x: 0, y: 0, width: wf, height: wf))
let rect = CGRect(x: wf * inset, y: wf * inset, width: body, height: body)
ctx.addPath(CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil))
ctx.clip()
ctx.draw(cg, in: CGRect(x: 0, y: 0, width: wf, height: wf))
guard let masked = ctx.makeImage() else { exit(3) }
let rep = NSBitmapImageRep(cgImage: masked)
guard let png = rep.representation(using: .png, properties: [:]) else { exit(3) }
do { try png.write(to: URL(fileURLWithPath: args[2])) } catch { exit(4) }
