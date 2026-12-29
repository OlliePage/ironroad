import SwiftUI

/// The board's spark, on its grid of 26 by 26: a cross that swells to its middle.
struct SparkStar: Shape {
    func path(in rect: CGRect) -> Path {
        let cell = rect.width / 52
        let bars = [CGRect(x: 24, y: 0, width: 4, height: 52), CGRect(x: 0, y: 22, width: 52, height: 4), CGRect(x: 22, y: 14, width: 8, height: 20),
                    CGRect(x: 18, y: 18, width: 16, height: 12), CGRect(x: 14, y: 20, width: 24, height: 8)]
        return Path { path in
            for bar in bars {
                path.addRect(CGRect(x: rect.minX + bar.minX * cell, y: rect.minY + bar.minY * cell, width: bar.width * cell, height: bar.height * cell))
            }
        }
    }
}
