#pragma once

#include <string>

namespace thl {

class StoragePaths {
public:
    static StoragePaths& instance();

    void initialize(const std::string& customRoot = "");
    std::string rootDir() const { return root_; }
    std::string dataDir() const { return root_ + "/data"; }
    std::string sourcesDir() const { return root_ + "/sources"; }
    std::string downloadsDir() const { return root_ + "/downloads"; }
    std::string cacheDir() const { return root_ + "/cache"; }
    std::string imageCacheDir() const { return root_ + "/cache/images"; }
    std::string storeFile() const { return dataDir() + "/local_store.json"; }
    std::string downloadJobsFile() const { return dataDir() + "/downloads.json"; }
    std::string accountFile() const { return dataDir() + "/account.json"; }
    std::string webdavFile() const { return dataDir() + "/webdav.json"; }
    std::string webdavBaseFile() const { return dataDir() + "/webdav_base.json"; }
    std::string romfsJsDir() const;

    static bool ensureDirectory(const std::string& path);
    static bool fileExists(const std::string& path);
    static std::string readTextFile(const std::string& path);
    static bool writeTextFile(const std::string& path, const std::string& content);

private:
    std::string root_;
};

}
