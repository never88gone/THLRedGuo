#include "ui/activities/SearchActivity.hpp"

#include <thread>

#include "core/engine/CoreEngine.hpp"
#include "core/storage/LocalStore.hpp"
#include "ui/activities/DetailActivity.hpp"
#include "ui/components/DramaCard.hpp"

namespace thl {

#ifdef THL_HAVE_BOREALIS
brls::View* SearchActivity::createContentView() {
    auto* root = new brls::Box(brls::Axis::COLUMN);
    root->setPadding(20);

    auto* top = new brls::Box(brls::Axis::ROW);
    auto* inputBtn = new brls::Button();
    inputBtn->setText("输入关键词搜索...");
    inputBtn->setGrow(1.0f);
    inputBtn->registerClickAction([this](brls::View*) {
        brls::Application::getPlatform()->getImeManager()->openForText(
            [this](std::string kw) {
                if (!kw.empty()) runSearch(kw);
            },
            "搜索短剧", "输入剧名或关键词", 64, "");
        return true;
    });
    top->addView(inputBtn);
    root->addView(top);

    statusLabel_ = new brls::Label();
    statusLabel_->setText("点击上方按钮输入搜索关键词");
    statusLabel_->setMarginTop(12);
    root->addView(statusLabel_);

    auto* scroll = new brls::ScrollingFrame();
    scroll->setGrow(1.0f);
    scroll->setMarginTop(12);
    resultsBox_ = new brls::Box(brls::Axis::COLUMN);
    scroll->setContentView(resultsBox_);
    root->addView(scroll);

    root->registerAction("返回", brls::ControllerButton::BUTTON_B, [](brls::View*) {
        brls::Application::popActivity();
        return true;
    });
    return root;
}

void SearchActivity::runSearch(const std::string& keyword) {
    LocalStore::instance().addSearchKeyword(keyword);
    statusLabel_->setText("正在搜索「" + keyword + "」...");
    std::thread([this, keyword]() {
        auto items = CoreEngine::instance().searchDramas(keyword, 1);
        brls::sync([this, keyword, items]() {
            resultsBox_->clearViews();
            const int cols = 5;
            brls::Box* row = nullptr;
            for (size_t i = 0; i < items.size(); ++i) {
                if (i % cols == 0) {
                    row = new brls::Box(brls::Axis::ROW);
                    row->setMarginBottom(14);
                    resultsBox_->addView(row);
                }
                auto* card = new DramaCard(items[i], [](const DramaItem& d) {
                    brls::Application::pushActivity(new DetailActivity(d.id, d.title));
                });
                card->setMarginRight(12);
                row->addView(card);
            }
            statusLabel_->setText(items.empty() ? ("未找到「" + keyword + "」相关结果")
                                                : ("搜索到 " + std::to_string(items.size()) + " 部短剧"));
        });
    }).detach();
}
#endif

}
