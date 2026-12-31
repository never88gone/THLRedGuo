#include "core/download/HlsDownloader.hpp"

#include <fstream>
#include <sstream>
#include <vector>

#include "core/http/HttpClient.hpp"

namespace thl {

namespace {

std::string resolveRelativeUrl(const std::string& baseUrl, const std::string& line) {
    if (line.rfind("http://", 0) == 0 || line.rfind("https://", 0) == 0) {
        return line;
    }
    if (!line.empty() && line[0] == '/') {
        auto scheme = baseUrl.find("://");
        if (scheme != std::string::npos) {
            auto hostEnd = baseUrl.find('/', scheme + 3);
            if (hostEnd != std::string::npos) {
                return baseUrl.substr(0, hostEnd) + line;
            }
        }
        return baseUrl + line;
    }
    auto slash = baseUrl.rfind('/');
    if (slash != std::string::npos) {
        return baseUrl.substr(0, slash + 1) + line;
    }
    return line;
}

std::string trimLine(const std::string& s) {
    size_t a = 0;
    while (a < s.size() && (s[a] == ' ' || s[a] == '\t' || s[a] == '\r' || s[a] == '\n')) ++a;
    size_t b = s.size();
    while (b > a && (s[b - 1] == ' ' || s[b - 1] == '\t' || s[b - 1] == '\r' || s[b - 1] == '\n')) --b;
    return s.substr(a, b - a);
}

}

bool HlsDownloader::isHlsUrl(const std::string& url) {
    std::string clean = url;
    auto q = clean.find('?');
    if (q != std::string::npos) clean = clean.substr(0, q);
    if (clean.size() >= 5 && clean.substr(clean.size() - 5) == ".m3u8") return true;
    return url.find("m3u8") != std::string::npos;
}

bool HlsDownloader::downloadAndMerge(const std::string& m3u8Url,
                                     const std::map<std::string, std::string>& headers,
                                     const std::string& outputPath,
                                     std::atomic<bool>* cancelFlag,
                                     std::function<void(int64_t downloaded, int64_t total)> onProgress,
                                     std::string* errorOut) {
    HttpRequest req;
    req.url = m3u8Url;
    req.headers = headers;
    req.timeoutMs = 15000;
    auto resp = HttpClient::instance().perform(req);
    if (!resp.ok()) {
        if (errorOut) *errorOut = "拉取 m3u8 失败: HTTP " + std::to_string(resp.status);
        return false;
    }
    std::vector<std::string> segments;
    std::istringstream iss(resp.text());
    std::string line;
    std::string nestedPlaylist;
    while (std::getline(iss, line)) {
        std::string t = trimLine(line);
        if (t.empty() || t[0] == '#') continue;
        if (t.find(".m3u8") != std::string::npos) {
            nestedPlaylist = resolveRelativeUrl(m3u8Url, t);
            break;
        }
        segments.push_back(resolveRelativeUrl(m3u8Url, t));
    }
    if (!nestedPlaylist.empty()) {
        return downloadAndMerge(nestedPlaylist, headers, outputPath, cancelFlag, onProgress, errorOut);
    }
    if (segments.empty()) {
        if (errorOut) *errorOut = "m3u8 不包含有效分片";
        return false;
    }
    std::ofstream ofs(outputPath, std::ios::binary | std::ios::trunc);
    if (!ofs.is_open()) {
        if (errorOut) *errorOut = "无法创建输出文件";
        return false;
    }
    for (size_t i = 0; i < segments.size(); ++i) {
        if (cancelFlag && cancelFlag->load()) {
            if (errorOut) *errorOut = "已取消";
            return false;
        }
        HttpRequest segReq;
        segReq.url = segments[i];
        segReq.headers = headers;
        segReq.timeoutMs = 20000;
        segReq.maxBytes = 16 * 1024 * 1024;
        auto segResp = HttpClient::instance().perform(segReq);
        if (!segResp.ok()) {
            if (errorOut) *errorOut = "分片下载失败: " + std::to_string(i + 1);
            return false;
        }
        ofs.write(reinterpret_cast<const char*>(segResp.body.data()), static_cast<std::streamsize>(segResp.body.size()));
        if (onProgress) {
            onProgress(static_cast<int64_t>(i + 1), static_cast<int64_t>(segments.size()));
        }
    }
    return ofs.good();
}

}
