import Foundation
import CoreText

/// Ostrich Sans is bundled with PhantasieCore. A missing or unreadable font is an error; labels never fall back to another face.
enum LabelFont {
    enum Face: String, CaseIterable {
        case heavy = "OstrichSans-Heavy"
        case medium = "OstrichSans-Medium"
    }
    static let familyName = "Ostrich Sans"
    /// Cap height of Helvetica Neue, the face the label used before Ostrich Sans (in em).
    static let previousCapHeightRatio: CGFloat = 0.714

    private static let descriptors: Result<[Face: CTFontDescriptor], Error> = Result {
        var found: [Face: CTFontDescriptor] = [:]
        for face in Face.allCases {
            guard let url = PhantasieResources.bundle.url(forResource: face.rawValue, withExtension: "otf") else {
                throw PhantasieError.message("The bundled font \(face.rawValue).otf is missing from Phantasie's resources. Reinstall Phantasie or rebuild it.")
            }
            guard let descriptor = (CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor])?.first else {
                throw PhantasieError.message("The bundled font \(face.rawValue).otf could not be read.")
            }
            let probe = CTFontCreateWithFontDescriptor(descriptor, 12, nil)
            guard CTFontCopyPostScriptName(probe) as String == face.rawValue, CTFontCopyFamilyName(probe) as String == familyName else {
                throw PhantasieError.message("The bundled font \(face.rawValue).otf is not \(familyName) as expected.")
            }
            found[face] = descriptor
        }
        return found
    }

    static func font(_ face: Face, size: CGFloat) throws -> CTFont {
        guard let descriptor = try descriptors.get()[face] else {
            throw PhantasieError.message("The bundled font \(face.rawValue) did not load.")
        }
        return CTFontCreateWithFontDescriptor(descriptor, size, nil)
    }

    /// Cap height as a fraction of the em size.
    static func capHeightRatio() throws -> CGFloat {
        CTFontGetCapHeight(try font(.medium, size: 1000)) / 1000
    }
}
