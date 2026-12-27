import SwiftUI

/// Flat meter: the fill carries severity, the track is a neutral step of the surface. An optional
/// light segment shows where the window lands at reset at the current pace (orange when that
/// reaches the limit).
struct UsageBar: View {
    var fraction: Double
    var color: Color
    var height: CGFloat = 6
    /// 0...1 projected at reset, or nil.
    var projected: Double? = nil

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let clamped = CGFloat(max(0, min(1, fraction)))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.track)
                if let projected, CGFloat(projected) > clamped + 0.005 {
                    let reach = CGFloat(max(0, min(1, projected)))
                    Capsule()
                        .fill((projected >= 1 ? Theme.warning : color).opacity(0.3))
                        .frame(width: max(height, width * reach))
                }
                if clamped > 0 {
                    Capsule()
                        .fill(color)
                        .frame(width: max(height, width * clamped))
                }
            }
        }
        .frame(height: height)
        .animation(.easeOut(duration: 0.3), value: fraction)
    }
}
