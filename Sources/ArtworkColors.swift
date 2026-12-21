import Cocoa

struct AccentGradient: Equatable {
    let color1: NSColor
    let color2: NSColor
    let isLightBackground: Bool

    static let previewDark = AccentGradient(
        color1: NSColor(srgbRed: 0.14, green: 0.22, blue: 0.48, alpha: 1),
        color2: NSColor(srgbRed: 0.45, green: 0.14, blue: 0.36, alpha: 1),
        isLightBackground: false
    )

    static let previewLight = AccentGradient(
        color1: NSColor(srgbRed: 0.94, green: 0.87, blue: 0.72, alpha: 1),
        color2: NSColor(srgbRed: 0.76, green: 0.89, blue: 0.92, alpha: 1),
        isLightBackground: true
    )
}

struct AdaptivePalette {
    let brightText: NSColor
    let dimText: NSColor
    let noteColor: NSColor
    let progressColor: NSColor
    let borderColor: NSColor

    static let darkBackground = AdaptivePalette(
        brightText: NSColor(white: 1.0, alpha: 0.98),
        dimText: NSColor(white: 1.0, alpha: 0.36),
        noteColor: NSColor(white: 1.0, alpha: 0.75),
        progressColor: NSColor(white: 1.0, alpha: 0.34),
        borderColor: NSColor(white: 1.0, alpha: 0.18)
    )

    static let lightBackground = AdaptivePalette(
        brightText: NSColor(white: 0.06, alpha: 0.96),
        dimText: NSColor(white: 0.06, alpha: 0.36),
        noteColor: NSColor(white: 0.08, alpha: 0.78),
        progressColor: NSColor(white: 0.06, alpha: 0.38),
        borderColor: NSColor(white: 0.0, alpha: 0.15)
    )
}

enum AccentExtractor {
    static func relativeLuminance(_ color: NSColor) -> Double {
        let c = color.usingColorSpace(.sRGB) ?? color
        func linear(_ v: CGFloat) -> Double {
            let x = Double(max(0, min(1, v)))
            return x <= 0.04045 ? (x / 12.92) : pow((x + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(c.redComponent)
             + 0.7152 * linear(c.greenComponent)
             + 0.0722 * linear(c.blueComponent)
    }

    static func adaptivePalette(for gradient: AccentGradient?, backgroundMode: TouchBarBackgroundMode) -> AdaptivePalette {
        guard backgroundMode == .coverGradient, let g = gradient else {
            return .darkBackground
        }
        return g.isLightBackground ? .lightBackground : .darkBackground
    }

    static func extract(from image: NSImage) -> AccentGradient {
        let size = 32
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return .previewDark
        }
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        guard let ctx = CGContext(
            data: &pixels,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return .previewDark
        }
        ctx.interpolationQuality = .medium
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))

        struct Bucket {
            var rSum: Double = 0
            var gSum: Double = 0
            var bSum: Double = 0
            var weightSum: Double = 0
            var scoreSum: Double = 0
            var avgHue: Double = 0
            var count: Int = 0

            var color: NSColor {
                guard weightSum > 0 else { return .darkGray }
                return NSColor(
                    srgbRed: CGFloat(rSum / weightSum),
                    green: CGFloat(gSum / weightSum),
                    blue: CGFloat(bSum / weightSum),
                    alpha: 1
                )
            }
        }

        // 12 hue buckets (0...11) + 1 monochrome bucket (12)
        var buckets = [Bucket](repeating: Bucket(), count: 13)

        for i in stride(from: 0, to: pixels.count, by: 4) {
            let a = Double(pixels[i + 3]) / 255.0
            if a < 0.5 { continue }
            let r = min(1.0, Double(pixels[i]) / 255.0 / a)
            let g = min(1.0, Double(pixels[i + 1]) / 255.0 / a)
            let b = min(1.0, Double(pixels[i + 2]) / 255.0 / a)

            let maxC = max(r, max(g, b))
            let minC = min(r, min(g, b))
            let delta = maxC - minC
            let sat = maxC > 0 ? (delta / maxC) : 0

            var hue = 0.0
            if delta > 0.0001 {
                if maxC == r {
                    hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6)
                } else if maxC == g {
                    hue = (b - r) / delta + 2
                } else {
                    hue = (r - g) / delta + 4
                }
                hue /= 6.0
                if hue < 0 { hue += 1.0 }
            }

            let idx: Int
            let score: Double
            if sat < 0.14 {
                idx = 12
                score = 0.35
            } else {
                idx = min(11, Int(hue * 12.0))
                score = 0.55 + sat * 1.4
            }

            buckets[idx].rSum += r * score
            buckets[idx].gSum += g * score
            buckets[idx].bSum += b * score
            buckets[idx].weightSum += score
            buckets[idx].scoreSum += score
            buckets[idx].count += 1
            buckets[idx].avgHue = Double(idx) / 12.0
        }

        let sorted = buckets.enumerated()
            .filter { $0.element.count > 0 }
            .sorted { $0.element.scoreSum > $1.element.scoreSum }

        guard let first = sorted.first else {
            return .previewDark
        }

        let c1 = first.element.color
        var c2: NSColor?

        for candidate in sorted.dropFirst() {
            let candidateColor = candidate.element.color
            let rgbDist = colorDistance(c1, candidateColor)
            let hueDist: Double
            if first.offset < 12 && candidate.offset < 12 {
                let d = abs(first.element.avgHue - candidate.element.avgHue)
                hueDist = min(d, 1.0 - d)
            } else {
                hueDist = 0.5
            }
            if rgbDist >= 0.22 || hueDist >= 0.10 {
                c2 = candidateColor
                break
            }
        }

        if c2 == nil {
            c2 = derivedPartner(for: c1)
        }

        var finalC1 = c1
        var finalC2 = c2!

        let l1 = relativeLuminance(finalC1)
        let l2 = relativeLuminance(finalC2)
        let avgL = (l1 + l2) / 2.0
        let isLight = avgL > 0.38

        // Ensure both stops stay readable with the chosen adaptive text polarity.
        if isLight {
            finalC1 = ensureMinLuminance(finalC1, minL: 0.30)
            finalC2 = ensureMinLuminance(finalC2, minL: 0.30)
        } else {
            finalC1 = ensureMaxLuminance(finalC1, maxL: 0.42)
            finalC2 = ensureMaxLuminance(finalC2, maxL: 0.42)
        }

        return AccentGradient(color1: finalC1, color2: finalC2, isLightBackground: isLight)
    }

    private static func colorDistance(_ a: NSColor, _ b: NSColor) -> Double {
        let ca = a.usingColorSpace(.sRGB) ?? a
        let cb = b.usingColorSpace(.sRGB) ?? b
        let dr = Double(ca.redComponent - cb.redComponent)
        let dg = Double(ca.greenComponent - cb.greenComponent)
        let db = Double(ca.blueComponent - cb.blueComponent)
        return sqrt(dr * dr + dg * dg + db * db)
    }

    private static func derivedPartner(for color: NSColor) -> NSColor {
        let c = color.usingColorSpace(.sRGB) ?? color
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let newHue = (h + 0.08).truncatingRemainder(dividingBy: 1.0)
        let newBright = b > 0.55 ? max(0.25, b - 0.22) : min(0.85, b + 0.22)
        let newSat = min(1.0, max(0.15, s * 0.9))
        return NSColor(calibratedHue: newHue, saturation: newSat, brightness: newBright, alpha: 1)
    }

    private static func ensureMinLuminance(_ color: NSColor, minL: Double) -> NSColor {
        var c = color.usingColorSpace(.sRGB) ?? color
        var l = relativeLuminance(c)
        var step = 0
        while l < minL && step < 8 {
            c = c.blended(withFraction: 0.22, of: .white) ?? c
            l = relativeLuminance(c)
            step += 1
        }
        return c
    }

    private static func ensureMaxLuminance(_ color: NSColor, maxL: Double) -> NSColor {
        var c = color.usingColorSpace(.sRGB) ?? color
        var l = relativeLuminance(c)
        var step = 0
        while l > maxL && step < 8 {
            c = c.blended(withFraction: 0.22, of: .black) ?? c
            l = relativeLuminance(c)
            step += 1
        }
        return c
    }
}

final class ArtworkStore {
    private final class GradientBox: NSObject {
        let gradient: AccentGradient
        init(_ g: AccentGradient) { self.gradient = g }
    }

    private let cache = NSCache<NSString, GradientBox>()

    func gradient(for track: TrackInfo, source: String, completion: @escaping (AccentGradient?) -> Void) {
        let key = ((track.artworkURL?.isEmpty == false ? track.artworkURL! : nil)
            ?? "\(source)_\(track.id)_\(track.album)_\(track.artist)") as NSString

        if let cached = cache.object(forKey: key) {
            completion(cached.gradient)
            return
        }

        if let urlStr = track.artworkURL, let url = URL(string: urlStr) {
            URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
                var extracted: AccentGradient?
                if let data = data, let img = NSImage(data: data) {
                    extracted = AccentExtractor.extract(from: img)
                }
                DispatchQueue.main.async {
                    if let g = extracted { self?.cache.setObject(GradientBox(g), forKey: key) }
                    completion(extracted)
                }
            }.resume()
            return
        }

        if source == "Apple Music" {
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let img = self?.fetchAppleMusicArtwork()
                let extracted = img.map { AccentExtractor.extract(from: $0) }
                DispatchQueue.main.async {
                    if let g = extracted { self?.cache.setObject(GradientBox(g), forKey: key) }
                    completion(extracted)
                }
            }
            return
        }

        completion(nil)
    }

    private func fetchAppleMusicArtwork() -> NSImage? {
        let src = """
        tell application id "com.apple.Music"
            try
                return raw data of artwork 1 of current track
            on error
                return missing value
            end try
        end tell
        """
        guard let script = NSAppleScript(source: src) else { return nil }
        var err: NSDictionary?
        let desc = script.executeAndReturnError(&err)
        guard err == nil else { return nil }
        let data = desc.data
        guard !data.isEmpty else { return nil }
        return NSImage(data: data)
    }
}
