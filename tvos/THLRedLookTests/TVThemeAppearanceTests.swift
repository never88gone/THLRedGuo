import SwiftUI
import UIKit
import XCTest
import Kingfisher
@testable import THLRedLookFramework

@MainActor
final class TVThemeAppearanceTests: XCTestCase {
    func testAppearanceModePersistenceRoundTrip() throws {
        let suiteName = "TVThemeAppearanceTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = LocalStore(defaults: defaults, cloudUpload: { _ in })
        XCTAssertEqual(store.appearanceMode, .system)

        store.setAppearanceMode(.light)
        XCTAssertEqual(store.appearanceMode, .light)

        let reloadedLight = LocalStore(defaults: defaults, cloudUpload: { _ in })
        XCTAssertEqual(reloadedLight.appearanceMode, .light)

        reloadedLight.setAppearanceMode(.dark)
        XCTAssertEqual(reloadedLight.appearanceMode, .dark)

        let reloadedDark = LocalStore(defaults: defaults, cloudUpload: { _ in })
        XCTAssertEqual(reloadedDark.appearanceMode, .dark)

        reloadedDark.setAppearanceMode(.system)
        let reloadedSystem = LocalStore(defaults: defaults, cloudUpload: { _ in })
        XCTAssertEqual(reloadedSystem.appearanceMode, .system)
    }

    func testAppearanceModeColorSchemeAndDisplayMetadata() {
        XCTAssertNil(TVAppearanceMode.system.colorScheme)
        XCTAssertEqual(TVAppearanceMode.dark.colorScheme, .dark)
        XCTAssertEqual(TVAppearanceMode.light.colorScheme, .light)

        for mode in TVAppearanceMode.allCases {
            XCTAssertFalse(mode.title.isEmpty)
            XCTAssertFalse(mode.shortTitle.isEmpty)
            XCTAssertFalse(mode.descriptionText.isEmpty)
            XCTAssertFalse(mode.title.localizedCaseInsensitiveContains("ROG"))
            XCTAssertFalse(mode.shortTitle.localizedCaseInsensitiveContains("ROG"))
            XCTAssertFalse(mode.descriptionText.localizedCaseInsensitiveContains("ROG"))
        }
    }

    func testObsidianDarkPaletteHexValues() {
        XCTAssertEqual(TVColors.resolvedHex(for: TVColors.background, style: .dark), 0x0B0B0D)
        XCTAssertEqual(TVColors.resolvedHex(for: TVColors.surfaceDark, style: .dark), 0x131316)
        XCTAssertEqual(TVColors.resolvedHex(for: TVColors.surfaceCard, style: .dark), 0x1B1B1F)
        XCTAssertEqual(TVColors.resolvedHex(for: TVColors.primary, style: .dark), 0xF50F23)
        XCTAssertEqual(TVColors.resolvedHex(for: TVColors.textPrimary, style: .dark), 0xF5F5F7)
        XCTAssertEqual(TVColors.resolvedHex(for: TVColors.textSecondary, style: .dark), 0xA1A1AA)
        XCTAssertEqual(TVColors.resolvedHex(for: TVColors.borderMedium, style: .dark), 0x2E2E34)
    }

    func testMoonlightLightPaletteHexValues() {
        XCTAssertEqual(TVColors.resolvedHex(for: TVColors.background, style: .light), 0xDDE0E6)
        XCTAssertEqual(TVColors.resolvedHex(for: TVColors.surfaceDark, style: .light), 0xFFFFFF)
        XCTAssertEqual(TVColors.resolvedHex(for: TVColors.surfaceCard, style: .light), 0xFFFFFF)
        XCTAssertEqual(TVColors.resolvedHex(for: TVColors.primary, style: .light), 0xE30B1E)
        XCTAssertEqual(TVColors.resolvedHex(for: TVColors.textPrimary, style: .light), 0x121215)
        XCTAssertEqual(TVColors.resolvedHex(for: TVColors.textSecondary, style: .light), 0x474A54)
        XCTAssertEqual(TVColors.resolvedHex(for: TVColors.borderMedium, style: .light), 0xB4BAC6)
    }

    func testForegroundAndBackgroundContrastDifferAcrossStyles() {
        let lightText = TVColors.resolvedHex(for: TVColors.textPrimary, style: .light)
        let lightBg = TVColors.resolvedHex(for: TVColors.background, style: .light)
        let lightCard = TVColors.resolvedHex(for: TVColors.surfaceCard, style: .light)
        let darkText = TVColors.resolvedHex(for: TVColors.textPrimary, style: .dark)
        let darkBg = TVColors.resolvedHex(for: TVColors.background, style: .dark)

        XCTAssertNotEqual(lightText, lightBg)
        XCTAssertNotEqual(darkText, darkBg)
        XCTAssertNotEqual(lightBg, darkBg)
        XCTAssertNotEqual(lightText, darkText)
        XCTAssertGreaterThan(lightCard, lightBg)
        XCTAssertGreaterThan(lightCard - lightBg, 0x101010)

        XCTAssertEqual(TVColors.resolvedHex(for: TVColors.pureWhite, style: .light), 0xFFFFFF)
        XCTAssertEqual(TVColors.resolvedHex(for: TVColors.pureWhite, style: .dark), 0xFFFFFF)
        XCTAssertEqual(TVColors.resolvedHex(for: TVColors.pureBlack, style: .light), 0x000000)
        XCTAssertEqual(TVColors.resolvedHex(for: TVColors.pureBlack, style: .dark), 0x000000)
    }

    func testCollapsedNavIndicatorTabsHaveDistinctIconsAndTitles() {
        let tabs = TVAppTab.allCases
        XCTAssertFalse(tabs.isEmpty)
        let uniqueIcons = Set(tabs.map(\.icon))
        XCTAssertEqual(uniqueIcons.count, tabs.count)
        for tab in tabs {
            XCTAssertFalse(tab.title.isEmpty)
            XCTAssertFalse(tab.icon.isEmpty)
            let indicator = TVCollapsedNavIndicator(tab: tab)
            XCTAssertEqual(indicator.tab, tab)
        }
    }

    func testDefaultConfigurationDisablesBlockingLaunchSplash() {
        let config = THLRedLookConfiguration()
        XCTAssertFalse(config.showLaunchSplash)
    }

    func testLibraryTabPresentationReflectsLoginAndAccountMetadata() {
        let guestLibrary = TVAppTab.library.presentation(
            loggedIn: false,
            nickname: "剧迷小糖",
            avatar: "https://example.com/avatar.png"
        )
        XCTAssertEqual(guestLibrary.title, "我的")
        XCTAssertEqual(guestLibrary.systemIcon, TVAppTab.library.icon)
        XCTAssertNil(guestLibrary.avatarURL)
        XCTAssertFalse(guestLibrary.isAccountAvatar)

        let loggedInWithProfile = TVAppTab.library.presentation(
            loggedIn: true,
            nickname: "  剧迷小糖  ",
            avatar: "//example.com/avatar.png"
        )
        XCTAssertEqual(loggedInWithProfile.title, "剧迷小糖")
        XCTAssertEqual(loggedInWithProfile.avatarURL?.absoluteString, "https://example.com/avatar.png")
        XCTAssertTrue(loggedInWithProfile.isAccountAvatar)

        let loggedInBlankProfile = TVAppTab.library.presentation(
            loggedIn: true,
            nickname: "   ",
            avatar: "invalid-url"
        )
        XCTAssertEqual(loggedInBlankProfile.title, "红果用户")
        XCTAssertNil(loggedInBlankProfile.avatarURL)
        XCTAssertTrue(loggedInBlankProfile.isAccountAvatar)

        let catalogPresentation = TVAppTab.catalog.presentation(
            loggedIn: true,
            nickname: "剧迷小糖",
            avatar: "https://example.com/avatar.png"
        )
        XCTAssertEqual(catalogPresentation.title, "发现")
        XCTAssertFalse(catalogPresentation.isAccountAvatar)
        XCTAssertNil(catalogPresentation.avatarURL)
    }

    func testTVImageCacheServiceNormalizeURLAndConfiguration() {
        let cacheService = TVImageCacheService.shared
        cacheService.configureIfNeeded()

        XCTAssertEqual(ImageCache.default.memoryStorage.config.totalCostLimit, TVImageCacheService.defaultMemoryCostLimit)
        XCTAssertEqual(ImageCache.default.memoryStorage.config.countLimit, TVImageCacheService.defaultMemoryCountLimit)
        XCTAssertEqual(ImageCache.default.diskStorage.config.sizeLimit, TVImageCacheService.defaultDiskSizeLimit)

        XCTAssertEqual(
            cacheService.normalizeURL("  //example.invalid/poster.jpg  ", respectEnvironmentToggle: false)?.absoluteString,
            "https://example.invalid/poster.jpg"
        )
        XCTAssertEqual(
            cacheService.normalizeURL("https://example.invalid/avatar.png", respectEnvironmentToggle: false)?.absoluteString,
            "https://example.invalid/avatar.png"
        )
        XCTAssertNil(cacheService.normalizeURL("", respectEnvironmentToggle: false))
        XCTAssertNil(cacheService.normalizeURL("   ", respectEnvironmentToggle: false))
        XCTAssertNil(cacheService.normalizeURL("file:///tmp/local.png", respectEnvironmentToggle: false))
        XCTAssertNil(cacheService.normalizeURL("javascript:alert(1)", respectEnvironmentToggle: false))
        XCTAssertNil(cacheService.normalizeURL("https://example.invalid/cover.jpg", respectEnvironmentToggle: true))
    }

    func testTVImageCacheServiceStoresStatsAndClearsCacheWithoutNetwork() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("tvos-image-cache-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let customCache = try ImageCache(name: "synthetic-\(UUID().uuidString)", cacheDirectoryURL: tempDir)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2))
        let syntheticImage = renderer.image { ctx in
            UIColor.red.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        }
        let imageData = try XCTUnwrap(syntheticImage.pngData())
        let cacheKey = "synthetic-poster-key"

        await withCheckedContinuation { continuation in
            customCache.store(syntheticImage, original: imageData, forKey: cacheKey) { _ in
                continuation.resume()
            }
        }

        let populatedStats = TVImageCacheService.shared.diskCacheStats(cache: customCache)
        XCTAssertEqual(populatedStats.files, 1)
        XCTAssertGreaterThan(populatedStats.bytes, 0)
        XCTAssertTrue(customCache.isCached(forKey: cacheKey))

        let summaryBefore = TVImageCacheService.shared.storageSummary(cache: customCache)
        XCTAssertEqual(summaryBefore["imageFiles"] as? Int, 1)
        XCTAssertGreaterThan(summaryBefore["imageBytes"] as? Int ?? 0, 0)

        await TVImageCacheService.shared.clearCache(cache: customCache)

        let clearedStats = TVImageCacheService.shared.diskCacheStats(cache: customCache)
        XCTAssertEqual(clearedStats.files, 0)
        XCTAssertEqual(clearedStats.bytes, 0)
        XCTAssertFalse(customCache.isCached(forKey: cacheKey))
        let summaryAfter = TVImageCacheService.shared.storageSummary(cache: customCache)
        XCTAssertEqual(summaryAfter["imageFiles"] as? Int, 0)
        XCTAssertEqual(summaryAfter["imageBytes"] as? Int, 0)

        let posterView = TVCachedImage(
            urlString: "https://example.invalid/synthetic.png",
            downsamplingSize: CGSize(width: 200, height: 300),
            cache: customCache
        ) {
            Color.gray
        }
        let avatarView = TVAvatarCachedImage(
            urlString: "https://example.invalid/avatar.png",
            size: 48,
            cache: customCache
        ) {
            Color.blue
        }
        _ = (posterView.body, avatarView.body)
    }
}
