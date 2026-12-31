#include "core/js/SourceManager.hpp"

#include <algorithm>
#include <filesystem>
#include <regex>

#include "core/crypto/AesCrypto.hpp"
#include "core/http/HttpClient.hpp"
#include "core/js/HongguoNativeSigningConfig.hpp"
#include "core/log/RuntimeLogger.hpp"
#include "core/storage/LocalStore.hpp"
#include "core/storage/StoragePaths.hpp"

namespace fs = std::filesystem;

namespace thl {

namespace {

constexpr size_t kMaxScriptBytes = 4 * 1024 * 1024;

std::string extractFirstField(const std::string& src, const std::string& key) {
    std::regex re(key + R"(\s*:\s*["']([^"']*)["'])");
    std::smatch m;
    if (std::regex_search(src, m, re) && m.size() > 1) {
        return m[1].str();
    }
    return "";
}

std::vector<std::string> extractFeatures(const std::string& src) {
    std::regex re(R"(features\s*:\s*\[([^\]]*)\])");
    std::smatch m;
    if (!std::regex_search(src, m, re) || m.size() < 2) {
        return {"search", "categories"};
    }
    std::string body = m[1].str();
    std::vector<std::string> out;
    std::regex itemRe(R"(["']([^"']+)["'])");
    auto it = std::sregex_iterator(body.begin(), body.end(), itemRe);
    auto end = std::sregex_iterator();
    for (; it != end; ++it) {
        out.push_back((*it)[1].str());
    }
    return out;
}

bool isValidFileName(const std::string& name) {
    if (name.size() < 4 || name.size() > 180) return false;
    if (name.size() < 3 || name.substr(name.size() - 3) != ".js") return false;
    const std::string forbidden = "/\\<>:\"|?*";
    for (char c : name) {
        if (forbidden.find(c) != std::string::npos) return false;
    }
    return true;
}

}

SourceManager& SourceManager::instance() {
    static SourceManager inst;
    return inst;
}

JsSourceMeta SourceManager::parseMetaFromScript(const std::string& script) {
    JsSourceMeta meta;
    std::string head = script.size() > 4096 ? script.substr(0, 4096) : script;
    meta.id = extractFirstField(head, "id");
    meta.name = extractFirstField(head, "name");
    meta.version = extractFirstField(head, "version");
    meta.description = extractFirstField(head, "description");
    meta.features = extractFeatures(head);
    if (meta.version.empty()) meta.version = "1.0.0";
    meta.sha256 = AesCrypto::sha256Hex(script);
    return meta;
}

bool SourceManager::isOfficialTrusted(const JsSourceMeta& meta) {
    if (meta.id != "hongguo") return false;
    const auto& trusted = HongguoNativeSigningConfig::trustedSourceSHA256s();
    if (trusted.empty()) return meta.builtIn;
    return std::find(trusted.begin(), trusted.end(), meta.sha256) != trusted.end();
}

void SourceManager::scan() {
    sources_.clear();
    auto& paths = StoragePaths::instance();

    std::string builtInPath = paths.romfsJsDir() + "/sources/hongguo.js";
    if (StoragePaths::fileExists(builtInPath)) {
        std::string code = StoragePaths::readTextFile(builtInPath);
        if (!code.empty()) {
            JsSourceMeta meta = parseMetaFromScript(code);
            if (meta.id.empty()) meta.id = "hongguo";
            if (meta.name.empty()) meta.name = "官方免费短剧";
            meta.filePath = builtInPath;
            meta.builtIn = true;
            sources_.push_back(meta);
        }
    }

    std::error_code ec;
    if (fs::exists(paths.sourcesDir(), ec)) {
        for (const auto& entry : fs::directory_iterator(paths.sourcesDir(), ec)) {
            if (!entry.is_regular_file()) continue;
            std::string fileName = entry.path().filename().string();
            if (!isValidFileName(fileName)) continue;
            std::string code = StoragePaths::readTextFile(entry.path().string());
            if (code.empty() || code.size() > kMaxScriptBytes) continue;
            JsSourceMeta meta = parseMetaFromScript(code);
            if (meta.id.empty()) continue;
            meta.filePath = entry.path().string();
            meta.builtIn = false;
            auto existing = std::find_if(sources_.begin(), sources_.end(),
                                         [&](const JsSourceMeta& s) { return s.id == meta.id; });
            if (existing != sources_.end()) {
                if (!existing->builtIn) *existing = meta;
            } else {
                sources_.push_back(meta);
            }
        }
    }
    RuntimeLogger::instance().info("SourceManager", "已扫描数据源数量: " + std::to_string(sources_.size()));
}

JsSourceMeta SourceManager::activeSource() const {
    std::string activeId = LocalStore::instance().preferences().activeSource;
    for (const auto& s : sources_) {
        if (s.id == activeId) return s;
    }
    if (!sources_.empty()) return sources_.front();
    return {};
}

bool SourceManager::setActiveSource(const std::string& sourceId) {
    for (const auto& s : sources_) {
        if (s.id == sourceId) {
            auto prefs = LocalStore::instance().preferences();
            prefs.activeSource = sourceId;
            LocalStore::instance().setPreferences(prefs);
            return true;
        }
    }
    return false;
}

bool SourceManager::importFromFile(const std::string& filePath, std::string* errorOut) {
    if (!StoragePaths::fileExists(filePath)) {
        if (errorOut) *errorOut = "文件不存在";
        return false;
    }
    std::string code = StoragePaths::readTextFile(filePath);
    std::string name = fs::path(filePath).filename().string();
    return importFromScript(name, code, errorOut);
}

bool SourceManager::importFromUrl(const std::string& url, std::string* errorOut) {
    if (url.rfind("http://", 0) != 0 && url.rfind("https://", 0) != 0) {
        if (errorOut) *errorOut = "仅支持 HTTP/HTTPS 地址";
        return false;
    }
    std::string pathPart = url;
    auto q = pathPart.find('?');
    if (q != std::string::npos) pathPart = pathPart.substr(0, q);
    auto slash = pathPart.rfind('/');
    std::string fileName = (slash != std::string::npos) ? pathPart.substr(slash + 1) : "source.js";
    if (!isValidFileName(fileName)) {
        if (errorOut) *errorOut = "URL 文件名必须以 .js 结尾";
        return false;
    }
    HttpRequest req;
    req.url = url;
    req.timeoutMs = 15000;
    req.maxBytes = static_cast<int64_t>(kMaxScriptBytes);
    auto resp = HttpClient::instance().perform(req);
    if (!resp.ok()) {
        if (errorOut) *errorOut = "下载失败: HTTP " + std::to_string(resp.status);
        return false;
    }
    return importFromScript(fileName, resp.text(), errorOut);
}

bool SourceManager::importFromScript(const std::string& fileName, const std::string& script, std::string* errorOut) {
    if (!isValidFileName(fileName)) {
        if (errorOut) *errorOut = "无效的脚本文件名（须以 .js 结尾）";
        return false;
    }
    if (script.empty() || script.size() > kMaxScriptBytes) {
        if (errorOut) *errorOut = "脚本为空或超过 4MB 限制";
        return false;
    }
    JsSourceMeta meta = parseMetaFromScript(script);
    if (meta.id.empty() || meta.name.empty()) {
        if (errorOut) *errorOut = "无法识别脚本的 meta.id 或 meta.name";
        return false;
    }
    if (meta.id == "hongguo") {
        if (errorOut) *errorOut = "不可覆盖内置保留源 ID: hongguo";
        return false;
    }
    std::string dest = StoragePaths::instance().sourcesDir() + "/" + meta.id + ".js";
    if (!StoragePaths::writeTextFile(dest, script)) {
        if (errorOut) *errorOut = "写入数据源目录失败";
        return false;
    }
    scan();
    return true;
}

bool SourceManager::removeSource(const std::string& sourceId) {
    if (sourceId == "hongguo") return false;
    for (const auto& s : sources_) {
        if (s.id == sourceId && !s.builtIn) {
            std::error_code ec;
            fs::remove(s.filePath, ec);
            scan();
            return !ec;
        }
    }
    return false;
}

std::string SourceManager::loadScript(const JsSourceMeta& meta) const {
    return StoragePaths::readTextFile(meta.filePath);
}

}
