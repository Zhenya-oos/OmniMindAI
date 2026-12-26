import SwiftUI
import UIKit

/// Bundled monochrome brand marks; no network request or provider tracking.
struct ModelBrandIcon: View {
    let model: String
    var size: CGFloat = 24
    private var info: ModelBrandInfo { ModelBrandFormatter.format(model) }
    private var asset: String? {
        switch info.vendorName.lowercased() {
        case "openai": return "BrandOpenAI"
        case "anthropic": return "BrandAnthropic"
        case "nvidia": return "BrandNVIDIA"
        case "google": return model.lowercased().contains("gemini") ? "BrandGemini" : "BrandGoogle"
        case "meta": return "BrandMeta"
        case "perplexity": return "BrandPerplexity"
        default: return nil
        }
    }
    var body: some View {
        Group {
            if let asset, let mark = UIImage(named: asset) { Image(uiImage: mark.withRenderingMode(.alwaysTemplate)).resizable().scaledToFit().padding(size * 0.16).foregroundColor(.white) }
            else { Image(systemName: info.iconSystemName).font(.system(size: size * 0.52, weight: .semibold)) }
        }
        .foregroundColor(info.brandColor == .primary ? Color.white : info.brandColor)
        .frame(width: size, height: size)
        .background(info.brandColor.opacity(0.13), in: RoundedRectangle(cornerRadius: size * 0.24))
        .accessibilityHidden(true)
    }
}
