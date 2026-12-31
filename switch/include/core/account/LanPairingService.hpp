#pragma once

#include <atomic>
#include <functional>
#include <string>
#include <thread>

#include "models/Account.hpp"

namespace thl {

class LanPairingService {
public:
    static LanPairingService& instance();

    bool start(int port = 18765);
    void stop();
    bool isRunning() const { return running_; }
    int port() const { return port_; }
    std::string pairingCode() const { return code_; }
    std::string localAddress() const;

    void setOnPaired(std::function<void(const AccountSession&)> cb) { onPaired_ = std::move(cb); }

private:
    void acceptLoop();
    void handleClient(int clientFd);

    std::atomic<bool> running_{false};
    int serverFd_ = -1;
    int port_ = 18765;
    std::string code_;
    std::thread worker_;
    std::function<void(const AccountSession&)> onPaired_;
};

}
