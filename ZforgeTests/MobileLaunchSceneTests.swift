#if os(iOS)
import Testing
import UIKit
@testable import Zforge

/// The branded area of the iPhone and iPad launch scene (home screen revision approved by the
/// user on 2026-12-10): a 138-point icon 40 points under the top safe area, the name centered
/// 4 points under it in 56-point semibold, slate ink over the light gradient and cream over a
/// darker gradient in the dark appearance. The expected values are the approved mock's table.
@MainActor
@Suite("Mobile launch scene")
struct MobileLaunchSceneTests {
    private static let light = UITraitCollection(userInterfaceStyle: .light)
    private static let dark = UITraitCollection(userInterfaceStyle: .dark)

    /// The components of a color in a named color space.
    private static func components(_ color: UIColor, in space: CFString) throws -> [CGFloat] {
        let colorSpace = try #require(CGColorSpace(name: space))
        let converted = try #require(color.cgColor.converted(to: colorSpace, intent: .defaultIntent, options: nil))
        return Array(try #require(converted.components).prefix(3))
    }

    /// The Display P3 components of an image's top and bottom rows.
    private static func edges(of image: UIImage) throws -> (top: [CGFloat], bottom: [CGFloat]) {
        let source = try #require(image.cgImage)
        let height = source.height
        let displayP3 = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        let context = try #require(CGContext(
            data: nil, width: 1, height: height, bitsPerComponent: 8, bytesPerRow: 4,
            space: displayP3, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.interpolationQuality = .none
        context.draw(source, in: CGRect(x: 0, y: 0, width: 1, height: height))
        let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        func row(_ index: Int) -> [CGFloat] { (0..<3).map { CGFloat(bytes[index * 4 + $0]) / 255 } }
        return (row(0), row(height - 1))
    }

    /// The scene of the app that hosts the tests; windows are created in it.
    private static func hostScene() throws -> UIWindowScene {
        try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    }

    private static func isClose(_ actual: [CGFloat], _ expected: [CGFloat], tolerance: CGFloat = 0.01) -> Bool {
        actual.count == expected.count && zip(actual, expected).allSatisfy { abs($0 - $1) <= tolerance }
    }

    @Test("The light appearance keeps the app icon's gradient")
    func lightGradient() throws {
        let edges = try Self.edges(of: LaunchBranding.gradient(for: .light))
        #expect(Self.isClose(edges.top, [1.000, 0.912, 0.654]), "Top row is \(edges.top)")
        #expect(Self.isClose(edges.bottom, [0.343, 0.471, 0.518]), "Bottom row is \(edges.bottom)")
    }

    @Test("The dark appearance has the darker gradient")
    func darkGradient() throws {
        let edges = try Self.edges(of: LaunchBranding.gradient(for: .dark))
        #expect(Self.isClose(edges.top, [0.290, 0.254, 0.150]), "Top row is \(edges.top)")
        #expect(Self.isClose(edges.bottom, [0.063, 0.108, 0.125]), "Bottom row is \(edges.bottom)")
    }

    @Test("An unspecified appearance uses the light gradient")
    func unspecifiedGradient() {
        #expect(LaunchBranding.gradient(for: .unspecified) === LaunchBranding.gradient(for: .light))
        #expect(LaunchBranding.gradient(for: .dark) !== LaunchBranding.gradient(for: .light))
    }

    /// The light title continues the icon's gradient down to the name's middle (user request,
    /// 2026-12-21; it was the slate ink sRGB 0.114, 0.184, 0.212).
    @Test("The title is the icon's gradient extended to it in light, and the gradient's cream in dark")
    func titleColor() throws {
        let view = BrandMarkView()
        let color = try #require(view.title.textColor)
        let ink = try Self.components(color.resolvedColor(with: Self.light), in: CGColorSpace.displayP3)
        #expect(Self.isClose(ink, [0.008, 0.246, 0.449], tolerance: 0.001), "Light title is \(ink)")
        let cream = try Self.components(color.resolvedColor(with: Self.dark), in: CGColorSpace.displayP3)
        #expect(Self.isClose(cream, [1.000, 0.912, 0.654], tolerance: 0.001), "Dark title is \(cream)")
    }

    @Test("The name is a 56-point semibold header named Zforge")
    func titleLabel() {
        let title = BrandMarkView().title
        #expect(title.text == "Zforge")
        #expect(title.font == UIFont.systemFont(ofSize: 56, weight: .semibold))
        #expect(title.textAlignment == .center)
        #expect(title.isAccessibilityElement)
        #expect(title.accessibilityLabel == "Zforge")
        #expect(title.accessibilityTraits.contains(.header))
    }

    @Test("The icon sits 40 points under the top safe area and the name 4 points under it",
          arguments: [CGSize(width: 402, height: 874), CGSize(width: 874, height: 402), CGSize(width: 1032, height: 1376)])
    func layout(size: CGSize) throws {
        let host = UIViewController()
        let view = BrandMarkView()
        view.translatesAutoresizingMaskIntoConstraints = false
        host.view.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: host.view.topAnchor),
            view.bottomAnchor.constraint(equalTo: host.view.bottomAnchor),
            view.leadingAnchor.constraint(equalTo: host.view.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: host.view.trailingAnchor)
        ])
        host.additionalSafeAreaInsets = UIEdgeInsets(top: 62, left: 0, bottom: 0, right: 0)
        let window = UIWindow(windowScene: try Self.hostScene())
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()

        let safeTop = view.safeAreaInsets.top
        try #require(safeTop >= 62, "The view has no top safe area to be placed from")
        #expect(view.icon.frame == CGRect(x: (size.width - 138) / 2, y: safeTop + 40, width: 138, height: 138))
        #expect(view.title.frame.minY == view.icon.frame.maxY + 4)
        #expect(abs(view.title.frame.midX - size.width / 2) <= 0.5)
        // The name is drawn whole, at its own size.
        #expect(view.title.frame.width >= view.title.intrinsicContentSize.width)
        #expect(view.title.frame.maxY < size.height)
    }

    @Test("The launch scene shows no system title, the brand mark, and follows the appearance")
    func launchOptions() throws {
        let controller = ArchiveDocumentViewController(
            model: MobileAppModel(presenter: MobilePresenter(window: UIWindow(windowScene: try Self.hostScene()))))
        // The system would draw its own leading-aligned title next to the centered one.
        #expect(controller.launchOptions.title == "")
        #expect(controller.launchOptions.foregroundAccessoryView is BrandMarkView)

        controller.traitOverrides.userInterfaceStyle = .light
        controller.updateTraitsIfNeeded()
        #expect(controller.launchOptions.background.image === LaunchBranding.gradient(for: .light))
        controller.traitOverrides.userInterfaceStyle = .dark
        controller.updateTraitsIfNeeded()
        #expect(controller.launchOptions.background.image === LaunchBranding.gradient(for: .dark))
        controller.traitOverrides.userInterfaceStyle = .light
        controller.updateTraitsIfNeeded()
        #expect(controller.launchOptions.background.image === LaunchBranding.gradient(for: .light))
    }
}
#endif
