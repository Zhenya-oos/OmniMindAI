import SwiftUI
import UIKit
import SwiftMath

/// Native offline LaTeX rasterization; cache only bounded images. Unsupported
/// markup is shown literally rather than silently dropped.
@MainActor
private enum FormulaImageCache {
    static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>(); c.countLimit = 160; c.totalCostLimit = 12 * 1024 * 1024; return c
    }()
    static func image(_ latex: String, size: CGFloat, display: Bool) -> UIImage? {
        guard latex.count <= 2000 else { return nil }
        let key = "\(size)|\(display)|\(latex)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let label = MTMathUILabel()
        label.fontSize = size
        label.labelMode = display ? .display : .text
        label.textColor = .white
        label.textAlignment = .left
        label.displayErrorInline = false
        label.backgroundColor = .clear
        label.latex = latex
        guard label.error == nil else { return nil }
        let natural = label.intrinsicContentSize
        guard natural.width.isFinite, natural.height.isFinite, natural.width > 0, natural.height > 0, natural.width < 2200, natural.height < 500 else { return nil }
        let dimensions = CGSize(width: ceil(natural.width)+(display ? 4 : 0), height: ceil(natural.height)+4)
        label.frame = CGRect(origin: .zero, size: dimensions)
        label.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat(); format.scale = 2; format.opaque = false
        // SwiftMath lays out glyphs in a bottom-left coordinate system. Calling
        // draw directly skips the flipped view-layer transform. Apply it once.
        let image = UIGraphicsImageRenderer(size: dimensions, format: format).image { renderer in
            let context = renderer.cgContext
            context.saveGState()
            context.translateBy(x: 0, y: dimensions.height)
            context.scaleBy(x: 1, y: -1)
            label.draw(label.bounds)
            context.restoreGState()
        }
        cache.setObject(image, forKey: key, cost: Int(dimensions.width * dimensions.height * 16))
        return image
    }
}

@MainActor
struct MathTextView: View {
    let source: String
    let fontSize: CGFloat
    let markdown: (String) -> AttributedString
    var body: some View {
        let parts = MathMarkup.split(source)
        // Accumulate inline formulas as Text attachments to keep normal line wrapping.
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(groups(parts).enumerated()), id: \.offset) { _, group in
                if group.count == 1, case .formula(let value, display: true) = group[0] {
                    if let image = FormulaImageCache.image(value, size: fontSize + 2, display: true) {
                        ScrollView(.horizontal, showsIndicators: true) {
                            Image(uiImage: image).accessibilityLabel(Text(value))
                        }.frame(height: image.size.height)
                    } else { Text(verbatim: "$$" + value + "$$").textSelection(.enabled) }
                } else {
                    inline(group).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
    private func groups(_ parts: [MathMarkup.Part]) -> [[MathMarkup.Part]] {
        var result: [[MathMarkup.Part]] = [], inline: [MathMarkup.Part] = []
        for p in parts {
            if case .formula(_, display: true) = p {
                if !inline.isEmpty { appendInline(inline, to: &result); inline = [] }; result.append([p])
            } else { inline.append(p) }
        }
        if !inline.isEmpty { appendInline(inline, to: &result) }; return result
    }
    private func appendInline(_ parts: [MathMarkup.Part], to result: inout [[MathMarkup.Part]]) {
        var cleaned = parts
        if case .text(let s) = cleaned.first { cleaned[0] = .text(s.replacingOccurrences(of: #"^\s*\n"#, with: "", options: .regularExpression)) }
        if case .text(let s) = cleaned.last { cleaned[cleaned.count - 1] = .text(s.replacingOccurrences(of: #"\n\s*$"#, with: "", options: .regularExpression)) }
        if cleaned.contains(where: { if case .text(let s) = $0 { return !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }; return true }) { result.append(cleaned) }
    }
    private func inline(_ parts: [MathMarkup.Part]) -> Text {
        parts.reduce(Text("")) { acc, part in
            switch part {
            case .text(let s): return acc + Text(markdown(s))
            case .formula(let s, _):
                if let image = FormulaImageCache.image(s, size: fontSize, display: false) {
                    return acc + Text(Image(uiImage: image)).baselineOffset(-2)
                }
                return acc + Text(verbatim: "$" + s + "$")
            }
        }
    }
}
