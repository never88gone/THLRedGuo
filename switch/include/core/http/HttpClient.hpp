#pragma once

#include <atomic>
#include <cstdint>
#include <functional>
#include <map>
#include <string>
#include <vector>

namespace thl {

struct HttpRequest {
    std::string url;
    std::string method = "GET";
    std::map<std::string, std::string> headers;
    std::vector<uint8_t> body;
    int timeoutMs = 15000;
    bool followRedirects = true;
    int64_t maxBytes = 4 * 1024 * 1024;
};

struct HttpResponse {
    int status = 0;
    std::map<std::string, std::string> headers;
    std::vector<std::string> setCookies;
    std::vector<uint8_t> body;
    std::string error;

    bool ok() const { return status >= 200 && status < 300; }
    std::string text() const {
        return std::string(reinterpret_cast<const char*>(body.data()), body.size());
    }
};

class HttpClient {
public:
    static HttpClient& instance();

    void globalInit();
    void globalCleanup();

    HttpResponse perform(const HttpRequest& req) const;
    bool downloadToFile(const std::string& url,
                        const std::map<std::string, std::string>& headers,
                        const std::string& destPath,
                        int64_t resumeFrom,
                        std::atomic<bool>* cancelFlag,
                        std::function<void(int64_t downloaded, int64_t total)> onProgress,
                        std::string* errorOut) const;

private:
    bool initialized_ = false;
};

}
