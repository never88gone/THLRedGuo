#pragma once

#include <cstdint>
#include <string>

namespace thl {

struct UpdateAsset {
    std::string name;
    std::string downloadUrl;
    int64_t sizeBytes = 0;
};

struct AppUpdateInfo {
    std::string currentVersion;
    std::string remoteVersion;
    std::string remoteTagName;
    std::string title;
    std::string summary;
    std::string htmlUrl;
    bool hasUpdate = false;
    bool hasAsset = false;
    UpdateAsset primaryAsset;
};

class AppUpdateService {
public:
    static constexpr const char* kReleasesApi = "https://api.github.com/repos/never88gone/THLRedGuo/releases/latest";

    static AppUpdateService& instance();

    AppUpdateInfo checkUpdate(const std::string& currentVersion = THL_APP_VERSION,
                              std::string* errorOut = nullptr) const;
    static AppUpdateInfo parseReleaseJson(const std::string& rawJson, const std::string& currentVersion);
    static int compareSemver(const std::string& a, const std::string& b);
};

}
