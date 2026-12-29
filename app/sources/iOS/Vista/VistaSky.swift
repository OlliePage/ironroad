import CoreGraphics
import Foundation
import IronroadCore
import RealityKit

@available(iOS 27.0, *)
extension VistaLook {
    /// How the light of a scene becomes the light of a screen: the darks held
    /// down and the brights let off gently, as in the approved picture. Without
    /// it the picture hangs on a curve RealityKit does not describe. It goes on
    /// the camera. `tools/world/ironroad_props/light.py` reads these lines.
    static var film: ToneMappingComponent {
        ToneMappingComponent(
            exposure: 0.30, toeStrength: 0.55, toeLength: 0.42, shoulderStrength: 1.0, shoulderLength: 0.65, shoulderAngle: 0.5)
    }
}

extension VistaLook {
    enum PictureFault: Error { case notMade }

    static let skySize = (width: 64, height: 32)

    /// Where a point of the sky picture is in the world: its middle is straight
    /// ahead of a camera that has not been turned (−Z), and its right is that
    /// camera's right (+X). `VistaSkyTests` asks RealityKit whether it agrees.
    static func way(column: Int, row: Int) -> SIMD3<Float> {
        let turn = (Float(column) + 0.5) / Float(skySize.width) * 2 * .pi
        let fall = (Float(row) + 0.5) / Float(skySize.height) * .pi
        return SIMD3(-sin(turn) * sin(fall), cos(fall), cos(turn) * sin(fall))
    }

    /// The whole sky as one small picture, wrapped round the world.
    func skyPicture() throws -> CGImage {
        let (width, height) = Self.skySize
        var bytes: [UInt8] = []
        bytes.reserveCapacity(width * height * 4)
        for row in 0..<height {
            for column in 0..<width {
                let tint = sky(toward: Self.way(column: column, row: row))
                bytes += [UInt8(tint.red), UInt8(tint.green), UInt8(tint.blue), 255]
            }
        }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let data = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: data, decode: nil,
                shouldInterpolate: true, intent: .defaultIntent)
        else { throw PictureFault.notMade }
        return image
    }
}
