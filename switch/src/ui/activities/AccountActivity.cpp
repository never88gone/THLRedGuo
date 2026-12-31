#include "ui/activities/AccountActivity.hpp"

#include <thread>

#include "core/account/LanPairingService.hpp"

namespace thl {

#ifdef THL_HAVE_BOREALIS
AccountActivity::~AccountActivity() {
    alive_->store(false);
    qrPollTimer_.stop();
    LanPairingService::instance().setOnPaired(nullptr);
    LanPairingService::instance().stop();
}

brls::View* AccountActivity::createContentView() {
    auto* scroll = new brls::ScrollingFrame();
    auto* root = new brls::Box(brls::Axis::COLUMN);
    root->setPadding(24);

    auto* title = new brls::Label();
    title->setText("账号登录与局域网配对");
    title->setFontSize(22);
    root->addView(title);

    infoLabel_ = new brls::Label();
    infoLabel_->setMarginTop(14);
    root->addView(infoLabel_);

    statusLabel_ = new brls::Label();
    statusLabel_->setMarginTop(10);
    statusLabel_->setTextColor(nvgRGB(255, 160, 120));
    root->addView(statusLabel_);

    pairLabel_ = new brls::Label();
    pairLabel_->setMarginTop(10);
    pairLabel_->setTextColor(nvgRGB(185, 190, 210));
    root->addView(pairLabel_);

    auto* qrBtn = new brls::Button();
    qrBtn->setStyle(&brls::BUTTONSTYLE_PRIMARY);
    qrBtn->setText("获取红果扫码登录链接");
    qrBtn->setTextColor(nvgRGB(255, 255, 255));
    qrBtn->setMarginTop(18);
    qrBtn->registerClickAction([this](brls::View*) {
        startQrFlow();
        return true;
    });
    root->addView(qrBtn);

    auto* smsBtn = new brls::Button();
    smsBtn->setText("手机号验证码登录");
    smsBtn->setMarginTop(10);
    smsBtn->registerClickAction([this](brls::View*) {
        startSmsFlow();
        return true;
    });
    root->addView(smsBtn);

    auto* pairBtn = new brls::Button();
    pairBtn->setText("启动局域网加密配对（对齐手机端）");
    pairBtn->setMarginTop(10);
    pairBtn->registerClickAction([this](brls::View*) {
        if (LanPairingService::instance().start(18765, false)) {
            auto alive = alive_;
            LanPairingService::instance().setOnPaired([this, alive](const AccountSession& s) {
                brls::sync([this, alive, s]() {
                    if (!alive->load()) return;
                    brls::Application::notify("已配对账号: " + s.nickname);
                    statusLabel_->setText("局域网配对成功：" + s.nickname);
                    refresh();
                });
            });
            pairLabel_->setText("本机地址: " + LanPairingService::instance().localAddress() +
                                "  配对码: " + LanPairingService::instance().pairingCode() +
                                "\n配对协议: " + LanPairingService::instance().pairingUri());
            statusLabel_->setText("已开启加密配对服务（120 秒内有效）");
        } else {
            pairLabel_->setText("启动配对服务失败，请确认 Switch 已连接局域网 Wi-Fi");
        }
        return true;
    });
    root->addView(pairBtn);

    auto* verifyBtn = new brls::Button();
    verifyBtn->setText("校验当前登录状态");
    verifyBtn->setMarginTop(10);
    verifyBtn->registerClickAction([this](brls::View*) {
        statusLabel_->setText("正在向官方接口校验会话...");
        auto alive = alive_;
        std::thread([this, alive]() {
            auto r = AccountService::instance().verifyCurrentSession();
            brls::sync([this, alive, r]() {
                if (!alive->load()) return;
                statusLabel_->setText(r.message);
                refresh();
            });
        }).detach();
        return true;
    });
    root->addView(verifyBtn);

    auto* logoutBtn = new brls::Button();
    logoutBtn->setText("退出当前账号");
    logoutBtn->setMarginTop(10);
    logoutBtn->registerClickAction([this](brls::View*) {
        qrPollTimer_.stop();
        AccountService::instance().logout();
        refresh();
        statusLabel_->setText("已退出登录");
        brls::Application::notify("已退出登录");
        return true;
    });
    root->addView(logoutBtn);

    scroll->setContentView(root);
    scroll->registerAction("返回", brls::ControllerButton::BUTTON_B, [](brls::View*) {
        brls::Application::popActivity();
        return true;
    });
    refresh();
    return scroll;
}

void AccountActivity::startQrFlow() {
    qrPollTimer_.stop();
    statusLabel_->setText("正在申请官方扫码登录会话...");
    auto alive = alive_;
    std::thread([this, alive]() {
        QrLoginTicket ticket = AccountService::instance().startQrLogin();
        brls::sync([this, alive, ticket]() {
            if (!alive->load()) return;
            if (!ticket.ok) {
                statusLabel_->setText("获取二维码失败: " + ticket.error);
                return;
            }
            qrTicket_ = ticket;
            pairLabel_->setText("请在手机打开红果登录确认页：\n" + ticket.qrUrl);
            statusLabel_->setText("等待手机扫码确认中...");
            qrPollTimer_.setCallback([this, alive]() {
                if (!alive->load() || qrPolling_.exchange(true)) return;
                QrLoginTicket copy = qrTicket_;
                std::thread([this, alive, copy]() mutable {
                    QrPollResult pr = AccountService::instance().pollQrLogin(copy);
                    brls::sync([this, alive, copy, pr]() {
                        qrPolling_.store(false);
                        if (!alive->load()) return;
                        qrTicket_ = copy;
                        statusLabel_->setText(pr.message);
                        if (pr.loggedIn || pr.status == "expired" || pr.status == "error") {
                            qrPollTimer_.stop();
                            refresh();
                        }
                    });
                }).detach();
            });
            qrPollTimer_.start(3000);
        });
    }).detach();
}

void AccountActivity::startSmsFlow() {
    auto alive = alive_;
    auto jar = smsCookies_;
    brls::Application::getPlatform()->getImeManager()->openForText(
        [this, alive, jar](std::string phone) {
            if (!alive->load() || phone.empty()) return;
            smsPhone_ = phone;
            statusLabel_->setText("正在发送短信验证码...");
            std::thread([this, alive, jar, phone]() {
                auto sendRes = AccountService::instance().sendPhoneSms(phone, *jar);
                brls::sync([this, alive, jar, phone, sendRes]() {
                    if (!alive->load()) return;
                    statusLabel_->setText(sendRes.message);
                    if (!sendRes.ok) return;
                    brls::Application::getPlatform()->getImeManager()->openForText(
                        [this, alive, jar, phone](std::string code) {
                            if (!alive->load() || code.empty()) return;
                            statusLabel_->setText("正在提交验证码登录...");
                            std::thread([this, alive, jar, phone, code]() {
                                auto loginRes = AccountService::instance().loginWithPhoneCode(phone, code, *jar);
                                brls::sync([this, alive, loginRes]() {
                                    if (!alive->load()) return;
                                    statusLabel_->setText(loginRes.message);
                                    if (loginRes.ok) {
                                        brls::Application::notify(loginRes.message);
                                        refresh();
                                    }
                                });
                            }).detach();
                        },
                        "输入短信验证码", "请输入收到的 4~6 位验证码", 8, "");
                });
            }).detach();
        },
        "手机号登录", "请输入中国大陆手机号 (+86)", 16, "");
}

void AccountActivity::refresh() {
    auto s = AccountService::instance().session();
    infoLabel_->setText(s.loggedIn ? ("当前已登录：" + s.nickname + (s.userId.empty() ? "" : (" (" + s.userId + ")")))
                                   : "当前未登录（支持扫码登录、短信登录与手机局域网加密配对）");
}
#endif

}
