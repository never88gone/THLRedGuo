#include "ui/activities/SourcesActivity.hpp"

#include <thread>

#include "core/engine/CoreEngine.hpp"
#include "core/js/SourceManager.hpp"

namespace thl {

#ifdef THL_HAVE_BOREALIS
brls::View* SourcesActivity::createContentView() {
    auto* root = new brls::Box(brls::Axis::COLUMN);
    root->setPadding(24);

    auto* header = new brls::Box(brls::Axis::ROW);
    auto* title = new brls::Label();
    title->setText("数据源管理");
    title->setFontSize(22);
    title->setGrow(1.0f);
    header->addView(title);

    auto* importBtn = new brls::Button();
    importBtn->setText("从 URL 导入 .js");
    importBtn->registerClickAction([this](brls::View*) {
        brls::Application::getPlatform()->getImeManager()->openForText(
            [this](std::string url) {
                if (url.empty()) return;
                std::thread([this, url]() {
                    std::string err;
                    bool ok = SourceManager::instance().importFromUrl(url, &err);
                    brls::sync([this, ok, err]() {
                        brls::Application::notify(ok ? "导入成功" : ("导入失败: " + err));
                        refresh();
                    });
                }).detach();
            },
            "导入外部数据源", "请输入以 .js 结尾的 HTTP/HTTPS 地址", 512, "");
        return true;
    });
    header->addView(importBtn);
    root->addView(header);

    auto* scroll = new brls::ScrollingFrame();
    scroll->setGrow(1.0f);
    scroll->setMarginTop(12);
    listBox_ = new brls::Box(brls::Axis::COLUMN);
    scroll->setContentView(listBox_);
    root->addView(scroll);

    root->registerAction("返回", brls::ControllerButton::BUTTON_B, [](brls::View*) {
        brls::Application::popActivity();
        return true;
    });
    refresh();
    return root;
}

void SourcesActivity::refresh() {
    listBox_->clearViews();
    SourceManager::instance().scan();
    std::string activeId = CoreEngine::instance().activeSourceId();
    for (const auto& src : SourceManager::instance().sources()) {
        auto* cell = new brls::DetailCell();
        cell->setText(src.name + (src.builtIn ? " (内置)" : " (外部)"));
        cell->setDetailText(std::string(src.id == activeId ? "当前使用 · " : "") + "v" + src.version);
        cell->setMarginBottom(8);
        std::string sid = src.id;
        cell->registerClickAction([this, sid](brls::View*) {
            if (CoreEngine::instance().switchSource(sid)) {
                brls::Application::notify("已切换数据源");
                refresh();
            }
            return true;
        });
        listBox_->addView(cell);
    }
}
#endif

}
