#pragma once

#include <mutex>
#include <string>
#include <vector>

namespace thl {

class ImageCacheService {
public:
    static ImageCacheService& instance();

    std::string resolveLocalPath(const std::string& coverUrl);
    std::vector<uint8_t> fetchBytes(const std::string& coverUrl);
    int64_t cacheSizeBytes() const;
    void clearCache();

private:
    std::string pathForUrl(const std::string& url) const;
    mutable std::mutex mutex_;
};

}
