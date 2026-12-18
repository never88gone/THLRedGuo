import SwiftUI
import UIKit

public enum THLRedLookResourceBundle {
    private final class BundleToken {}

    public static let bundle: Bundle = {
        #if SWIFT_PACKAGE
        return Bundle.module
        #else
        let frameworkBundle = Bundle(for: BundleToken.self)
        if let resourceURL = frameworkBundle.url(forResource: "THLRedLookFrameworkResources", withExtension: "bundle"),
           let resourceBundle = Bundle(url: resourceURL) {
            return resourceBundle
        }
        return frameworkBundle
        #endif
    }()

    public static func uiImage(named name: String) -> UIImage? {
        if let mainImage = UIImage(named: name, in: .main, with: nil) {
            return mainImage
        }
        return UIImage(named: name, in: bundle, with: nil)
    }

    public static func swiftUIImage(named name: String) -> Image {
        if let uiImg = uiImage(named: name) {
            return Image(uiImage: uiImg)
        }
        return Image(name, bundle: bundle)
    }

    public static func url(forResource name: String, withExtension ext: String?) -> URL? {
        if let mainURL = Bundle.main.url(forResource: name, withExtension: ext) {
            return mainURL
        }
        return bundle.url(forResource: name, withExtension: ext)
    }
}
