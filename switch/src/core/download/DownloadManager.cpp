#include "core/download/DownloadManager.hpp"

#include <algorithm>
#include <filesystem>
#include <thread>

#include <nlohmann/json.hpp>

#include "core/download/HlsDownloader.hpp"
#include "core/engine/CoreEngine.hpp"
#include "core/http/HttpClient.hpp"
#include "core/log/RuntimeLogger.hpp"
#include "core/player/CencDecryptor.hpp"
#include "core/storage/LocalStore.hpp"
#include "core/storage/StoragePaths.hpp"

using json = nlohmann::json;
namespace fs = std::filesystem;

namespace thl {

namespace {

std::string stateToString(DownloadState s) {
    switch (s) {
        case DownloadState::Queued: return "queued";
        case DownloadState::Downloading: return "downloading";
        case DownloadState::Decrypting: return "decrypting";
        case DownloadState::Paused: return "paused";
        case DownloadState::Completed: return "completed";
        case DownloadState::Failed: return "failed";
    }
    return "queued";
}

DownloadState stateFromString(const std::string& s) {
    if (s == "downloading") return DownloadState::Downloading;
    if (s == "decrypting") return DownloadState::Decrypting;
    if (s == "paused") return DownloadState::Paused;
    if (s == "completed") return DownloadState::Completed;
    if (s == "failed") return DownloadState::Failed;
    return DownloadState::Queued;
}

std::string sanitizeFileSegment(const std::string& raw) {
    std::string out;
    const std::string forbidden = "/\\<>:\"|?*";
    for (char c : raw) {
        out.push_back(forbidden.find(c) == std::string::npos ? c : '_');
    }
    return out.empty() ? "item" : out;
}

}

DownloadManager& DownloadManager::instance() {
    static DownloadManager inst;
    return inst;
}

void DownloadManager::load() {
    std::lock_guard<std::mutex> lock(mutex_);
    jobs_.clear();
    std::string raw = StoragePaths::readTextFile(StoragePaths::instance().downloadJobsFile());
    if (raw.empty()) return;
    json arr = json::parse(raw, nullptr, false);
    if (arr.is_discarded() || !arr.is_array()) return;
    for (const auto& j : arr) {
        if (!j.is_object()) continue;
        DownloadJob job;
        job.jobId = j.value("jobId", "");
        job.sourceId = j.value("sourceId", "");
        job.dramaId = j.value("dramaId", "");
        job.dramaTitle = j.value("dramaTitle", "");
        job.coverUrl = j.value("coverUrl", "");
        job.episodeIndex = j.value("episodeIndex", 1);
        job.episodeTitle = j.value("episodeTitle", "");
        job.episodeId = j.value("episodeId", "");
        job.rawUrl = j.value("rawUrl", "");
        job.flag = j.value("flag", "");
        job.quality = j.value("quality", 1080);
        job.localPath = j.value("localPath", "");
        job.downloadedBytes = j.value("downloadedBytes", static_cast<int64_t>(0));
        job.totalBytes = j.value("totalBytes", static_cast<int64_t>(0));
        job.state = stateFromString(j.value("state", "queued"));
        if (job.state == DownloadState::Downloading || job.state == DownloadState::Decrypting) {
            job.state = DownloadState::Paused;
        }
        job.errorMessage = j.value("errorMessage", "");
        job.createdAtMs = j.value("createdAtMs", static_cast<int64_t>(0));
        job.updatedAtMs = j.value("updatedAtMs", static_cast<int64_t>(0));
        if (!job.jobId.empty()) jobs_.push_back(job);
    }
}

void DownloadManager::save() const {
    std::lock_guard<std::mutex> lock(mutex_);
    saveLocked();
}

void DownloadManager::saveLocked() const {
    json arr = json::array();
    for (const auto& job : jobs_) {
        arr.push_back({
            {"jobId", job.jobId},
            {"sourceId", job.sourceId},
            {"dramaId", job.dramaId},
            {"dramaTitle", job.dramaTitle},
            {"coverUrl", job.coverUrl},
            {"episodeIndex", job.episodeIndex},
            {"episodeTitle", job.episodeTitle},
            {"episodeId", job.episodeId},
            {"rawUrl", job.rawUrl},
            {"flag", job.flag},
            {"quality", job.quality},
            {"localPath", job.localPath},
            {"downloadedBytes", job.downloadedBytes},
            {"totalBytes", job.totalBytes},
            {"state", stateToString(job.state)},
            {"errorMessage", job.errorMessage},
            {"createdAtMs", job.createdAtMs},
            {"updatedAtMs", job.updatedAtMs}
        });
    }
    StoragePaths::writeTextFile(StoragePaths::instance().downloadJobsFile(), arr.dump(2));
}

std::vector<DownloadJob> DownloadManager::jobs() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return jobs_;
}

std::string DownloadManager::findLocalFile(const std::string& dramaId, int episodeIndex) const {
    std::lock_guard<std::mutex> lock(mutex_);
    for (const auto& job : jobs_) {
        if (job.dramaId == dramaId && job.episodeIndex == episodeIndex &&
            job.state == DownloadState::Completed && StoragePaths::fileExists(job.localPath)) {
            return job.localPath;
        }
    }
    return "";
}

int DownloadManager::enqueueRange(const DramaDetail& detail, const EpisodeRangeSelection& range, int quality) {
    int added = 0;
    auto batches = range.splitIntoBatches();
    for (const auto& b : batches) {
        for (const auto& ep : detail.episodes) {
            if (ep.index >= b.first && ep.index <= b.second) {
                if (enqueueEpisode(detail, ep, quality)) ++added;
            }
        }
    }
    return added;
}

bool DownloadManager::enqueueEpisode(const DramaDetail& detail, const EpisodeInfo& ep, int quality) {
    std::string jobId = detail.id + "_ep" + std::to_string(ep.index);
    {
        std::lock_guard<std::mutex> lock(mutex_);
        for (const auto& existing : jobs_) {
            if (existing.jobId == jobId && existing.state != DownloadState::Failed) {
                return false;
            }
        }
        std::string dramaDir = StoragePaths::instance().downloadsDir() + "/" + sanitizeFileSegment(detail.id);
        StoragePaths::ensureDirectory(dramaDir);
        DownloadJob job;
        job.jobId = jobId;
        job.sourceId = detail.source;
        job.dramaId = detail.id;
        job.dramaTitle = detail.title;
        job.coverUrl = detail.coverUrl;
        job.episodeIndex = ep.index;
        job.episodeTitle = ep.title;
        job.episodeId = ep.episodeId;
        job.rawUrl = ep.rawUrl;
        job.flag = ep.flag;
        job.quality = quality;
        job.localPath = dramaDir + "/ep_" + std::to_string(ep.index) + ".mp4";
        job.state = DownloadState::Queued;
        job.createdAtMs = RuntimeLogger::nowMs();
        job.updatedAtMs = job.createdAtMs;
        jobs_.push_back(job);
        saveLocked();
    }
    pumpQueue();
    return true;
}

void DownloadManager::pauseJob(const std::string& jobId) {
    std::lock_guard<std::mutex> lock(mutex_);
    auto it = cancelFlags_.find(jobId);
    if (it != cancelFlags_.end()) it->second->store(true);
    for (auto& j : jobs_) {
        if (j.jobId == jobId && (j.state == DownloadState::Downloading || j.state == DownloadState::Queued)) {
            j.state = DownloadState::Paused;
            j.updatedAtMs = RuntimeLogger::nowMs();
        }
    }
    saveLocked();
}

void DownloadManager::resumeJob(const std::string& jobId) {
    {
        std::lock_guard<std::mutex> lock(mutex_);
        for (auto& j : jobs_) {
            if (j.jobId == jobId && (j.state == DownloadState::Paused || j.state == DownloadState::Failed)) {
                j.state = DownloadState::Queued;
                j.errorMessage.clear();
                j.updatedAtMs = RuntimeLogger::nowMs();
            }
        }
        saveLocked();
    }
    pumpQueue();
}

void DownloadManager::retryJob(const std::string& jobId) {
    resumeJob(jobId);
}

void DownloadManager::removeJob(const std::string& jobId, bool deleteFile) {
    std::lock_guard<std::mutex> lock(mutex_);
    auto cf = cancelFlags_.find(jobId);
    if (cf != cancelFlags_.end()) cf->second->store(true);
    for (auto it = jobs_.begin(); it != jobs_.end(); ++it) {
        if (it->jobId == jobId) {
            if (deleteFile) {
                std::error_code ec;
                fs::remove(it->localPath, ec);
                fs::remove(it->localPath + ".part", ec);
            }
            jobs_.erase(it);
            break;
        }
    }
    saveLocked();
}

void DownloadManager::clearCompleted() {
    std::lock_guard<std::mutex> lock(mutex_);
    jobs_.erase(std::remove_if(jobs_.begin(), jobs_.end(),
                               [](const DownloadJob& j) { return j.state == DownloadState::Completed; }),
                jobs_.end());
    saveLocked();
}

void DownloadManager::pumpQueue() {
    int maxConc = LocalStore::instance().preferences().maxConcurrentDownloads;
    while (activeCount_.load() < maxConc) {
        std::string nextId;
        {
            std::lock_guard<std::mutex> lock(mutex_);
            for (auto& j : jobs_) {
                if (j.state == DownloadState::Queued) {
                    j.state = DownloadState::Downloading;
                    j.updatedAtMs = RuntimeLogger::nowMs();
                    nextId = j.jobId;
                    cancelFlags_[nextId] = std::make_shared<std::atomic<bool>>(false);
                    break;
                }
            }
            if (nextId.empty()) break;
            saveLocked();
        }
        activeCount_.fetch_add(1);
        std::thread([this, nextId]() {
            runJob(nextId);
            activeCount_.fetch_sub(1);
            pumpQueue();
        }).detach();
    }
}

void DownloadManager::runJob(std::string jobId) {
    DownloadJob job;
    std::shared_ptr<std::atomic<bool>> cancelFlag;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        auto it = std::find_if(jobs_.begin(), jobs_.end(),
                               [&](const DownloadJob& j) { return j.jobId == jobId; });
        if (it == jobs_.end()) return;
        job = *it;
        cancelFlag = cancelFlags_[jobId];
    }

    PlayResult play = CoreEngine::instance().resolvePlayback(job.flag, job.rawUrl, job.quality, job.dramaId);
    auto updateState = [&](DownloadState st, const std::string& err, int64_t dl = -1, int64_t tot = -1) {
        std::lock_guard<std::mutex> lock(mutex_);
        for (auto& j : jobs_) {
            if (j.jobId == jobId) {
                j.state = st;
                j.errorMessage = err;
                if (dl >= 0) j.downloadedBytes = dl;
                if (tot >= 0) j.totalBytes = tot;
                j.updatedAtMs = RuntimeLogger::nowMs();
                break;
            }
        }
        saveLocked();
    };

    if (play.url.empty()) {
        updateState(DownloadState::Failed, play.error.empty() ? "无法解析下载地址" : play.error);
        return;
    }

    std::string partPath = job.localPath + ".part";
    std::string err;
    bool ok = false;
    auto onProgress = [&](int64_t dl, int64_t tot) {
        std::lock_guard<std::mutex> lock(mutex_);
        for (auto& j : jobs_) {
            if (j.jobId == jobId) {
                j.downloadedBytes = dl;
                j.totalBytes = tot;
                break;
            }
        }
    };

    if (HlsDownloader::isHlsUrl(play.url)) {
        ok = HlsDownloader::downloadAndMerge(play.url, play.headers, partPath, cancelFlag.get(), onProgress, &err);
    } else {
        int64_t resumeOffset = 0;
        std::error_code ec;
        if (fs::exists(partPath, ec)) {
            resumeOffset = static_cast<int64_t>(fs::file_size(partPath, ec));
        }
        ok = HttpClient::instance().downloadToFile(play.url, play.headers, partPath, resumeOffset,
                                                   cancelFlag.get(), onProgress, &err);
    }

    if (cancelFlag && cancelFlag->load()) {
        updateState(DownloadState::Paused, "");
        return;
    }
    if (!ok) {
        updateState(DownloadState::Failed, err.empty() ? "下载失败" : err);
        return;
    }

    if (play.isEncrypted()) {
        updateState(DownloadState::Decrypting, "");
        if (!CencDecryptor::decryptFileInPlace(partPath, play.decryptionKey)) {
            std::error_code rmEc;
            fs::remove(partPath, rmEc);
            updateState(DownloadState::Failed, "CENC 解密失败");
            return;
        }
    }

    std::error_code ec;
    fs::rename(partPath, job.localPath, ec);
    if (ec) {
        updateState(DownloadState::Failed, "重命名文件失败");
        return;
    }
    int64_t finalSize = static_cast<int64_t>(fs::file_size(job.localPath, ec));
    updateState(DownloadState::Completed, "", finalSize, finalSize);
}

}
