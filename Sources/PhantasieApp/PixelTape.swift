import SwiftUI

/// Pixel cassette for brand moments only (empty state, About). 32 × 20 grid.
struct PixelTape: View {
    var size: CGFloat

    var body: some View {
        Canvas { context, canvas in
            let unit = canvas.width / 32
            func fill(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ color: Color) {
                context.fill(Path(CGRect(x: CGFloat(x) * unit, y: CGFloat(y) * unit,
                                         width: CGFloat(w) * unit, height: CGFloat(h) * unit)), with: .color(color))
            }
            fill(1, 0, 30, 20, BSSBrand.plumInk)
            fill(0, 1, 32, 18, BSSBrand.plumInk)
            fill(1, 1, 30, 18, BSSBrand.computerBeige)
            fill(2, 2, 28, 1, BSSBrand.cream)
            for (index, color) in BSSBrand.rainbow.enumerated() { fill(3, 4 + index * 2, 26, 2, color) }
            fill(7, 6, 18, 6, BSSBrand.plumInk)
            for x in [9, 19] {
                fill(x, 7, 4, 4, BSSBrand.cream)
                fill(x + 1, 8, 2, 2, BSSBrand.plumInk)
            }
            fill(7, 15, 18, 4, BSSBrand.plumInk)
            fill(8, 16, 16, 3, BSSBrand.cream)
            for x in [10, 15, 20] { fill(x, 17, 2, 1, BSSBrand.plumInk) }
        }
        .frame(width: size, height: size * 20 / 32)
        .accessibilityHidden(true)
    }
}
