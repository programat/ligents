import AppKit
import SwiftUI

struct ProviderLogoView: View {
    let provider: Provider
    var size: CGFloat = 18

    var body: some View {
        Group {
            if let image = image {
                if provider.usesTemplateLogo {
                    Image(nsImage: image)
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(.primary)
                } else {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                }
            } else {
                Image(systemName: provider.systemImage)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.secondary)
            }
        }
        .padding(max(3, size * 0.18))
        .frame(width: size, height: size)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 5))
        .accessibilityLabel(provider.displayName)
    }

    private var image: NSImage? {
        guard
            let bundleURL = Bundle.main.url(forResource: "Ligents_Ligents", withExtension: "bundle"),
            let bundle = Bundle(url: bundleURL),
            let logoURL = bundle.url(forResource: provider.logoResourceName, withExtension: "svg"),
            let image = NSImage(contentsOf: logoURL)
        else {
            return nil
        }

        if provider.usesTemplateLogo {
            image.isTemplate = true
        }

        return image
    }
}
