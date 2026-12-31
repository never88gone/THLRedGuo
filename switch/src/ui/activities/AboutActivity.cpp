#include "ui/activities/AboutActivity.hpp"

#include <thread>

#include "core/log/RuntimeLogger.hpp"
#include "core/update/AppUpdateService.hpp"

namespace thl {

#ifdef THL_HAVE_BOREALIS
brls::View* AboutActivity::createContentView() {
    auto* root = new brls::Box(brls::Axis::COLUMN);
    root->setPadding(24);

    auto* headerRow = new brls::Box(brls::Axis::ROW);
    headerRow->setAlignItems(brls::AlignItems::CENTER);
    auto* iconBox = new brls::Box(brls::Axis::ROW);
    iconBox->setWidth(64);
    iconBox->setHeight(64);
    iconBox->setCornerRadius(14);
    iconBox->setClipsToBounds(true);
    auto* iconImg = new brls::Image();
    iconImg->setWidth(64);
    iconImg->setHeight(64);
    iconImg->setScalingType(brls::ImageScalingType::FILL);
    iconImg->setImageFromRes("img/app_icon.png");
    iconBox->addView(iconImg);
    headerRow->addView(iconBox);

    auto* titleCol = new brls::Box(brls::Axis::COLUMN);
    titleCol->setMarginLeft(16);
    auto* title = new brls::Label();
    title->setText("糖葫芦Haw (THLRedLook) · Nintendo Switch");
    title->setFontSize(22);
    titleCol->addView(title);

    auto* ver = new brls::Label();
    std::string verText = "版本：" THL_APP_VERSION;
#ifdef THL_APP_BUILD_NUMBER
    std::string buildStr = THL_APP_BUILD_NUMBER;
    if (!buildStr.empty() && buildStr != "0") {
        verText += " (Build " + buildStr + ")";
    }
#endif
    verText += " | 作者：" THL_APP_AUTHOR;
    ver->setText(verText);
    ver->setMarginTop(6);
    titleCol->addView(ver);
    headerRow->addView(titleCol);
    root->addView(headerRow);

    auto* desc = new brls::Label();
    desc->setText("纯本地端侧运行，支持 CENC 流式解密、libmpv 硬件解码、QuickJS 多源引擎、WebDAV 跨端同步与 Joy-Con 原生交互。");
    desc->setMarginTop(12);
    root->addView(desc);

    auto* updateStatus = new brls::Label();
    updateStatus->setMarginTop(16);
    updateStatus->setText("点击下方按钮检查 GitHub Releases 最新版本");
    root->addView(updateStatus);

    auto* checkBtn = new brls::Button();
    checkBtn->setText("检查更新");
    checkBtn->setMarginTop(12);
    checkBtn->registerClickAction([updateStatus](brls::View*) {
        updateStatus->setText("正在检查更新...");
        std::thread([updateStatus]() {
            std::string err;
            auto info = AppUpdateService::instance().checkUpdate(THL_APP_VERSION, &err);
            brls::sync([updateStatus, info, err]() {
                if (!err.empty()) {
                    updateStatus->setText(err);
                } else if (info.hasUpdate) {
                    updateStatus->setText("发现新版本 " + info.remoteTagName + (info.summary.empty() ? "" : ("\n" + info.summary)));
                } else {
                    updateStatus->setText("当前已是最新版本 (" + info.currentVersion + ")");
                }
            });
        }).detach();
        return true;
    });
    root->addView(checkBtn);

    auto* logBtn = new brls::Button();
    logBtn->setText("导出运行日志摘要");
    logBtn->setMarginTop(12);
    logBtn->registerClickAction([updateStatus](brls::View*) {
        auto text = RuntimeLogger::instance().exportText();
        updateStatus->setText("已采集日志字节数：" + std::to_string(text.size()));
        return true;
    });
    root->addView(logBtn);

    root->registerAction("返回", brls::ControllerButton::BUTTON_B, [](brls::View*) {
        brls::Application::popActivity();
        return true;
    });
    return root;
}
#endif

}
