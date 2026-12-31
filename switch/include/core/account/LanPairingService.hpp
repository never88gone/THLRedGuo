#pragma once

#include <atomic>
#include <cstdint>
#include <functional>
#include <mutex>
#include <set>
#include <string>
#include <thread>
#include <vector>

#include "models/Account.hpp"

namespace thl {

class LanPairingService {
public:
    static LanPairingService& instance();

    bool start(int port = 0, bool allowLoopback = false);
    void stop();
    bool isRunning() const { return running_; }
    int port() const { return port_; }
    std::string pairingId() const;
    std::string pairingUri() const;
    std::string pairingCode() const;
    std::string localIp() const;
    std::string localAddress() const;

    void setOnPaired(std::function<void(const AccountSession&)> cb);

    static std::string detectLocalIpv4(bool allowLoopback = false);

private:
    void acceptLoop();
    void handleClient(int clientFd);
    bool handleEncryptedPair(const std::string& body, std::string& replyJsonOut);
    bool sealEnvelope(const std::string& plainJson, bool response, std::string& outJson) const;
    bool openEnvelope(const std::string& envJson, bool response, std::string& plainJsonOut, std::string& nonceOut) const;
    std::vector<uint8_t> directionKey(bool response) const;

    std::atomic<bool> running_{false};
    bool allowLoopback_ = false;
    int serverFd_ = -1;
    int port_ = 0;
    int64_t expiresAtSec_ = 0;
    std::string host_;
    std::string pairId_;
    std::string code_;
    std::vector<uint8_t> key_;
    std::string transferId_;
    bool hasPrepared_ = false;
    AccountSession preparedSession_;
    std::set<std::string> seenNonces_;
    std::thread worker_;
    mutable std::mutex mutex_;
    std::function<void(const AccountSession&)> onPaired_;
};

}
