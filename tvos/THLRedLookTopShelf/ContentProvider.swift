import TVServices
import THLTVTopShelf

final class ContentProvider: THLTVTopShelfContentProvider {
    override var keychainAccessGroup: String? {
        TopShelfKeychainAccessGroupResolver.resolve(sharedSuffix: "com.never88gone.redlook.topshelf.shared")
    }

    override var appDisplayName: String? {
        "糖葫芦HawTF"
    }

    override var urlScheme: String? {
        "thlredlook"
    }

    override func loadTopShelfContent(completionHandler: @escaping (TVTopShelfContent?) -> Void) {
        if THLTVTopShelfManager.currentSelection(keychainAccessGroup: keychainAccessGroup, storageKey: storageKey) == nil {
            loadOriginalTopShelfContent(completionHandler: completionHandler)
            return
        }
        super.loadTopShelfContent(completionHandler: completionHandler)
    }
}
