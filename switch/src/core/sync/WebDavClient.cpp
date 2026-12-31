#include "core/sync/WebDavClient.hpp"

#include "core/crypto/AesCrypto.hpp"
#include "core/http/HttpClient.hpp"

namespace thl {

std::string WebDavClient::buildAuthHeader(const std::string& username, const std::string& password) {
    std::string raw = username + ":" + password;
    std::vector<uint8_t> bytes(raw.begin(), raw.end());
    return "Basic " + AesCrypto::base64Encode(bytes);
}

std::string WebDavClient::normalizeTargetUrl(const WebDavConfig& config) {
    std::string base = config.serverUrl;
    while (!base.empty() && base.back() == '/') base.pop_back();
    std::string rel = config.remotePath.empty() ? "thl_redlook_sync.json" : config.remotePath;
    while (!rel.empty() && rel.front() == '/') rel.erase(rel.begin());
    if (rel.size() < 5 || rel.substr(rel.size() - 5) != ".json") {
        while (!rel.empty() && rel.back() == '/') rel.pop_back();
        rel += "/sync.json";
    }
    return base + "/" + rel;
}

bool WebDavClient::testConnection(const WebDavConfig& config, std::string* errorOut) const {
    if (config.serverUrl.rfind("http://", 0) != 0 && config.serverUrl.rfind("https://", 0) != 0) {
        if (errorOut) *errorOut = "请输入有效的 HTTP / HTTPS WebDAV 地址";
        return false;
    }
    HttpRequest req;
    req.url = normalizeTargetUrl(config);
    req.method = "GET";
    req.headers["Authorization"] = buildAuthHeader(config.username, config.password);
    req.headers["User-Agent"] = "THLRedLook-Switch/1.0";
    auto resp = HttpClient::instance().perform(req);
    if (resp.status == 401 || resp.status == 403) {
        if (errorOut) *errorOut = "认证失败 (HTTP " + std::to_string(resp.status) + ")";
        return false;
    }
    if (resp.status == 200 || resp.status == 404) return true;

    std::string base = config.serverUrl;
    while (!base.empty() && base.back() == '/') base.pop_back();
    req.url = base + "/";
    req.method = "OPTIONS";
    auto optResp = HttpClient::instance().perform(req);
    if (optResp.status >= 200 && optResp.status < 300) return true;
    if (errorOut) *errorOut = "服务器返回异常状态码: HTTP " + std::to_string(resp.status);
    return false;
}

bool WebDavClient::getRemoteText(const WebDavConfig& config,
                                 std::string& textOut,
                                 bool& notFound,
                                 std::string* errorOut) const {
    notFound = false;
    HttpRequest req;
    req.url = normalizeTargetUrl(config);
    req.method = "GET";
    req.headers["Authorization"] = buildAuthHeader(config.username, config.password);
    req.headers["User-Agent"] = "THLRedLook-Switch/1.0";
    auto resp = HttpClient::instance().perform(req);
    if (resp.status == 401 || resp.status == 403) {
        if (errorOut) *errorOut = "WebDAV 认证失败";
        return false;
    }
    if (resp.status == 404) {
        notFound = true;
        return true;
    }
    if (!resp.ok()) {
        if (errorOut) *errorOut = "拉取云端文件失败: HTTP " + std::to_string(resp.status);
        return false;
    }
    textOut = resp.text();
    return true;
}

bool WebDavClient::putRemoteText(const WebDavConfig& config,
                                 const std::string& content,
                                 std::string* errorOut) const {
    HttpRequest req;
    req.url = normalizeTargetUrl(config);
    req.method = "PUT";
    req.headers["Authorization"] = buildAuthHeader(config.username, config.password);
    req.headers["User-Agent"] = "THLRedLook-Switch/1.0";
    req.headers["Content-Type"] = "application/json; charset=utf-8";
    req.body.assign(content.begin(), content.end());
    auto resp = HttpClient::instance().perform(req);
    if (resp.status == 401 || resp.status == 403) {
        if (errorOut) *errorOut = "WebDAV 认证失败";
        return false;
    }
    if (resp.status == 409) {
        if (errorOut) *errorOut = "云端父目录不存在 (HTTP 409)";
        return false;
    }
    if (!resp.ok()) {
        if (errorOut) *errorOut = "上传云端文件失败: HTTP " + std::to_string(resp.status);
        return false;
    }
    return true;
}

}
