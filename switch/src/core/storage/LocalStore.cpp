#include "core/storage/LocalStore.hpp"

#include <algorithm>

#include <nlohmann/json.hpp>

#include "core/log/RuntimeLogger.hpp"
#include "core/storage/StoragePaths.hpp"

using json = nlohmann::json;

namespace thl {

namespace {

constexpr int64_t kTombstoneTtlMs = 30LL * 24 * 60 * 60 * 1000;

json dramaToJson(const DramaItem& d) {
    return {
        {"id", d.id},
        {"title", d.title},
        {"coverUrl", d.coverUrl},
        {"remarks", d.remarks},
        {"episodeCount", d.episodeCount},
        {"intro", d.intro},
        {"tags", d.tags},
        {"category", d.category},
        {"source", d.source},
        {"author", d.author},
        {"heat", d.heat},
        {"onlineDate", d.onlineDate},
        {"releaseStatus", d.releaseStatus},
        {"onlineSubscribed", d.onlineSubscribed},
        {"contentType", d.contentType},
        {"itemType", d.itemType}
    };
}

DramaItem dramaFromJson(const json& j) {
    DramaItem d;
    d.id = j.value("id", "");
    d.title = j.value("title", "");
    d.coverUrl = j.value("coverUrl", "");
    d.remarks = j.value("remarks", "");
    d.episodeCount = j.value("episodeCount", 0);
    d.intro = j.value("intro", "");
    if (j.contains("tags") && j["tags"].is_array()) {
        for (const auto& t : j["tags"]) {
            if (t.is_string()) d.tags.push_back(t.get<std::string>());
        }
    }
    d.category = j.value("category", "");
    d.source = j.value("source", "");
    d.author = j.value("author", "");
    d.heat = j.value("heat", "");
    d.onlineDate = j.value("onlineDate", "");
    d.releaseStatus = j.value("releaseStatus", "");
    d.onlineSubscribed = j.value("onlineSubscribed", false);
    d.contentType = j.value("contentType", 0);
    d.itemType = j.value("itemType", 0);
    return d;
}

json historyToJson(const WatchHistoryItem& h) {
    return {
        {"dramaId", h.dramaId},
        {"title", h.title},
        {"coverUrl", h.coverUrl},
        {"episode", h.episode},
        {"episodeId", h.episodeId},
        {"positionMs", h.positionMs},
        {"durationMs", h.durationMs},
        {"updatedAtMs", h.updatedAtMs}
    };
}

WatchHistoryItem historyFromJson(const json& j) {
    WatchHistoryItem h;
    h.dramaId = j.value("dramaId", j.value("id", ""));
    h.title = j.value("title", "");
    h.coverUrl = j.value("coverUrl", "");
    h.episode = j.value("episode", 1);
    h.episodeId = j.value("episodeId", "");
    h.positionMs = j.value("positionMs", static_cast<int64_t>(0));
    h.durationMs = j.value("durationMs", static_cast<int64_t>(0));
    h.updatedAtMs = j.value("updatedAtMs", static_cast<int64_t>(0));
    return h;
}

json prefsToJson(const UserPreferences& p) {
    return {
        {"activeSource", p.activeSource},
        {"themeMode", p.themeMode},
        {"danmakuEnabled", p.danmakuEnabled},
        {"playbackSpeed", p.playbackSpeed},
        {"preferredQuality", p.preferredQuality},
        {"autoAdvance", p.autoAdvance},
        {"verticalEpisodeSwipe", p.verticalEpisodeSwipe},
        {"quietEpisodeAdvance", p.quietEpisodeAdvance},
        {"fillMode", p.fillMode},
        {"privacyLockEnabled", p.privacyLockEnabled},
        {"privacyPinHash", p.privacyPinHash},
        {"showPrivateLibrary", p.showPrivateLibrary},
        {"checkUpdateOnStart", p.checkUpdateOnStart},
        {"maxConcurrentDownloads", p.maxConcurrentDownloads},
        {"updatedAtMs", p.updatedAtMs}
    };
}

UserPreferences prefsFromJson(const json& j) {
    UserPreferences p;
    p.activeSource = j.value("activeSource", "hongguo");
    p.themeMode = j.value("themeMode", "dark");
    p.danmakuEnabled = j.value("danmakuEnabled", true);
    p.playbackSpeed = j.value("playbackSpeed", 1.0f);
    p.preferredQuality = j.value("preferredQuality", 1080);
    p.autoAdvance = j.value("autoAdvance", true);
    p.verticalEpisodeSwipe = j.value("verticalEpisodeSwipe", true);
    p.quietEpisodeAdvance = j.value("quietEpisodeAdvance", false);
    p.fillMode = j.value("fillMode", "contain");
    p.privacyLockEnabled = j.value("privacyLockEnabled", false);
    p.privacyPinHash = j.value("privacyPinHash", "");
    p.showPrivateLibrary = j.value("showPrivateLibrary", false);
    p.checkUpdateOnStart = j.value("checkUpdateOnStart", true);
    p.maxConcurrentDownloads = std::max(1, std::min(4, j.value("maxConcurrentDownloads", 2)));
    p.updatedAtMs = j.value("updatedAtMs", static_cast<int64_t>(0));
    return p;
}

}

LocalStore& LocalStore::instance() {
    static LocalStore inst;
    return inst;
}

void LocalStore::load() {
    std::lock_guard<std::mutex> lock(mutex_);
    std::string raw = StoragePaths::readTextFile(StoragePaths::instance().storeFile());
    if (raw.empty()) return;
    json j = json::parse(raw, nullptr, false);
    if (j.is_discarded() || !j.is_object()) return;

    dramas_.clear();
    if (j.contains("dramas") && j["dramas"].is_array()) {
        for (const auto& item : j["dramas"]) {
            if (item.is_object()) dramas_.push_back(dramaFromJson(item));
        }
    }
    follows_.clear();
    if (j.contains("follows") && j["follows"].is_array()) {
        for (const auto& id : j["follows"]) {
            if (id.is_string()) follows_.push_back(id.get<std::string>());
        }
    }
    history_.clear();
    if (j.contains("history") && j["history"].is_array()) {
        for (const auto& item : j["history"]) {
            if (item.is_object()) history_.push_back(historyFromJson(item));
        }
    }
    deletedFollows_.clear();
    if (j.contains("deletedFollows") && j["deletedFollows"].is_object()) {
        for (auto it = j["deletedFollows"].begin(); it != j["deletedFollows"].end(); ++it) {
            if (it.value().is_number()) deletedFollows_[it.key()] = it.value().get<int64_t>();
        }
    }
    deletedHistory_.clear();
    if (j.contains("deletedHistory") && j["deletedHistory"].is_object()) {
        for (auto it = j["deletedHistory"].begin(); it != j["deletedHistory"].end(); ++it) {
            if (it.value().is_number()) deletedHistory_[it.key()] = it.value().get<int64_t>();
        }
    }
    searchHistory_.clear();
    if (j.contains("searchHistory") && j["searchHistory"].is_array()) {
        for (const auto& kw : j["searchHistory"]) {
            if (kw.is_string()) searchHistory_.push_back(kw.get<std::string>());
        }
    }
    privateIds_.clear();
    if (j.contains("privateIds") && j["privateIds"].is_array()) {
        for (const auto& id : j["privateIds"]) {
            if (id.is_string()) privateIds_.push_back(id.get<std::string>());
        }
    }
    if (j.contains("preferences") && j["preferences"].is_object()) {
        prefs_ = prefsFromJson(j["preferences"]);
    }
    pruneTombstonesLocked(RuntimeLogger::nowMs());
}

bool LocalStore::save() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return saveLocked();
}

bool LocalStore::saveLocked() const {
    json j;
    j["version"] = 1;
    json dArr = json::array();
    for (const auto& d : dramas_) dArr.push_back(dramaToJson(d));
    j["dramas"] = dArr;
    j["follows"] = follows_;
    json hArr = json::array();
    for (const auto& h : history_) hArr.push_back(historyToJson(h));
    j["history"] = hArr;
    j["deletedFollows"] = deletedFollows_;
    j["deletedHistory"] = deletedHistory_;
    j["searchHistory"] = searchHistory_;
    j["privateIds"] = privateIds_;
    j["preferences"] = prefsToJson(prefs_);
    return StoragePaths::writeTextFile(StoragePaths::instance().storeFile(), j.dump(2));
}

void LocalStore::pruneTombstonesLocked(int64_t nowMs) {
    int64_t cutoff = nowMs - kTombstoneTtlMs;
    for (auto it = deletedFollows_.begin(); it != deletedFollows_.end();) {
        if (it->second <= cutoff) it = deletedFollows_.erase(it);
        else ++it;
    }
    for (auto it = deletedHistory_.begin(); it != deletedHistory_.end();) {
        if (it->second <= cutoff) it = deletedHistory_.erase(it);
        else ++it;
    }
}

std::vector<DramaItem> LocalStore::savedDramas() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return dramas_;
}

void LocalStore::upsertDrama(const DramaItem& drama) {
    if (drama.id.empty()) return;
    std::lock_guard<std::mutex> lock(mutex_);
    for (auto& existing : dramas_) {
        if (existing.id == drama.id) {
            existing = drama;
            saveLocked();
            return;
        }
    }
    dramas_.push_back(drama);
    if (dramas_.size() > 500) dramas_.erase(dramas_.begin());
    saveLocked();
}

DramaItem LocalStore::findDrama(const std::string& dramaId) const {
    std::lock_guard<std::mutex> lock(mutex_);
    for (const auto& d : dramas_) {
        if (d.id == dramaId) return d;
    }
    return {};
}

std::vector<std::string> LocalStore::follows() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return follows_;
}

bool LocalStore::isFollowed(const std::string& dramaId) const {
    std::lock_guard<std::mutex> lock(mutex_);
    return std::find(follows_.begin(), follows_.end(), dramaId) != follows_.end();
}

void LocalStore::setFollowed(const std::string& dramaId, bool followed, const DramaItem* meta) {
    if (dramaId.empty()) return;
    std::lock_guard<std::mutex> lock(mutex_);
    int64_t now = RuntimeLogger::nowMs();
    auto it = std::find(follows_.begin(), follows_.end(), dramaId);
    if (followed) {
        if (it == follows_.end()) follows_.insert(follows_.begin(), dramaId);
        deletedFollows_.erase(dramaId);
        if (meta && !meta->id.empty()) {
            bool found = false;
            for (auto& d : dramas_) {
                if (d.id == meta->id) { d = *meta; found = true; break; }
            }
            if (!found) dramas_.push_back(*meta);
        }
    } else {
        if (it != follows_.end()) follows_.erase(it);
        deletedFollows_[dramaId] = now;
    }
    saveLocked();
}

void LocalStore::setFollowsRaw(const std::vector<std::string>& ids) {
    std::lock_guard<std::mutex> lock(mutex_);
    follows_ = ids;
    saveLocked();
}

std::vector<WatchHistoryItem> LocalStore::history() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return history_;
}

WatchHistoryItem LocalStore::findHistory(const std::string& dramaId) const {
    std::lock_guard<std::mutex> lock(mutex_);
    for (const auto& h : history_) {
        if (h.dramaId == dramaId) return h;
    }
    return {};
}

void LocalStore::recordHistory(const WatchHistoryItem& item) {
    if (item.dramaId.empty()) return;
    std::lock_guard<std::mutex> lock(mutex_);
    WatchHistoryItem copy = item;
    if (copy.updatedAtMs == 0) copy.updatedAtMs = RuntimeLogger::nowMs();
    deletedHistory_.erase(copy.dramaId);
    history_.erase(std::remove_if(history_.begin(), history_.end(),
                                  [&](const WatchHistoryItem& h) { return h.dramaId == copy.dramaId; }),
                   history_.end());
    history_.insert(history_.begin(), copy);
    if (history_.size() > 300) history_.resize(300);
    saveLocked();
}

void LocalStore::removeHistory(const std::string& dramaId) {
    std::lock_guard<std::mutex> lock(mutex_);
    int64_t now = RuntimeLogger::nowMs();
    history_.erase(std::remove_if(history_.begin(), history_.end(),
                                  [&](const WatchHistoryItem& h) { return h.dramaId == dramaId; }),
                   history_.end());
    deletedHistory_[dramaId] = now;
    saveLocked();
}

void LocalStore::clearHistory() {
    std::lock_guard<std::mutex> lock(mutex_);
    int64_t now = RuntimeLogger::nowMs();
    for (const auto& h : history_) {
        deletedHistory_[h.dramaId] = now;
    }
    history_.clear();
    saveLocked();
}

void LocalStore::setHistoryRaw(const std::vector<WatchHistoryItem>& items) {
    std::lock_guard<std::mutex> lock(mutex_);
    history_ = items;
    std::sort(history_.begin(), history_.end(),
              [](const WatchHistoryItem& a, const WatchHistoryItem& b) { return a.updatedAtMs > b.updatedAtMs; });
    saveLocked();
}

std::map<std::string, int64_t> LocalStore::deletedFollows() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return deletedFollows_;
}

std::map<std::string, int64_t> LocalStore::deletedHistory() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return deletedHistory_;
}

void LocalStore::setTombstones(const std::map<std::string, int64_t>& delFollows,
                               const std::map<std::string, int64_t>& delHistory) {
    std::lock_guard<std::mutex> lock(mutex_);
    deletedFollows_ = delFollows;
    deletedHistory_ = delHistory;
    saveLocked();
}

std::vector<std::string> LocalStore::searchHistory() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return searchHistory_;
}

void LocalStore::addSearchKeyword(const std::string& keyword) {
    if (keyword.empty()) return;
    std::lock_guard<std::mutex> lock(mutex_);
    searchHistory_.erase(std::remove(searchHistory_.begin(), searchHistory_.end(), keyword), searchHistory_.end());
    searchHistory_.insert(searchHistory_.begin(), keyword);
    if (searchHistory_.size() > 30) searchHistory_.resize(30);
    saveLocked();
}

void LocalStore::clearSearchHistory() {
    std::lock_guard<std::mutex> lock(mutex_);
    searchHistory_.clear();
    saveLocked();
}

UserPreferences LocalStore::preferences() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return prefs_;
}

void LocalStore::setPreferences(const UserPreferences& prefs) {
    std::lock_guard<std::mutex> lock(mutex_);
    prefs_ = prefs;
    prefs_.updatedAtMs = RuntimeLogger::nowMs();
    saveLocked();
}

std::vector<std::string> LocalStore::privateDramaIds() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return privateIds_;
}

bool LocalStore::isPrivateDrama(const std::string& dramaId) const {
    std::lock_guard<std::mutex> lock(mutex_);
    return std::find(privateIds_.begin(), privateIds_.end(), dramaId) != privateIds_.end();
}

void LocalStore::setPrivateDrama(const std::string& dramaId, bool isPrivate) {
    if (dramaId.empty()) return;
    std::lock_guard<std::mutex> lock(mutex_);
    privateIds_.erase(std::remove(privateIds_.begin(), privateIds_.end(), dramaId), privateIds_.end());
    if (isPrivate) privateIds_.push_back(dramaId);
    saveLocked();
}

std::string LocalStore::exportBackupJson() const {
    std::lock_guard<std::mutex> lock(mutex_);
    json j;
    j["format"] = "thl_backup";
    j["version"] = 1;
    json dArr = json::array();
    for (const auto& d : dramas_) dArr.push_back(dramaToJson(d));
    j["dramas"] = dArr;
    j["follows"] = follows_;
    json hArr = json::array();
    for (const auto& h : history_) hArr.push_back(historyToJson(h));
    j["history"] = hArr;
    j["searchHistory"] = searchHistory_;
    j["privateIds"] = privateIds_;
    j["preferences"] = prefsToJson(prefs_);
    return j.dump(2);
}

bool LocalStore::importBackupJson(const std::string& rawJson) {
    json j = json::parse(rawJson, nullptr, false);
    if (j.is_discarded() || !j.is_object()) return false;
    std::lock_guard<std::mutex> lock(mutex_);
    if (j.contains("dramas") && j["dramas"].is_array()) {
        dramas_.clear();
        for (const auto& item : j["dramas"]) {
            if (item.is_object()) dramas_.push_back(dramaFromJson(item));
        }
    }
    if (j.contains("follows") && j["follows"].is_array()) {
        follows_.clear();
        for (const auto& id : j["follows"]) {
            if (id.is_string()) follows_.push_back(id.get<std::string>());
        }
    }
    if (j.contains("history") && j["history"].is_array()) {
        history_.clear();
        for (const auto& item : j["history"]) {
            if (item.is_object()) history_.push_back(historyFromJson(item));
        }
    }
    if (j.contains("preferences") && j["preferences"].is_object()) {
        prefs_ = prefsFromJson(j["preferences"]);
    }
    return saveLocked();
}

}
