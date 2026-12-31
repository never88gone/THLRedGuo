#pragma once

#include <atomic>
#include <functional>
#include <map>
#include <string>

namespace thl {

class HlsDownloader {
public:
    static bool isHlsUrl(const std::string& url);
    static bool downloadAndMerge(const std::string& m3u8Url,
                                 const std::map<std::string, std::string>& headers,
                                 const std::string& outputPath,
                                 std::atomic<bool>* cancelFlag,
                                 std::function<void(int64_t downloaded, int64_t total)> onProgress,
                                 std::string* errorOut);
};

}
