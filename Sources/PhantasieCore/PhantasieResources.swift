import Foundation

/// The resource bundle for PhantasieCore: the SwiftPM module bundle in `swift build`/`swift test`, the framework bundle in Xcode.
enum PhantasieResources {
    static var bundle: Bundle {
        #if SWIFT_PACKAGE
        Bundle.module
        #else
        Bundle(for: BundleAnchor.self)
        #endif
    }
    private final class BundleAnchor {}
}
