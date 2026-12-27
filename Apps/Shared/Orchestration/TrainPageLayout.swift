import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// How TRAIN and a workout share their page, worked out from the page's own
/// width and nothing else: a list beside the work where both fit, else one
/// column with the list below the work.
struct TrainPageLayout: Equatable, Sendable {
    /// The narrowest page that holds both.
    static let twoColumnWidth: CGFloat = 640
    static let narrowestList: CGFloat = 240

    let columns: Int
    /// The list at the left: routines before a workout, its exercises during one.
    let exercises: CGRect?
    let work: CGRect
    /// In two columns Finish stands under the list; in one it goes along the foot.
    let finishBeneathList: Bool

    /// `widestList`: the boards draw a workout's exercises 320 wide on an iPad
    /// on its side, and TRAIN's routines and a routine's own page 340.
    static func make(size: CGSize, widestList: CGFloat = 320) -> TrainPageLayout {
        guard size.width >= twoColumnWidth else {
            return TrainPageLayout(columns: 1, exercises: nil, work: CGRect(origin: .zero, size: size),
                                   finishBeneathList: false)
        }
        let list = min(widestList, max(narrowestList, (size.width * 0.38).rounded(.down)))
        let gap: CGFloat = size.width < 760 ? 16 : 24
        return TrainPageLayout(
            columns: 2, exercises: CGRect(x: 0, y: 0, width: list, height: size.height),
            work: CGRect(x: list + gap, y: 0, width: size.width - list - gap, height: size.height),
            finishBeneathList: true)
    }
}
