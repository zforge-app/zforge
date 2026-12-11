import UIKit

/// UIKit counterpart of the Mac's `MenuSymbolImage`: draws a `MenuSymbol`, badge included,
/// as a template image, so the browser's actions use the same symbols as the Mac menus.
@MainActor
enum MenuSymbolUIImage {
    static func image(for symbol: MenuSymbol) -> UIImage? {
        guard let body = UIImage(systemName: symbol.name) else { return nil }
        guard let badgeName = symbol.badge else { return body }
        let bodySize = body.size
        guard let badge = UIImage(
            systemName: badgeName,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: bodySize.height * 0.5, weight: .semibold)
        ) else { return body }
        // Same geometry as the Mac: the badge overhangs the lower trailing corner and a
        // clear ring separates it from the body.
        let side = bodySize.height * 0.58
        let fit = side / max(badge.size.width, badge.size.height)
        let badgeSize = CGSize(width: badge.size.width * fit, height: badge.size.height * fit)
        let overhang = side * 0.28
        let size = CGSize(width: bodySize.width + overhang, height: bodySize.height + overhang * 0.25)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            body.withTintColor(.black).draw(in: CGRect(origin: .zero, size: bodySize))
            let badgeRect = CGRect(
                x: size.width - badgeSize.width, y: size.height - badgeSize.height,
                width: badgeSize.width, height: badgeSize.height
            )
            let gap = bodySize.height * 0.09
            context.cgContext.setBlendMode(.clear)
            context.cgContext.fillEllipse(in: badgeRect.insetBy(dx: -gap, dy: -gap))
            context.cgContext.setBlendMode(.normal)
            badge.withTintColor(.black).draw(in: badgeRect)
        }
        return image.withRenderingMode(.alwaysTemplate)
    }
}
