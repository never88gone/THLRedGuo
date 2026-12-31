#pragma once

#include <string>

#include "core/sync/WebDavClient.hpp"

namespace thl {

struct WebDavSyncResult {
    bool ok = false;
    std::string message;
    int followsCount = 0;
    int historyCount = 0;
};

class WebDavSyncService {
public:
    static WebDavSyncService& instance();

    WebDavConfig loadConfig() const;
    bool saveConfig(const WebDavConfig& config) const;
    bool testConnection(const WebDavConfig& config, std::string* errorOut = nullptr) const;
    WebDavSyncResult syncNow(const WebDavConfig& config) const;
};

}
