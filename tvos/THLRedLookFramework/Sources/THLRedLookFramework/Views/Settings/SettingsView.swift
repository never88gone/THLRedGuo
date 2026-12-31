import SwiftUI

/// 系统设置主页面（Apple tvOS 原生大屏端控制中心）
/// 架构清晰解耦：各个子模块面板均独立拆分至各个专用 Panel 视图
public struct SettingsView: View {
    @StateObject private var viewModel = SettingsViewModel()
    @State private var selectedCategory: SettingsCategory = .sources
    @FocusState private var focusedCategory: SettingsCategory?
    @State private var saveNotice: String?

    public var initialCategory: SettingsCategory = .sources
    public var forceFocusActiveSource: Bool = false
    public var focusSidebarTrigger: Int = 0
    public var onRequestFocusTopNav: (() -> Void)? = nil

    @EnvironmentObject private var jsService: JSSourceService
    @State private var showingSourceDiagnostics = false
    @State private var sourceResetGuideNotice: String?
    @State private var sourceResetFocusTrigger: Int = 0

    public init(
        initialCategory: SettingsCategory = .sources,
        forceFocusActiveSource: Bool = false,
        focusSidebarTrigger: Int = 0,
        onRequestFocusTopNav: (() -> Void)? = nil
    ) {
        self.initialCategory = initialCategory
        self._selectedCategory = State(initialValue: initialCategory)
        self.forceFocusActiveSource = forceFocusActiveSource
        self.focusSidebarTrigger = focusSidebarTrigger
        self.onRequestFocusTopNav = onRequestFocusTopNav
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 36) {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 8) {
                        ForEach(SettingsCategory.allCases) { category in
                            SettingsNavButton(
                                category: category,
                                isSelected: selectedCategory == category,
                                isFocused: focusedCategory == category
                            ) {
                                selectedCategory = category
                                focusedCategory = category
                            }
                            .id(category)
                            .focused($focusedCategory, equals: category)
                        }
                    }
                    .padding(.vertical, 8)
                }
                .scrollClipDisabled()
                .onChange(of: focusedCategory) { newCategory in
                    if let newCategory {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            proxy.scrollTo(newCategory, anchor: .center)
                        }
                    }
                }
                .onChange(of: selectedCategory) { newCategory in
                    withAnimation(.easeInOut(duration: 0.2)) {
                        proxy.scrollTo(newCategory, anchor: .center)
                    }
                }
            }
            .frame(width: 344)
            .frame(maxHeight: .infinity, alignment: .top)
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
            .tvLiquidGlass(.elevated, cornerRadius: 26)
            .focusSection()
            .onExitCommand {
                onRequestFocusTopNav?()
            }
            .onMoveCommand { direction in
                if direction == .left {
                    onRequestFocusTopNav?()
                }
            }

            // 右侧内容区：各个子面板高度解耦独立维护
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 32) {
                    switch selectedCategory {
                    case .sources:
                        SettingsSourcesPanel(
                            showingSourceDiagnostics: $showingSourceDiagnostics,
                            saveNotice: $saveNotice,
                            resetGuideNotice: sourceResetGuideNotice,
                            focusResetTrigger: sourceResetFocusTrigger,
                            onResetGuideDismissed: {
                                sourceResetGuideNotice = nil
                            }
                        )
                    case .playback:
                        SettingsPlaybackControlPanel()
                    case .desktop:
                        SettingsDesktopPanel()
                    case .sync:
                        SettingsSyncPanel(
                            onRequestFocusCategory: {
                                focusedCategory = .sync
                            }
                        )
                    case .cache:
                        SettingsStoragePanel()
                    case .releaseNotes:
                        SettingsReleaseNotesPanel()
                    case .help:
                        SettingsHelpPanel()
                    case .contact:
                        SettingsContactPanel()
                    case .about:
                        SettingsAboutPanel()
                    }
                }
                .padding(.top, 20)
                .padding(.bottom, 40)
                .padding(.leading, 32)
                .padding(.trailing, 48)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .scrollClipDisabled()
            .id(selectedCategory)
            .focusSection()
            .onMoveCommand { direction in
                if direction == .left {
                    focusedCategory = selectedCategory
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 48)
        .padding(.top, 12)
        .padding(.bottom, 28)
        .onChange(of: focusedCategory) { newCat in
            if let cat = newCat {
                selectedCategory = cat
            }
        }
        .onChange(of: focusSidebarTrigger) { _ in
            DispatchQueue.main.async {
                focusedCategory = selectedCategory
            }
        }
        .onExitCommand {
            if focusedCategory == nil {
                focusedCategory = selectedCategory
            } else {
                onRequestFocusTopNav?()
            }
        }
        .alert(isPresented: Binding(
            get: { saveNotice != nil },
            set: { if !$0 { saveNotice = nil } }
        )) {
            Alert(title: Text("提示"), message: Text(saveNotice ?? ""), dismissButton: .default(Text("好的")))
        }
        .sheet(isPresented: $showingSourceDiagnostics) {
            SourceDiagnosticsSheetView()
        }
        .onReceive(SettingsNavigationCoordinator.shared.$latestRequest) { request in
            guard let request else { return }
            applyNavigationRequest(request)
        }
        .onAppear {
            if let request = SettingsNavigationCoordinator.shared.latestRequest {
                applyNavigationRequest(request)
                return
            }
            let args = ProcessInfo.processInfo.arguments
            let testPage = ProcessInfo.processInfo.environment["TEST_PAGE"]
                ?? (args.firstIndex(of: "-testPage").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil })

            var targetCat = initialCategory
            if let testPage = testPage {
                if testPage == "settings_cache" {
                    targetCat = .cache
                } else if testPage == "settings_release_notes" {
                    targetCat = .releaseNotes
                } else if testPage == "settings_about" {
                    targetCat = .about
                } else if testPage == "settings_help" {
                    targetCat = .help
                } else if testPage == "settings_contact" {
                    targetCat = .contact
                } else if testPage == "settings_sync" {
                    targetCat = .sync
                } else if testPage == "settings_playback" {
                    targetCat = .playback
                } else if testPage == "settings_desktop" {
                    targetCat = .desktop
                } else if testPage == "settings_sources" || testPage == "settings" {
                    targetCat = .sources
                }
            }
            selectedCategory = targetCat
            if let testPage = testPage, testPage.hasPrefix("settings_") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    focusedCategory = targetCat
                }
            }

            if args.contains("-testCustomSource") {
                Task {
                    let dummyJS = """
                    const plugin = {
                        meta: {
                            id: "test_custom_spider",
                            name: "自定义测试爬虫",
                            version: "1.0.0",
                            author: "TestUser"
                        },
                        search: async function(keyword, page) { return []; },
                        detail: async function(id) { return {}; },
                        play: async function(url) { return { url: url }; }
                    };
                    plugin;
                    """
                    _ = try? await NativeRepository.shared.jsSourceSaveAndLoad(script: dummyJS, fileName: "test_custom_spider.js", autoSelect: false)
                    await jsService.refresh()
                }
            }
        }
    }

    private func applyNavigationRequest(_ request: SettingsNavigationCoordinator.Request) {
        selectedCategory = request.category
        if request.focusTarget == .resetOfficial {
            sourceResetGuideNotice = request.notice
            sourceResetFocusTrigger += 1
        }
        SettingsNavigationCoordinator.shared.consumeRequest(id: request.id)
    }
}

#Preview {
    SettingsView()
        .environmentObject(JSSourceService.shared)
        .background(TVColors.background)
}
