#include "core/update/AppUpdateService.hpp"

#include <algorithm>
#include <sstream>
#include <vector>

#include <nlohmann/json.hpp>

#include "core/http/HttpClient.hpp"

using json = nlohmann::json;

namespace thl {

namespace {

std::string cleanVersion(const std::string& raw) {
    std::string s = raw;
    if (!s.empty() && (s[0] == 'v' || s[0] == 'V')) s = s.substr(1);
    auto plus = s.find('+');
    if (plus != std::string::npos) s = s.substr(0, plus);
    auto dash = s.find('-');
    if (dash != std::string::npos) s = s.substr(0, dash);
    return s;
}

std::vector<int> splitParts(const std::string& ver) {
    std::vector<int> parts;
    std::istringstream iss(cleanVersion(ver));
    std::string tok;
    while (std::getline(iss, tok, '.')) {
        try {
            parts.push_back(std::stoi(tok));
        } catch (...) {
            parts.push_back(0);
        }
    }
    while (parts.size() < 3) parts.push_back(0);
    return parts;
}

std::string summarizeBody(const std::string& body) {
    std::istringstream iss(body);
    std::string line;
    std::ostringstream out;
    int lines = 0;
    while (std::getline(iss, line) && lines < 6) {
        if (line.empty()) continue;
        out << line << "\n";
        ++lines;
    }
    std::string s = out.str();
    while (!s.empty() && s.back() == '\n') s.pop_back();
    return s;
}

}

AppUpdateService& AppUpdateService::instance() {
    static AppUpdateService inst;
    return inst;
}

int AppUpdateService::compareSemver(const std::string& a, const std::string& b) {
    auto pa = splitParts(a);
    auto pb = splitParts(b);
    size_t n = std::max(pa.size(), pb.size());
    for (size_t i = 0; i < n; ++i) {
        int va = i < pa.size() ? pa[i] : 0;
        int vb = i < pb.size() ? pb[i] : 0;
        if (va != vb) return va < vb ? -1 : 1;
    }
    return 0;
}

AppUpdateInfo AppUpdateService::parseReleaseJson(const std::string& rawJson, const std::string& currentVersion) {
    AppUpdateInfo info;
    info.currentVersion = currentVersion;
    info.htmlUrl = "https://github.com/never88gone/THLRedGuo/releases";
    json j = json::parse(rawJson, nullptr, false);
    if (j.is_discarded() || !j.is_object()) return info;

    info.remoteTagName = j.value("tag_name", "");
    info.remoteVersion = cleanVersion(info.remoteTagName);
    info.title = j.value("name", info.remoteTagName);
    info.summary = summarizeBody(j.value("body", ""));
    info.htmlUrl = j.value("html_url", info.htmlUrl);
    info.hasUpdate = !info.remoteVersion.empty() && compareSemver(currentVersion, info.remoteVersion) < 0;

    if (j.contains("assets") && j["assets"].is_array()) {
        for (const auto& asset : j["assets"]) {
            if (!asset.is_object()) continue;
            std::string name = asset.value("name", "");
            std::string lower = name;
            std::transform(lower.begin(), lower.end(), lower.begin(), ::tolower);
            if (lower.size() >= 4 && lower.substr(lower.size() - 4) == ".nro") {
                info.hasAsset = true;
                info.primaryAsset.name = name;
                info.primaryAsset.downloadUrl = asset.value("browser_download_url", "");
                info.primaryAsset.sizeBytes = asset.value("size", static_cast<int64_t>(0));
                break;
            }
        }
    }
    return info;
}

AppUpdateInfo AppUpdateService::checkUpdate(const std::string& currentVersion, std::string* errorOut) const {
    HttpRequest req;
    req.url = kReleasesApi;
    req.headers["Accept"] = "application/vnd.github.v3+json";
    req.headers["User-Agent"] = "THLRedGuo-Switch-UpdateChecker/" + currentVersion;
    req.timeoutMs = 12000;
    auto resp = HttpClient::instance().perform(req);
    if (!resp.ok()) {
        if (errorOut) *errorOut = "检查更新失败: HTTP " + std::to_string(resp.status);
        return {};
    }
    return parseReleaseJson(resp.text(), currentVersion);
}

}
