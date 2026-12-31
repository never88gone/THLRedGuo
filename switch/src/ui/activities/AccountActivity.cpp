#include "ui/activities/AccountActivity.hpp"

#include "core/account/AccountService.hpp"
#include "core/account/LanPairingService.hpp"

namespace thl {

#ifdef THL_HAVE_BOREALIS
AccountActivity::~AccountActivity() {
    LanPairingService::instance().stop();
}

brls::View* AccountActivity::createContentView() {
    auto* root = new brls::Box(brls::Axis::COLUMN);
    root->setPadding(24);

    auto* title = new brls::Label();
    title->setText("账号与局域网配对");
    title->setFontSize(22);
    root->addView(title);

    infoLabel_ = new brls::Label();
    infoLabel_->setMarginTop(16);
    root->addView(infoLabel_);

    pairLabel_ = new brls::Label();
    pairLabel_->setMarginTop(12);
    root->addView(pairLabel_);

    auto* pairBtn = new brls::Button();
    pairBtn->setText("启动局域网接收配对");
    pairBtn->setMarginTop(20);
    pairBtn->registerClickAction([this](brls::View*) {
        if (LanPairingService::instance().start(18765)) {
            LanPairingService::instance().setOnPaired([this](const AccountSession& s) {
                brls::sync([this, s]() {
                    brls::Application::notify("已配对账号: " + s.nickname);
                    refresh();
                });
            });
            pairLabel_->setText("配对地址: " + LanPairingService::instance().localAddress() +
                                "  配对码: " + LanPairingService::instance().pairingCode());
        } else {
            pairLabel_->setText("启动配对服务失败");
        }
        return true;
    });
    root->addView(pairBtn);

    auto* logoutBtn = new brls::Button();
    logoutBtn->setText("退出当前账号");
    logoutBtn->setMarginTop(12);
    logoutBtn->registerClickAction([this](brls::View*) {
        AccountService::instance().logout();
        refresh();
        brls::Application::notify("已退出登录");
        return true;
    });
    root->addView(logoutBtn);

    root->registerAction("返回", brls::ControllerButton::BUTTON_B, [](brls::View*) {
        brls::Application::popActivity();
        return true;
    });
    refresh();
    return root;
}

void AccountActivity::refresh() {
    auto s = AccountService::instance().session();
    infoLabel_->setText(s.loggedIn ? ("当前已登录：" + s.nickname + " (" + s.userId + ")")
                                   : "当前未登录（可使用手机端通过局域网配对推送会话）");
}
#endif

}
