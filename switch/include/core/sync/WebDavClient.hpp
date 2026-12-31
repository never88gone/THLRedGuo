#pragma once

#include <string>

namespace thl {

struct WebDavConfig {
    std::string serverUrl;
    std::string username;
    std::string password;
    std::string remotePath = "thl_redlook_sync.json";
    std::string encryptionPassword;
};

class WebDavClient {
public:
    bool testConnection(const WebDavConfig& config, std::string* errorOut = nullptr) const;
    bool getRemoteText(const WebDavConfig& config, std::string& textOut, bool& notFound, std::string* errorOut = nullptr) const;
    bool putRemoteText(const WebDavConfig& config, const std::string& content, std::string* errorOut = nullptr) const;

private:
    static std::string buildAuthHeader(const std::string& username, const std::string& password);
    static std::string normalizeTargetUrl(const WebDavConfig& config);
};

}
