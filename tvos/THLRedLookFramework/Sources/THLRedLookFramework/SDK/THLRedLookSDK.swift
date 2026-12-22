import SwiftUI
import UIKit

public struct THLRedLookConfiguration {
    public var appDisplayName: String
    public var urlSchemes: [String]
    public var showLaunchSplash: Bool
    public var exitActionTitle: String?
    public var exitActionSubtitle: String?
    public var onExitToHostApp: (@MainActor () -> Void)?
    public var sourceAliases: [String: String]
    public var trustedHongguoScriptSHA256s: Set<String>
    public var signingConfigProvider: (@Sendable () -> (id: String, material: String)?)?

    public init(
        appDisplayName: String = "糖葫芦Haw",
        urlSchemes: [String] = ["thlredlook", "thlredhaw"],
        showLaunchSplash: Bool = true,
        exitActionTitle: String? = nil,
        exitActionSubtitle: String? = nil,
        onExitToHostApp: (@MainActor () -> Void)? = nil,
        sourceAliases: [String: String] = [:],
        trustedHongguoScriptSHA256s: Set<String> = [],
        signingConfigProvider: (@Sendable () -> (id: String, material: String)?)? = nil
    ) {
        self.appDisplayName = appDisplayName
        self.urlSchemes = urlSchemes
        self.showLaunchSplash = showLaunchSplash
        self.exitActionTitle = exitActionTitle
        self.exitActionSubtitle = exitActionSubtitle
        self.onExitToHostApp = onExitToHostApp
        self.sourceAliases = sourceAliases
        self.trustedHongguoScriptSHA256s = trustedHongguoScriptSHA256s
        self.signingConfigProvider = signingConfigProvider
    }
}

public enum THLRedLookSDK {
    private static let lock = NSLock()
    private static var _configuration = THLRedLookConfiguration()

    public static var configuration: THLRedLookConfiguration {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _configuration
        }
        set {
            lock.lock()
            _configuration = newValue
            lock.unlock()
        }
    }

    public static func configure(_ configuration: THLRedLookConfiguration) {
        self.configuration = configuration
    }

    public static func resolveSourceAlias(_ input: String) -> String? {
        let key = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        let aliases = configuration.sourceAliases
        if let exact = aliases[key] {
            return exact
        }
        return aliases.first { $0.key.caseInsensitiveCompare(key) == .orderedSame }?.value
    }

    @MainActor
    @discardableResult
    public static func handleOpenURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(),
              configuration.urlSchemes.contains(where: { $0.lowercased() == scheme }) else {
            return false
        }
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return false
        }
        let host = components.host?.lowercased() ?? ""
        if host == "search" {
            let kw = components.queryItems?.first(where: { $0.name == "keyword" })?.value ?? ""
            let epStr = components.queryItems?.first(where: { $0.name == "episode" })?.value
            let ep = epStr.flatMap { Int($0) }
            NSLog("🎯 [THLRedLookSDK] onOpenURL received: keyword='%@', episode=%@", kw, String(describing: ep))
            DeepLinkSearchCoordinator.shared.handle(keyword: kw, episode: ep)
            return true
        }
        return false
    }
}

public struct THLRedLookRootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var env = AppEnvironment.shared
    @ObservedObject private var store = LocalStore.shared
    @State private var showSplash: Bool

    public init(showLaunchSplash: Bool? = nil) {
        let shouldShow = showLaunchSplash ?? THLRedLookSDK.configuration.showLaunchSplash
        self._showSplash = State(initialValue: shouldShow)
    }

    public var body: some View {
        ZStack {
            MainTabView()
                .environmentObject(env)
                .environmentObject(env.store)
                .environmentObject(env.lanService)
                .environmentObject(env.downloadService)
                .environmentObject(env.jsService)
                .environmentObject(env.icloudSync)
                .environmentObject(env.deepLinkCoordinator)

            if showSplash {
                TVLaunchSplashView()
                    .transition(.opacity)
                    .zIndex(999)
            }
        }
        .preferredColorScheme(store.appearanceMode.colorScheme)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = env.store.resourceSettings.keepScreenOn
            if ICloudSyncService.shared.isSyncEnabled {
                ICloudSyncService.shared.syncWithCloud()
            }
            Task {
                await env.jsService.initialize()
            }
            if showSplash {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                    withAnimation(.easeOut(duration: 0.5)) {
                        showSplash = false
                    }
                }
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active && ICloudSyncService.shared.isSyncEnabled {
                ICloudSyncService.shared.syncWithCloud()
            }
        }
    }
}
