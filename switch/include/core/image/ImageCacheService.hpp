#pragma once

#include <cstdint>
#include <mutex>
#include <string>
#include <vector>

namespace thl {

struct DecodedImage {
    int width = 0;
    int height = 0;
    std::vector<uint8_t> rgba;
    bool valid() const { return width > 0 && height > 0 && !rgba.empty(); }
};

class ImageCacheService {
public:
    static ImageCacheService& instance();

    std::string resolveLocalPath(const std::string& coverUrl);
    std::vector<uint8_t> fetchBytes(const std::string& coverUrl);
    DecodedImage resolveDecodedRgba(const std::string& coverUrl);
    static bool isWebP(const std::vector<uint8_t>& bytes);
    static DecodedImage decodeWebPToRgba(const std::vector<uint8_t>& bytes);
    int64_t cacheSizeBytes() const;
    void clearCache();

private:
    std::string pathForUrl(const std::string& url) const;
    mutable std::mutex mutex_;
};

}
