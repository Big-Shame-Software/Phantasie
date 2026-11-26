import Foundation
import CoreGraphics
import CoreImage

/// Validates the link typed in the credits sheet and turns it into the text a QR code encodes.
public enum QRLink {
    public static let maximumLength = 300
    static let domainPattern = #"^(?:[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?\.)+[A-Za-z]{2,}(?::\d{1,5})?(?:[/?#]\S*)?$"#

    /// The trimmed link with https:// added to a bare domain; nil when the field is empty.
    /// Throws a plain message for anything that is not a usable http or https link.
    public static func payload(from text: String) throws -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let unusable = PhantasieError.message("Enter a web link such as example.com/page or https://example.com/page.")
        guard trimmed.count <= maximumLength else { throw PhantasieError.message("This link is too long for a QR code.") }
        guard !trimmed.contains(where: \.isWhitespace) else { throw unusable }
        let candidate: String
        let lowered = trimmed.lowercased()
        if lowered.hasPrefix("http://") || lowered.hasPrefix("https://") {
            candidate = trimmed
        } else if trimmed.contains("://") {
            throw PhantasieError.message("Only http and https links can go in the QR code.")
        } else if trimmed.range(of: domainPattern, options: .regularExpression) != nil {
            candidate = "https://" + trimmed
        } else {
            throw unusable
        }
        guard let url = URL(string: candidate), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else { throw unusable }
        return candidate
    }
}

enum QRCodeImage {
    /// Black modules on an opaque white field, one pixel per module. Callers scale it with interpolation turned off.
    static func make(_ payload: String) throws -> CGImage {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { throw PhantasieError.message("QR codes are not available on this Mac.") }
        filter.setValue(Data(payload.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let code = filter.outputImage, !code.extent.isEmpty else { throw PhantasieError.message("Could not make a QR code from this link.") }
        let white = CIImage(color: .white).cropped(to: code.extent)
        let composed = code.composited(over: white)
        guard let image = CIContext().createCGImage(composed, from: code.extent) else {
            throw PhantasieError.message("Could not make a QR code from this link.")
        }
        return image
    }
}
