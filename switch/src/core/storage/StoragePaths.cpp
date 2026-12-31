#include "core/storage/StoragePaths.hpp"

#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <sstream>

namespace fs = std::filesystem;

namespace thl {

StoragePaths& StoragePaths::instance() {
    static StoragePaths inst;
    return inst;
}

void StoragePaths::initialize(const std::string& customRoot) {
    if (!customRoot.empty()) {
        root_ = customRoot;
    } else {
#ifdef __SWITCH__
        root_ = "sdmc:/switch/THLRedLook";
#else
        const char* home = std::getenv("HOME");
        if (home && home[0] != '\0') {
            root_ = std::string(home) + "/.thlredlook";
        } else {
            root_ = "./thlredlook_data";
        }
#endif
    }
    ensureDirectory(root_);
    ensureDirectory(dataDir());
    ensureDirectory(sourcesDir());
    ensureDirectory(downloadsDir());
    ensureDirectory(cacheDir());
    ensureDirectory(imageCacheDir());
}

std::string StoragePaths::romfsJsDir() const {
#ifdef __SWITCH__
    return "romfs:/js";
#else
    if (fileExists("resources/js/env.js")) return "resources/js";
    return "romfs/js";
#endif
}

bool StoragePaths::ensureDirectory(const std::string& path) {
    if (path.empty()) return false;
    std::error_code ec;
    fs::create_directories(path, ec);
    return !ec;
}

bool StoragePaths::fileExists(const std::string& path) {
    if (path.empty()) return false;
    std::error_code ec;
    return fs::exists(path, ec) && fs::is_regular_file(path, ec);
}

std::string StoragePaths::readTextFile(const std::string& path) {
    std::ifstream ifs(path, std::ios::binary);
    if (!ifs.is_open()) return "";
    std::ostringstream oss;
    oss << ifs.rdbuf();
    return oss.str();
}

bool StoragePaths::writeTextFile(const std::string& path, const std::string& content) {
    fs::path p(path);
    if (p.has_parent_path()) {
        ensureDirectory(p.parent_path().string());
    }
    std::ofstream ofs(path, std::ios::binary | std::ios::trunc);
    if (!ofs.is_open()) return false;
    ofs.write(content.data(), static_cast<std::streamsize>(content.size()));
    return ofs.good();
}

}
