#include "ui/activities/DownloadsActivity.hpp"

#include "app/AppTheme.hpp"
#include "core/download/DownloadManager.hpp"

namespace thl {

#ifdef THL_HAVE_BOREALIS
brls::View* DownloadsActivity::createContentView() {
    auto* root = new brls::Box(brls::Axis::COLUMN);
    root->setPadding(20);

    auto* header = new brls::Box(brls::Axis::ROW);
    auto* title = new brls::Label();
    title->setText("离线下载管理");
    title->setFontSize(22);
    title->setGrow(1.0f);
    header->addView(title);

    auto* clearBtn = new brls::Button();
    clearBtn->setText("清理已完成");
    clearBtn->registerClickAction([this](brls::View*) {
        DownloadManager::instance().clearCompleted();
        refresh();
        return true;
    });
    header->addView(clearBtn);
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

void DownloadsActivity::refresh() {
    listBox_->clearViews();
    auto jobs = DownloadManager::instance().jobs();
    if (jobs.empty()) {
        auto* empty = new brls::Label();
        empty->setText("暂无下载任务");
        listBox_->addView(empty);
        return;
    }
    const auto& pal = AppTheme::instance().palette();
    for (const auto& job : jobs) {
        auto* row = new brls::Box(brls::Axis::ROW);
        row->setPadding(12);
        row->setMarginBottom(8);
        row->setCornerRadius(10);
        row->setBackgroundColor(nvgRGBA(pal.bgCard.r, pal.bgCard.g, pal.bgCard.b, 255));
        row->setAlignItems(brls::AlignItems::CENTER);

        auto* lbl = new brls::Label();
        std::string st = job.state == DownloadState::Completed ? "已完成"
                       : job.state == DownloadState::Downloading ? ("下载中 " + std::to_string(static_cast<int>(job.progress() * 100)) + "%")
                       : job.state == DownloadState::Decrypting ? "解密中"
                       : job.state == DownloadState::Paused ? "已暂停"
                       : job.state == DownloadState::Failed ? ("失败: " + job.errorMessage)
                       : "排队中";
        lbl->setText(job.dramaTitle + " 第" + std::to_string(job.episodeIndex) + "集 · " + st);
        lbl->setGrow(1.0f);
        row->addView(lbl);

        std::string jid = job.jobId;
        if (job.state == DownloadState::Downloading || job.state == DownloadState::Queued) {
            auto* pBtn = new brls::Button();
            pBtn->setText("暂停");
            pBtn->registerClickAction([this, jid](brls::View*) {
                DownloadManager::instance().pauseJob(jid);
                refresh();
                return true;
            });
            row->addView(pBtn);
        } else if (job.state == DownloadState::Paused || job.state == DownloadState::Failed) {
            auto* rBtn = new brls::Button();
            rBtn->setText("继续");
            rBtn->registerClickAction([this, jid](brls::View*) {
                DownloadManager::instance().resumeJob(jid);
                refresh();
                return true;
            });
            row->addView(rBtn);
        }
        auto* delBtn = new brls::Button();
        delBtn->setText("删除");
        delBtn->setMarginLeft(8);
        delBtn->registerClickAction([this, jid](brls::View*) {
            DownloadManager::instance().removeJob(jid, true);
            refresh();
            return true;
        });
        row->addView(delBtn);
        listBox_->addView(row);
    }
}
#endif

}
