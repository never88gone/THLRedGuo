#include "core/http/HttpClient.hpp"

#include <algorithm>
#include <cctype>
#include <fstream>

#ifdef THL_HAVE_CURL
#include <curl/curl.h>
#endif

#include "core/log/RuntimeLogger.hpp"

namespace thl {

namespace {

#ifdef THL_HAVE_CURL
std::string trimStr(const std::string& s) {
    size_t start = 0;
    while (start < s.size() && (s[start] == ' ' || s[start] == '\t' || s[start] == '\r' || s[start] == '\n')) {
        ++start;
    }
    size_t end = s.size();
    while (end > start && (s[end - 1] == ' ' || s[end - 1] == '\t' || s[end - 1] == '\r' || s[end - 1] == '\n')) {
        --end;
    }
    return s.substr(start, end - start);
}

std::string toLowerStr(std::string s) {
    std::transform(s.begin(), s.end(), s.begin(), [](unsigned char c) {
        return static_cast<char>(std::tolower(c));
    });
    return s;
}

struct WriteBufferCtx {
    std::vector<uint8_t>* buf = nullptr;
    int64_t maxBytes = 0;
};

size_t writeBufferCb(char* ptr, size_t size, size_t nmemb, void* userdata) {
    auto* ctx = static_cast<WriteBufferCtx*>(userdata);
    size_t total = size * nmemb;
    if (ctx->maxBytes > 0 && static_cast<int64_t>(ctx->buf->size() + total) > ctx->maxBytes) {
        return 0;
    }
    ctx->buf->insert(ctx->buf->end(), reinterpret_cast<uint8_t*>(ptr), reinterpret_cast<uint8_t*>(ptr) + total);
    return total;
}

size_t headerCb(char* buffer, size_t size, size_t nitems, void* userdata) {
    auto* resp = static_cast<HttpResponse*>(userdata);
    size_t total = size * nitems;
    std::string line(buffer, total);
    auto colon = line.find(':');
    if (colon != std::string::npos) {
        std::string key = toLowerStr(trimStr(line.substr(0, colon)));
        std::string val = trimStr(line.substr(colon + 1));
        if (key == "set-cookie") {
            resp->setCookies.push_back(val);
        }
        auto it = resp->headers.find(key);
        if (it == resp->headers.end()) {
            resp->headers[key] = val;
        } else {
            it->second += "\n" + val;
        }
    }
    return total;
}

struct FileDownloadCtx {
    std::ofstream* ofs = nullptr;
    int64_t baseOffset = 0;
    int64_t received = 0;
    std::atomic<bool>* cancelFlag = nullptr;
    std::function<void(int64_t, int64_t)> onProgress;
};

size_t writeFileCb(char* ptr, size_t size, size_t nmemb, void* userdata) {
    auto* ctx = static_cast<FileDownloadCtx*>(userdata);
    if (ctx->cancelFlag && ctx->cancelFlag->load()) return 0;
    size_t total = size * nmemb;
    ctx->ofs->write(ptr, static_cast<std::streamsize>(total));
    if (!ctx->ofs->good()) return 0;
    ctx->received += static_cast<int64_t>(total);
    return total;
}

int progressCb(void* clientp, curl_off_t dltotal, curl_off_t dlnow, curl_off_t, curl_off_t) {
    auto* ctx = static_cast<FileDownloadCtx*>(clientp);
    if (ctx->cancelFlag && ctx->cancelFlag->load()) return 1;
    if (ctx->onProgress) {
        int64_t total = dltotal > 0 ? (ctx->baseOffset + static_cast<int64_t>(dltotal)) : 0;
        ctx->onProgress(ctx->baseOffset + static_cast<int64_t>(dlnow), total);
    }
    return 0;
}
#endif

}

HttpClient& HttpClient::instance() {
    static HttpClient inst;
    return inst;
}

void HttpClient::globalInit() {
    if (initialized_) return;
#ifdef THL_HAVE_CURL
    curl_global_init(CURL_GLOBAL_DEFAULT);
#endif
    initialized_ = true;
}

void HttpClient::globalCleanup() {
    if (!initialized_) return;
#ifdef THL_HAVE_CURL
    curl_global_cleanup();
#endif
    initialized_ = false;
}

HttpResponse HttpClient::perform(const HttpRequest& req) const {
    HttpResponse resp;
    int64_t startMs = RuntimeLogger::nowMs();
#ifdef THL_HAVE_CURL
    CURL* curl = curl_easy_init();
    if (!curl) {
        resp.error = "curl_easy_init failed";
        return resp;
    }
    curl_easy_setopt(curl, CURLOPT_URL, req.url.c_str());
    curl_easy_setopt(curl, CURLOPT_FOLLOWLOCATION, req.followRedirects ? 1L : 0L);
    curl_easy_setopt(curl, CURLOPT_MAXREDIRS, 8L);
    curl_easy_setopt(curl, CURLOPT_NOSIGNAL, 1L);
    curl_easy_setopt(curl, CURLOPT_ACCEPT_ENCODING, "");
    curl_easy_setopt(curl, CURLOPT_TIMEOUT_MS, static_cast<long>(std::max(3000, req.timeoutMs)));
    curl_easy_setopt(curl, CURLOPT_CONNECTTIMEOUT_MS, static_cast<long>(std::min(10000, std::max(3000, req.timeoutMs))));
    curl_easy_setopt(curl, CURLOPT_SSL_VERIFYPEER, 1L);
    curl_easy_setopt(curl, CURLOPT_SSL_VERIFYHOST, 2L);

    if (req.method == "HEAD") {
        curl_easy_setopt(curl, CURLOPT_NOBODY, 1L);
    } else if (req.method == "POST") {
        curl_easy_setopt(curl, CURLOPT_POST, 1L);
        curl_easy_setopt(curl, CURLOPT_POSTFIELDS, req.body.data());
        curl_easy_setopt(curl, CURLOPT_POSTFIELDSIZE, static_cast<long>(req.body.size()));
    } else if (req.method != "GET") {
        curl_easy_setopt(curl, CURLOPT_CUSTOMREQUEST, req.method.c_str());
        if (!req.body.empty()) {
            curl_easy_setopt(curl, CURLOPT_POSTFIELDS, req.body.data());
            curl_easy_setopt(curl, CURLOPT_POSTFIELDSIZE, static_cast<long>(req.body.size()));
        }
    }

    struct curl_slist* headerList = nullptr;
    for (const auto& kv : req.headers) {
        std::string line = kv.first + ": " + kv.second;
        headerList = curl_slist_append(headerList, line.c_str());
    }
    if (headerList) {
        curl_easy_setopt(curl, CURLOPT_HTTPHEADER, headerList);
    }

    WriteBufferCtx writeCtx{&resp.body, req.maxBytes};
    curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, writeBufferCb);
    curl_easy_setopt(curl, CURLOPT_WRITEDATA, &writeCtx);
    curl_easy_setopt(curl, CURLOPT_HEADERFUNCTION, headerCb);
    curl_easy_setopt(curl, CURLOPT_HEADERDATA, &resp);

    CURLcode res = curl_easy_perform(curl);
    long statusCode = 0;
    curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &statusCode);
    resp.status = static_cast<int>(statusCode);
    if (res != CURLE_OK) {
        resp.error = curl_easy_strerror(res);
    }

    if (headerList) curl_slist_free_all(headerList);
    curl_easy_cleanup(curl);
#else
    (void)req;
    resp.error = "libcurl not linked";
#endif

    RuntimeLogger::instance().recordNetwork({
        startMs,
        req.method,
        req.url,
        resp.status,
        RuntimeLogger::nowMs() - startMs,
        resp.ok(),
        resp.error
    });
    return resp;
}

bool HttpClient::downloadToFile(const std::string& url,
                                const std::map<std::string, std::string>& headers,
                                const std::string& destPath,
                                int64_t resumeFrom,
                                std::atomic<bool>* cancelFlag,
                                std::function<void(int64_t downloaded, int64_t total)> onProgress,
                                std::string* errorOut) const {
#ifdef THL_HAVE_CURL
    std::ios::openmode mode = std::ios::binary | (resumeFrom > 0 ? std::ios::app : std::ios::trunc);
    std::ofstream ofs(destPath, mode);
    if (!ofs.is_open()) {
        if (errorOut) *errorOut = "cannot open destination file";
        return false;
    }
    CURL* curl = curl_easy_init();
    if (!curl) {
        if (errorOut) *errorOut = "curl_easy_init failed";
        return false;
    }
    curl_easy_setopt(curl, CURLOPT_URL, url.c_str());
    curl_easy_setopt(curl, CURLOPT_FOLLOWLOCATION, 1L);
    curl_easy_setopt(curl, CURLOPT_MAXREDIRS, 8L);
    curl_easy_setopt(curl, CURLOPT_NOSIGNAL, 1L);
    curl_easy_setopt(curl, CURLOPT_CONNECTTIMEOUT, 12L);
    curl_easy_setopt(curl, CURLOPT_LOW_SPEED_TIME, 20L);
    curl_easy_setopt(curl, CURLOPT_LOW_SPEED_LIMIT, 1024L);
    if (resumeFrom > 0) {
        curl_easy_setopt(curl, CURLOPT_RESUME_FROM_LARGE, static_cast<curl_off_t>(resumeFrom));
    }
    struct curl_slist* headerList = nullptr;
    for (const auto& kv : headers) {
        std::string line = kv.first + ": " + kv.second;
        headerList = curl_slist_append(headerList, line.c_str());
    }
    if (headerList) curl_easy_setopt(curl, CURLOPT_HTTPHEADER, headerList);

    FileDownloadCtx ctx{&ofs, resumeFrom, 0, cancelFlag, onProgress};
    curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, writeFileCb);
    curl_easy_setopt(curl, CURLOPT_WRITEDATA, &ctx);
    curl_easy_setopt(curl, CURLOPT_NOPROGRESS, 0L);
    curl_easy_setopt(curl, CURLOPT_XFERINFOFUNCTION, progressCb);
    curl_easy_setopt(curl, CURLOPT_XFERINFODATA, &ctx);

    CURLcode res = curl_easy_perform(curl);
    long statusCode = 0;
    curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &statusCode);
    if (headerList) curl_slist_free_all(headerList);
    curl_easy_cleanup(curl);
    ofs.close();

    if (res != CURLE_OK) {
        if (errorOut) *errorOut = curl_easy_strerror(res);
        return false;
    }
    if (statusCode < 200 || statusCode >= 300) {
        if (errorOut) *errorOut = "HTTP " + std::to_string(statusCode);
        return false;
    }
    return true;
#else
    (void)url;
    (void)headers;
    (void)destPath;
    (void)resumeFrom;
    (void)cancelFlag;
    (void)onProgress;
    if (errorOut) *errorOut = "libcurl not linked";
    return false;
#endif
}

}
