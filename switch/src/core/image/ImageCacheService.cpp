#include "core/image/ImageCacheService.hpp"

#include <cstdlib>
#include <filesystem>
#include <fstream>

#include <nlohmann/json.hpp>

#include "core/crypto/AesCrypto.hpp"
#include "core/http/HttpClient.hpp"
#include "core/js/QuickJsRuntime.hpp"
#include "core/storage/StoragePaths.hpp"

using json = nlohmann::json;
namespace fs = std::filesystem;

namespace thl {

ImageCacheService& ImageCacheService::instance() {
    static ImageCacheService inst;
    return inst;
}

std::string ImageCacheService::pathForUrl(const std::string& url) const {
    return StoragePaths::instance().imageCacheDir() + "/" + AesCrypto::sha256Hex(url) + ".img";
}

std::string ImageCacheService::resolveLocalPath(const std::string& coverUrl) {
    if (coverUrl.empty()) return "";
    std::string dest = pathForUrl(coverUrl);
    if (StoragePaths::fileExists(dest)) return dest;
    auto bytes = fetchBytes(coverUrl);
    if (bytes.empty()) return "";
    std::ofstream ofs(dest, std::ios::binary | std::ios::trunc);
    if (!ofs.is_open()) return "";
    ofs.write(reinterpret_cast<const char*>(bytes.data()), static_cast<std::streamsize>(bytes.size()));
    return ofs.good() ? dest : "";
}

std::vector<uint8_t> ImageCacheService::fetchBytes(const std::string& coverUrl) {
    if (coverUrl.empty()) return {};
    const char* disableEnv = std::getenv("THL_DISABLE_REMOTE_IMAGES");
    if (disableEnv && disableEnv[0] == '1') {
        return {};
    }
    if (QuickJsRuntime::instance().hasCoverFeature()) {
        std::string resJson = QuickJsRuntime::instance().resolveCoverJson(coverUrl);
        json j = json::parse(resJson, nullptr, false);
        if (!j.is_discarded() && j.is_object()) {
            std::string b64 = j.value("data", "");
            if (!b64.empty()) return AesCrypto::base64Decode(b64);
        }
    }
    HttpRequest req;
    req.url = coverUrl;
    req.timeoutMs = 10000;
    req.maxBytes = 4 * 1024 * 1024;
    auto resp = HttpClient::instance().perform(req);
    return resp.ok() ? resp.body : std::vector<uint8_t>{};
}

int64_t ImageCacheService::cacheSizeBytes() const {
    int64_t total = 0;
    std::error_code ec;
    std::string dir = StoragePaths::instance().imageCacheDir();
    if (!fs::exists(dir, ec)) return 0;
    for (const auto& entry : fs::directory_iterator(dir, ec)) {
        if (entry.is_regular_file()) total += static_cast<int64_t>(entry.file_size(ec));
    }
    return total;
}

void ImageCacheService::clearCache() {
    std::lock_guard<std::mutex> lock(mutex_);
    std::error_code ec;
    std::string dir = StoragePaths::instance().imageCacheDir();
    if (fs::exists(dir, ec)) {
        fs::remove_all(dir, ec);
    }
    StoragePaths::ensureDirectory(dir);
}

}
