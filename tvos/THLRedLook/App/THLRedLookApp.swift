import SwiftUI
import THLRedLookFramework

@main
struct THLRedLookApp: App {
    init() {
        THLRedLookSDK.configure(
            THLRedLookConfiguration(
                appDisplayName: "糖葫芦HawTF",
                urlSchemes: ["thlredlook"],
                showLaunchSplash: false,
                trustedHongguoScriptSHA256s: HongguoNativeSigningConfig.trustedSourceSHA256s,
                signingConfigProvider: { HongguoNativeSigningConfig.current() }
            )
        )
    }

    var body: some Scene {
        WindowGroup {
            THLRedLookRootView()
                .onOpenURL { url in
                    _ = THLRedLookSDK.handleOpenURL(url)
                }
        }
    }
}
