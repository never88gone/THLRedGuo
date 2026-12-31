#pragma once

#include <cstdint>
#include <map>
#include <mutex>
#include <string>
#include <vector>

#include "models/Drama.hpp"

namespace thl {

struct WatchHistoryItem {
    std::string dramaId;
    std::string title;
    std::string coverUrl;
    int episode = 1;
    std::string episodeId;
    int64_t positionMs = 0;
    int64_t durationMs = 0;
    int64_t updatedAtMs = 0;
};

struct UserPreferences {
    std::string activeSource = "hongguo";
    std::string themeMode = "dark";
    bool danmakuEnabled = true;
    float playbackSpeed = 1.0f;
    int preferredQuality = 1080;
    bool autoAdvance = true;
    bool verticalEpisodeSwipe = true;
    bool quietEpisodeAdvance = false;
    std::string fillMode = "contain";
    bool privacyLockEnabled = false;
    std::string privacyPinHash;
    bool showPrivateLibrary = false;
    bool checkUpdateOnStart = true;
    int maxConcurrentDownloads = 2;
    int64_t updatedAtMs = 0;
};

class LocalStore {
public:
    static LocalStore& instance();

    void load();
    bool save() const;

    std::vector<DramaItem> savedDramas() const;
    void upsertDrama(const DramaItem& drama);
    DramaItem findDrama(const std::string& dramaId) const;

    std::vector<std::string> follows() const;
    bool isFollowed(const std::string& dramaId) const;
    void setFollowed(const std::string& dramaId, bool followed, const DramaItem* meta = nullptr);
    void setFollowsRaw(const std::vector<std::string>& ids);

    std::vector<WatchHistoryItem> history() const;
    WatchHistoryItem findHistory(const std::string& dramaId) const;
    void recordHistory(const WatchHistoryItem& item);
    void removeHistory(const std::string& dramaId);
    void clearHistory();
    void setHistoryRaw(const std::vector<WatchHistoryItem>& items);

    std::map<std::string, int64_t> deletedFollows() const;
    std::map<std::string, int64_t> deletedHistory() const;
    void setTombstones(const std::map<std::string, int64_t>& delFollows,
                       const std::map<std::string, int64_t>& delHistory);

    std::vector<std::string> searchHistory() const;
    void addSearchKeyword(const std::string& keyword);
    void clearSearchHistory();

    UserPreferences preferences() const;
    void setPreferences(const UserPreferences& prefs);

    std::vector<std::string> privateDramaIds() const;
    bool isPrivateDrama(const std::string& dramaId) const;
    void setPrivateDrama(const std::string& dramaId, bool isPrivate);

    std::string exportBackupJson() const;
    bool importBackupJson(const std::string& rawJson);

private:
    bool saveLocked() const;
    void pruneTombstonesLocked(int64_t nowMs);

    mutable std::mutex mutex_;
    std::vector<DramaItem> dramas_;
    std::vector<std::string> follows_;
    std::vector<WatchHistoryItem> history_;
    std::map<std::string, int64_t> deletedFollows_;
    std::map<std::string, int64_t> deletedHistory_;
    std::vector<std::string> searchHistory_;
    std::vector<std::string> privateIds_;
    UserPreferences prefs_;
};

}
