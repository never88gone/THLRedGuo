#pragma once

#include <atomic>
#include <cstdint>
#include <map>
#include <string>
#include <vector>

namespace thl {

class CencDecryptor {
public:
    static bool decryptInPlace(std::vector<uint8_t>& buffer, const std::string& keyHex);
    static bool decryptFileInPlace(const std::string& filePath, const std::string& keyHex);
    static std::string fetchAndDecryptToCache(const std::string& url,
                                              const std::map<std::string, std::string>& headers,
                                              const std::string& keyHex,
                                              const std::string& cacheKey,
                                              std::atomic<bool>* cancelFlag = nullptr,
                                              std::string* errorOut = nullptr);
};

}
