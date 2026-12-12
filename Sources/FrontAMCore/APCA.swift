import Foundation

/// APCA 0.0.98G-4g (Accessible Perceptual Contrast Algorithm), the contrast model proposed for WCAG 3.
/// Returns Lc values: positive for dark text on light backgrounds, negative for light text on dark ones.
package enum APCA {
    private static let mainTRC = 2.4
    private static let blackThreshold = 0.022
    private static let blackClamp = 1.414
    private static let deltaYMin = 0.0005
    private static let scale = 1.14
    private static let lowClip = 0.1
    private static let offset = 0.027

    /// Screen luminance from linear-light sRGB channels. APCA defines luminance on the
    /// gamma-encoded values with a simple 2.4 exponent, so the channels are re-encoded first.
    package static func luminance(linearRed r: Double, green g: Double, blue b: Double) -> Double {
        func channel(_ linear: Double) -> Double {
            let encoded = Double(ArtworkColorSpace.linearToSRGB(Float(linear)))
            return pow(encoded, mainTRC)
        }
        return 0.2126729 * channel(r) + 0.7151522 * channel(g) + 0.0721750 * channel(b)
    }

    package static func contrast(text: Double, background: Double) -> Double {
        func clamp(_ y: Double) -> Double {
            let y = max(0, y)
            return y > blackThreshold ? y : y + pow(blackThreshold - y, blackClamp)
        }
        let yText = clamp(text), yBackground = clamp(background)
        guard abs(yBackground - yText) >= deltaYMin else { return 0 }
        if yBackground > yText {
            let sapc = (pow(yBackground, 0.56) - pow(yText, 0.57)) * scale
            return sapc < lowClip ? 0 : (sapc - offset) * 100
        }
        let sapc = (pow(yBackground, 0.65) - pow(yText, 0.62)) * scale
        return sapc > -lowClip ? 0 : (sapc + offset) * 100
    }
}
