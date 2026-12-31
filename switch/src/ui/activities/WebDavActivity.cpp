#include "ui/activities/WebDavActivity.hpp"

#include <thread>

#include "core/sync/WebDavSyncService.hpp"

namespace thl {

#ifdef THL_HAVE_BOREALIS
brls::View* WebDavActivity::createContentView() {
    auto* root = new brls::Box(brls::Axis::COLUMN);
    root->setPadding(24);
    auto cfg = std::make_shared<WebDavConfig>(WebDavSyncService::instance().loadConfig());

    auto* title = new brls::Label();
    title->setText("WebDAV 跨端加密同步");
    title->setFontSize(22);
    root->addView(title);

    auto* status = new brls::Label();
    status->setMarginTop(10);
    status->setText("格式与 Flutter / HarmonyOS / tvOS 完全互通（PBKDF2 + AES-256-GCM）");
    root->addView(status);

    auto addField = [&](const std::string& label, std::string& target, bool secret = false) {
        auto* cell = new brls::DetailCell();
        cell->setText(label);
        cell->setDetailText(secret ? (target.empty() ? "未设置" : "已设置") : (target.empty() ? "未填写" : target));
        cell->setMarginTop(8);
        cell->registerClickAction([cell, label, &target, secret, cfg](brls::View*) {
            brls::Application::getPlatform()->getImeManager()->openForText(
                [cell, &target, secret, cfg](std::string val) {
                    target = val;
                    WebDavSyncService::instance().saveConfig(*cfg);
                    cell->setDetailText(secret ? (val.empty() ? "未设置" : "已设置") : val);
                },
                label, label, 256, target);
            return true;
        });
        root->addView(cell);
    };

    addField("服务器地址", cfg->serverUrl);
    addField("用户名", cfg->username);
    addField("应用密码", cfg->password, true);
    addField("远端路径", cfg->remotePath);
    addField("加密密码（可选）", cfg->encryptionPassword, true);

    auto* btns = new brls::Box(brls::Axis::ROW);
    btns->setMarginTop(20);
    auto* testBtn = new brls::Button();
    testBtn->setText("测试连接");
    testBtn->setMarginRight(12);
    testBtn->registerClickAction([cfg, status](brls::View*) {
        status->setText("正在测试连接...");
        std::thread([cfg, status]() {
            std::string err;
            bool ok = WebDavSyncService::instance().testConnection(*cfg, &err);
            brls::sync([status, ok, err]() {
                status->setText(ok ? "WebDAV 连接成功" : ("连接失败: " + err));
            });
        }).detach();
        return true;
    });
    btns->addView(testBtn);

    auto* syncBtn = new brls::Button();
    syncBtn->setText("立即同步");
    syncBtn->registerClickAction([cfg, status](brls::View*) {
        status->setText("正在双向合并同步...");
        std::thread([cfg, status]() {
            auto r = WebDavSyncService::instance().syncNow(*cfg);
            brls::sync([status, r]() {
                status->setText(r.message);
                brls::Application::notify(r.message);
            });
        }).detach();
        return true;
    });
    btns->addView(syncBtn);
    root->addView(btns);

    root->registerAction("返回", brls::ControllerButton::BUTTON_B, [](brls::View*) {
        brls::Application::popActivity();
        return true;
    });
    return root;
}
#endif

}
