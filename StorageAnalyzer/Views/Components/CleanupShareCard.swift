import SwiftUI
import UIKit

/// Generates a crisp Apple-minimalist achievement summary card using `UIGraphicsImageRenderer`.
enum CleanupShareCardRenderer {
    static let cardSize = CGSize(width: 900, height: 1125)

    static func renderSummaryCard(formattedFreedSize: String) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1.0
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: cardSize, format: format)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            let bounds = CGRect(origin: .zero, size: cardSize)

            // Clean Apple off-white background.
            UIColor.systemGroupedBackground.setFill()
            cg.fill(bounds)

            // Elevated central card container.
            let cardRect = bounds.insetBy(dx: 56, dy: 84)
            let cardPath = UIBezierPath(roundedRect: cardRect, cornerRadius: 44)
            UIColor.secondarySystemGroupedBackground.setFill()
            cardPath.fill()

            // Subtle hairline border.
            UIColor.separator.withAlphaComponent(0.28).setStroke()
            cardPath.lineWidth = 2
            cardPath.stroke()

            // App Icon badge at top center.
            let badgeSize: CGFloat = 132
            let badgeRect = CGRect(
                x: (bounds.width - badgeSize) / 2,
                y: cardRect.minY + 92,
                width: badgeSize,
                height: badgeSize
            )
            let badgePath = UIBezierPath(roundedRect: badgeRect, cornerRadius: 32)
            UIColor.systemBlue.setFill()
            badgePath.fill()

            let symbolConfig = UIImage.SymbolConfiguration(pointSize: 60, weight: .semibold)
            if let symbol = UIImage(systemName: "photo.on.rectangle.angled", withConfiguration: symbolConfig)?
                .withTintColor(.white, renderingMode: .alwaysOriginal) {
                let symbolSize = symbol.size
                let symbolOrigin = CGPoint(
                    x: badgeRect.midX - symbolSize.width / 2,
                    y: badgeRect.midY - symbolSize.height / 2
                )
                symbol.draw(at: symbolOrigin)
            }

            // Hero Size (e.g. "4,6 GB")
            let sizeParagraph = NSMutableParagraphStyle()
            sizeParagraph.alignment = .center

            let sizeAttributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: 112, weight: .bold),
                .foregroundColor: UIColor.systemBlue,
                .paragraphStyle: sizeParagraph
            ]
            let sizeText = NSAttributedString(string: formattedFreedSize, attributes: sizeAttributes)
            sizeText.draw(in: CGRect(x: cardRect.minX + 40, y: badgeRect.maxY + 70, width: cardRect.width - 80, height: 140))

            // Headline ("Baru saja melegakan 4,6 GB di iPhone — 100% gratis & offline")
            let headlineString = L10n.format("share.card.headline", formattedFreedSize)
            let headlineAttributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 40, weight: .semibold),
                .foregroundColor: UIColor.label,
                .paragraphStyle: sizeParagraph
            ]
            let headlineText = NSAttributedString(string: headlineString, attributes: headlineAttributes)
            headlineText.draw(in: CGRect(x: cardRect.minX + 64, y: badgeRect.maxY + 230, width: cardRect.width - 128, height: 180))

            // Clean privacy promise pill at bottom of card.
            let pillText = NSAttributedString(
                string: L10n.tr("share.card.badge"),
                attributes: [
                    .font: UIFont.systemFont(ofSize: 28, weight: .bold),
                    .foregroundColor: UIColor.systemGreen,
                    .paragraphStyle: sizeParagraph
                ]
            )
            let pillWidth: CGFloat = 460
            let pillHeight: CGFloat = 68
            let pillRect = CGRect(
                x: (bounds.width - pillWidth) / 2,
                y: cardRect.maxY - 210,
                width: pillWidth,
                height: pillHeight
            )
            let pillPath = UIBezierPath(roundedRect: pillRect, cornerRadius: pillHeight / 2)
            UIColor.systemGreen.withAlphaComponent(0.14).setFill()
            pillPath.fill()
            pillText.draw(in: CGRect(x: pillRect.minX + 16, y: pillRect.minY + 17, width: pillWidth - 32, height: 40))

            // Footer signature
            let footerAttributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 26, weight: .medium),
                .foregroundColor: UIColor.secondaryLabel,
                .paragraphStyle: sizeParagraph
            ]
            let footerText = NSAttributedString(string: L10n.tr("share.card.footer"), attributes: footerAttributes)
            footerText.draw(in: CGRect(x: cardRect.minX + 40, y: cardRect.maxY - 96, width: cardRect.width - 80, height: 44))
        }
    }
}

/// Native iOS share sheet wrapping `UIActivityViewController`.
struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

/// Payload used cleanly with `.sheet(item:)` for zero empty-sheet races.
struct ShareAchievementPayload: Identifiable {
    let id = UUID()
    let formattedSize: String

    var activityItems: [Any] {
        [
            CleanupShareCardRenderer.renderSummaryCard(formattedFreedSize: formattedSize),
            L10n.format("share.text", formattedSize)
        ]
    }
}
