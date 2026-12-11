import Observation
import UIKit

/// The iPhone Duo's fold, where it divides a window into two halves.
///
/// Every iPhone Duo adaptation of the app is gated on this value and on nothing else (user
/// decision, 2026-12-11): no width or size class, no idiom, no device model, no hinge angle. A
/// window without a fold (every other iPhone, every iPad, the Duo's outer display, a Split View
/// window beside the fold) has no `DuoFold`, and the app is laid out exactly as before.
///
/// The layouts built on it (`DuoArchiveLayout`, `DuoLaunchLayout`, `DuoOverlayLayout`) are the
/// iPhone Duo's own: the list stays on the half where the outer display's list was, and the
/// other half extends it. A wide iPad layout is a separate, later decision and must not reuse
/// them as a generic two-pane layout.
struct DuoFold: Equatable {
    enum Axis: Equatable {
        /// The fold runs top to bottom: the halves are side by side.
        case vertical
        /// The fold runs side to side: the halves are stacked.
        case horizontal
    }

    /// A division region as the system reports it, in the window's coordinates.
    struct Region: Equatable {
        var frame: CGRect
        var isActive: Bool
    }

    let axis: Axis
    /// The fold's line: its x for a vertical fold, its y for a horizontal one.
    let position: CGFloat
    /// The size of the window across the fold: its width for a vertical fold, its height for a
    /// horizontal one.
    let extent: CGFloat
    /// From the fold's line to the edge of the region the system reserves around it, margins
    /// included (20 points on the iPhone Duo Simulator, iOS 27.2).
    let halfBand: CGFloat
    /// Whether the system asks for content to stay off the region: the device is partially open.
    let isActive: Bool

    /// The fold among `regions` that divides a window of `bounds` in two; nil when none does.
    ///
    /// A region counts only when it spans the window from edge to edge and leaves at least a
    /// third of the window on each side. That leaves out a region reported in another window's
    /// geometry: while the device closes, the outer display's window is briefly handed the inner
    /// display's region (measured: 669 points long in a window 466 points wide).
    static func dividing(_ bounds: CGRect, regions: [Region]) -> DuoFold? {
        for region in regions {
            let frame = region.frame
            guard !frame.isEmpty, bounds.width > 0, bounds.height > 0 else { continue }
            if frame.height > frame.width {
                guard spans(frame.minY, frame.maxY, bounds.minY, bounds.maxY),
                      leavesRoom(frame.midX, bounds.minX, bounds.maxX) else { continue }
                return DuoFold(axis: .vertical, position: frame.midX - bounds.minX, extent: bounds.width,
                               halfBand: frame.width / 2, isActive: region.isActive)
            } else {
                guard spans(frame.minX, frame.maxX, bounds.minX, bounds.maxX),
                      leavesRoom(frame.midY, bounds.minY, bounds.maxY) else { continue }
                return DuoFold(axis: .horizontal, position: frame.midY - bounds.minY, extent: bounds.height,
                               halfBand: frame.height / 2, isActive: region.isActive)
            }
        }
        return nil
    }

    private static func spans(_ start: CGFloat, _ end: CGFloat, _ lower: CGFloat, _ upper: CGFloat) -> Bool {
        abs(start - lower) <= 1 && abs(end - upper) <= 1
    }

    private static func leavesRoom(_ line: CGFloat, _ lower: CGFloat, _ upper: CGFloat) -> Bool {
        let third = (upper - lower) / 3
        return line - lower >= third && upper - line >= third
    }

    /// The fold dividing `view`, read from the division regions the system reserves in it
    /// (iOS 27.1). Earlier systems have no such regions, and so no fold.
    @MainActor
    static func current(in view: UIView) -> DuoFold? {
        guard #available(iOS 27.1, *) else { return nil }
        let regions = view.reservedRegions(kind: .division, options: [.includeInactive])
            .map { Region(frame: $0.frame, isActive: $0.isActive) }
        return dividing(view.bounds, regions: regions)
    }

    /// The fold's line measured from the window's leading edge (vertical fold) or from its top.
    func line(rightToLeft: Bool) -> CGFloat {
        axis == .vertical && rightToLeft ? extent - position : position
    }
}

/// The fold of one window, for the views that follow it. The window's root controller writes it
/// at every layout pass (`ArchiveDocumentViewController.viewDidLayoutSubviews`).
@MainActor
@Observable
final class DuoFoldState {
    var fold: DuoFold?
}

/// Where the archive screen's two panes go around the fold (direction A “In Place”): the stage
/// on the leading or upper half, the list with its bars on the trailing or lower half.
/// Distances are measured from the window's leading and top edges.
struct DuoArchiveLayout: Equatable {
    /// What the list and its bars already keep from the edges of their pane.
    static let listMargin: CGFloat = 20
    /// From the window's edges to the stage when the halves are side by side.
    static let wideStageMargin: CGFloat = 24
    /// From the window's sides to the stage when the halves are stacked.
    static let tallStageMargin: CGFloat = 20
    /// Added to the reserved region's own margin while the region is active.
    static let activeClearance: CGFloat = 12
    /// From the list's bar to its card when the halves are stacked: the list has half the
    /// window's height, so it gives up the margin a list keeps under an inline title.
    static let stackedListTopMargin: CGFloat = 0

    let axis: DuoFold.Axis
    /// The stage's content.
    let stage: CGRect
    /// What the list's pane gives up of the window at its leading edge (side by side) or at its
    /// top (stacked).
    let listInset: CGFloat

    /// `size` and `topSafeArea` are the window's.
    init(fold: DuoFold, size: CGSize, topSafeArea: CGFloat, rightToLeft: Bool = false) {
        axis = fold.axis
        listInset = Self.listInset(fold: fold, rightToLeft: rightToLeft)
        let line = fold.line(rightToLeft: rightToLeft)
        switch fold.axis {
        case .vertical:
            let margin = Self.wideStageMargin
            stage = CGRect(x: margin, y: margin, width: max(0, line - Self.clearance(fold) - margin),
                           height: max(0, size.height - 2 * margin))
        case .horizontal:
            // The stage ends 12 points above a flat fold and 4 above an active region.
            let bottom = line - (fold.isActive ? fold.halfBand + 4 : 12)
            let margin = Self.tallStageMargin
            let top = max(topSafeArea, Self.wideStageMargin)
            stage = CGRect(x: margin, y: top, width: max(0, size.width - 2 * margin), height: max(0, bottom - top))
        }
    }

    /// Side by side, both panes keep the region's own margin from the fold, and 12 points more
    /// while the region is active.
    static func clearance(_ fold: DuoFold) -> CGFloat {
        fold.halfBand + (fold.isActive ? activeClearance : 0)
    }

    /// See `listInset`. Stacked, the list's bar starts 10 points under a flat fold and 8 under
    /// an active region.
    static func listInset(fold: DuoFold, rightToLeft: Bool = false) -> CGFloat {
        let line = fold.line(rightToLeft: rightToLeft)
        switch fold.axis {
        case .vertical: return line + clearance(fold) - listMargin
        case .horizontal: return line + (fold.isActive ? fold.halfBand + 8 : 10)
        }
    }
}

/// Where the launch scene's brand mark goes around the fold.
enum DuoLaunchLayout {
    /// The mark's horizontal center, from the window's leading edge, when the fold leaves the
    /// leading half free of the system browser's sheet (halves side by side): the center of that
    /// half, short of the reserved region while it is active. Nil keeps the mark where it is
    /// without a fold: stacked halves already show it on the upper one.
    static func markCenter(fold: DuoFold?, rightToLeft: Bool = false) -> CGFloat? {
        guard let fold, fold.axis == .vertical else { return nil }
        return (fold.line(rightToLeft: rightToLeft) - (fold.isActive ? fold.halfBand : 0)) / 2
    }
}

/// Where sheets, the progress panel and the confirmation go around the fold.
enum DuoOverlayLayout {
    enum SheetPlacement: Equatable {
        /// The system's own placement and detents, as without a fold.
        case system
        /// On the leading half, next to the list (halves side by side); `width` is the sheet's.
        case leadingHalf(width: CGFloat)
        /// One detent that keeps the sheet under the active fold (halves stacked, partially
        /// open); `top` is the sheet's top edge from the top of the window.
        case belowFold(top: CGFloat)
    }

    /// From the window's edges to a sheet, as the system keeps it.
    static let sheetMargin: CGFloat = 8
    /// From an active region to the top of a sheet kept under it.
    static let sheetGap: CGFloat = 8

    /// Side by side, the sheet fills the leading half up to its margin from the fold's line,
    /// or up to the reserved region while that is active.
    static func sheetPlacement(fold: DuoFold?, rightToLeft: Bool = false) -> SheetPlacement {
        guard let fold else { return .system }
        switch fold.axis {
        case .vertical:
            let end = fold.line(rightToLeft: rightToLeft) - (fold.isActive ? fold.halfBand : sheetMargin)
            return .leadingHalf(width: max(0, end - sheetMargin))
        case .horizontal:
            return fold.isActive ? .belowFold(top: fold.position + fold.halfBand + sheetGap) : .system
        }
    }

    /// The value of the detent that puts a sheet's top edge at `top`: the sheet's height without
    /// the bottom safe area and without the margin the system keeps under a sheet that does not
    /// fill the window (measured on the iPhone Duo Simulator, iOS 27.2).
    static func sheetDetent(top: CGFloat, windowHeight: CGFloat, bottomSafeArea: CGFloat) -> CGFloat {
        max(0, windowHeight - top - bottomSafeArea - sheetMargin)
    }

    /// The center of the progress panel, from the window's leading and top edges. Nil without a
    /// fold: the panel keeps its place. Over a flat fold it is centered in the window, like a
    /// system alert; while the region is active it moves into one half: the leading one when
    /// the halves are side by side, the lower one, next to the list, when they are stacked.
    static func progressCenter(fold: DuoFold?, size: CGSize, rightToLeft: Bool = false) -> CGPoint? {
        guard let fold else { return nil }
        guard fold.isActive else { return CGPoint(x: size.width / 2, y: size.height / 2) }
        switch fold.axis {
        case .vertical:
            return CGPoint(x: (fold.line(rightToLeft: rightToLeft) - fold.halfBand) / 2, y: size.height / 2)
        case .horizontal:
            return CGPoint(x: size.width / 2, y: (fold.position + fold.halfBand + size.height) / 2)
        }
    }

    /// The horizontal center of the confirmation, from the window's leading edge, when the
    /// halves are side by side: the middle of the list's column, between the fold's clearance
    /// and the vertical bar (`trailingInset`, the window's trailing safe area). Nil keeps the
    /// confirmation where it is without a fold, also with stacked halves, whose list spans the
    /// window.
    static func toastCenter(fold: DuoFold?, trailingInset: CGFloat, rightToLeft: Bool = false) -> CGFloat? {
        guard let fold, fold.axis == .vertical else { return nil }
        let listStart = fold.line(rightToLeft: rightToLeft) + DuoArchiveLayout.clearance(fold)
        return (listStart + fold.extent - trailingInset) / 2
    }
}
