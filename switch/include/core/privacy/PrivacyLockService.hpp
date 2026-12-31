#pragma once

#include <string>

namespace thl {

class PrivacyLockService {
public:
    static PrivacyLockService& instance();

    bool isEnabled() const;
    bool isUnlocked() const { return unlocked_; }
    void lock() { unlocked_ = false; }
    bool verifyPin(const std::string& pin);
    void setPin(const std::string& pin);
    void disable();

private:
    bool unlocked_ = false;
};

}
