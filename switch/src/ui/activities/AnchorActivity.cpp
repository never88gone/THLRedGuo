#include "ui/activities/AnchorActivity.hpp"

#include <thread>

#include "core/engine/CoreEngine.hpp"
#include "ui/activities/DetailActivity.hpp"
#include "ui/components/DramaCard.hpp"

namespace thl {

#ifdef THL_HAVE_BOREALIS
AnchorActivity::AnchorActivity(std::string userId) : userId_(std::move(userId)) {}

brls::View* AnchorActivity::createContentView() {
    auto* root = new brls::Box(brls::Axis::COLUMN);
    root->setPadding(24);
    auto* nameLabel = new brls::Label();
    nameLabel->setFontSize(22);
    nameLabel->setText("正在加载创作者主页...");
    root->addView(nameLabel);

    auto* scroll = new brls::ScrollingFrame();
    scroll->setGrow(1.0f);
    scroll->setMarginTop(14);
    auto* worksBox = new brls::Box(brls::Axis::COLUMN);
    scroll->setContentView(worksBox);
    root->addView(scroll);

    std::string uid = userId_;
    std::thread([nameLabel, worksBox, uid]() {
        auto profile = CoreEngine::instance().getCreatorProfile(uid);
        auto works = CoreEngine::instance().getCreatorWorks(uid);
        brls::sync([nameLabel, worksBox, profile, works]() {
            nameLabel->setText(profile.nickname.empty() ? "创作者作品" : profile.nickname);
            const int cols = 5;
            brls::Box* row = nullptr;
            for (size_t i = 0; i < works.size(); ++i) {
                if (i % cols == 0) {
                    row = new brls::Box(brls::Axis::ROW);
                    row->setMarginBottom(14);
                    worksBox->addView(row);
                }
                auto* card = new DramaCard(works[i], [](const DramaItem& d) {
                    brls::Application::pushActivity(new DetailActivity(d.id, d.title));
                });
                card->setMarginRight(12);
                row->addView(card);
            }
        });
    }).detach();

    root->registerAction("返回", brls::ControllerButton::BUTTON_B, [](brls::View*) {
        brls::Application::popActivity();
        return true;
    });
    return root;
}
#endif

}
