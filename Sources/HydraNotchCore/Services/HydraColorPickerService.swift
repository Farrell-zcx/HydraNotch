import AppKit
import Combine
import Foundation

public enum HydraColorFormatter {
    public static func from(nsColor: NSColor) -> PickedColorInfo? {
        guard let srgb = nsColor.usingColorSpace(.sRGB) else { return nil }
        let r = Int(round(min(1.0, max(0.0, srgb.redComponent)) * 255.0))
        let g = Int(round(min(1.0, max(0.0, srgb.greenComponent)) * 255.0))
        let b = Int(round(min(1.0, max(0.0, srgb.blueComponent)) * 255.0))
        return PickedColorInfo(red: r, green: g, blue: b)
    }

    public static func makeSRGBBitmap(from image: NSImage) -> NSBitmapImageRep? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }
        let width = cg.width
        let height = cg.height
        guard width > 0, height > 0,
              let srgb = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: srgb,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let srgbCG = ctx.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: srgbCG)
    }

    public static func samplePixel(at normalizedPoint: CGPoint, in bitmap: NSBitmapImageRep) -> PickedColorInfo? {
        let w = bitmap.pixelsWide
        let h = bitmap.pixelsHigh
        guard w > 0, h > 0 else { return nil }
        let px = min(w - 1, max(0, Int(floor(normalizedPoint.x * CGFloat(w)))))
        let py = min(h - 1, max(0, Int(floor(normalizedPoint.y * CGFloat(h)))))
        guard let (r, g, b) = readRGBABytes(x: px, y: py, in: bitmap) else { return nil }
        return PickedColorInfo(red: r, green: g, blue: b)
    }

    // Samples an (2*radius + 1) x (2*radius + 1) grid of sRGB NSColors for a crisp 9x9 pixel loupe
    public static func sampleGrid(
        around normalizedPoint: CGPoint,
        in bitmap: NSBitmapImageRep,
        radius: Int = 4
    ) -> [[NSColor]] {
        let w = bitmap.pixelsWide
        let h = bitmap.pixelsHigh
        guard w > 0, h > 0 else { return [] }
        let cx = min(w - 1, max(0, Int(floor(normalizedPoint.x * CGFloat(w)))))
        let cy = min(h - 1, max(0, Int(floor(normalizedPoint.y * CGFloat(h)))))

        var rows: [[NSColor]] = []
        rows.reserveCapacity(radius * 2 + 1)
        for dy in -radius...radius {
            var row: [NSColor] = []
            row.reserveCapacity(radius * 2 + 1)
            let sy = min(h - 1, max(0, cy + dy))
            for dx in -radius...radius {
                let sx = min(w - 1, max(0, cx + dx))
                if let (r, g, b) = readRGBABytes(x: sx, y: sy, in: bitmap) {
                    row.append(NSColor(srgbRed: CGFloat(r) / 255.0, green: CGFloat(g) / 255.0, blue: CGFloat(b) / 255.0, alpha: 1.0))
                } else {
                    row.append(NSColor.black)
                }
            }
            rows.append(row)
        }
        return rows
    }

    private static func readRGBABytes(x: Int, y: Int, in bitmap: NSBitmapImageRep) -> (Int, Int, Int)? {
        if let data = bitmap.bitmapData, bitmap.bitsPerSample == 8, !bitmap.isPlanar {
            let bpp = max(3, bitmap.bitsPerPixel / 8)
            let offset = y * bitmap.bytesPerRow + x * bpp
            return (Int(data[offset]), Int(data[offset + 1]), Int(data[offset + 2]))
        }
        guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return nil }
        return (
            Int(round(min(1.0, max(0.0, color.redComponent)) * 255.0)),
            Int(round(min(1.0, max(0.0, color.greenComponent)) * 255.0)),
            Int(round(min(1.0, max(0.0, color.blueComponent)) * 255.0))
        )
    }
}

@MainActor
public final class HydraColorPickerService: ObservableObject {
    @Published public var lastPickedColor: PickedColorInfo?
    @Published public var recentColors: [PickedColorInfo] = []

    public var onColorPicked: ((PickedColorInfo) -> Void)?

    public init() {}

    public func pickScreenColor() {
        let sampler = NSColorSampler()
        sampler.show { [weak self] selected in
            guard let self = self, let color = selected,
                  let info = HydraColorFormatter.from(nsColor: color) else {
                return
            }
            Task { @MainActor in
                self.recordPickedColor(info, copyHex: true)
                self.onColorPicked?(info)
            }
        }
    }

    public func recordPickedColor(_ info: PickedColorInfo, copyHex: Bool = false) {
        lastPickedColor = info
        recentColors.removeAll { $0.hex == info.hex }
        recentColors.insert(info, at: 0)
        if recentColors.count > 8 {
            recentColors = Array(recentColors.prefix(8))
        }
        if copyHex {
            copyToPasteboard(info.hex)
        }
    }

    public func copyToPasteboard(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }
}
