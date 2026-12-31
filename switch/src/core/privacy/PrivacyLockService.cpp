#include "core/privacy/PrivacyLockService.hpp"

#include "core/crypto/AesCrypto.hpp"
#include "core/storage/LocalStore.hpp"

namespace thl {

PrivacyLockService& PrivacyLockService::instance() {
    static PrivacyLockService inst;
    return inst;
}

bool PrivacyLockService::isEnabled() const {
    auto p = LocalStore::instance().preferences();
    return p.privacyLockEnabled && !p.privacyPinHash.empty();
}

bool PrivacyLockService::verifyPin(const std::string& pin) {
    auto p = LocalStore::instance().preferences();
    if (!p.privacyLockEnabled || p.privacyPinHash.empty()) {
        unlocked_ = true;
        return true;
    }
    std::string hash = AesCrypto::sha256Hex("thl_pin:" + pin);
    if (hash == p.privacyPinHash) {
        unlocked_ = true;
        return true;
    }
    return false;
}

void PrivacyLockService::setPin(const std::string& pin) {
    auto p = LocalStore::instance().preferences();
    p.privacyLockEnabled = true;
    p.privacyPinHash = AesCrypto::sha256Hex("thl_pin:" + pin);
    LocalStore::instance().setPreferences(p);
    unlocked_ = true;
}

void PrivacyLockService::disable() {
    auto p = LocalStore::instance().preferences();
    p.privacyLockEnabled = false;
    p.privacyPinHash.clear();
    LocalStore::instance().setPreferences(p);
    unlocked_ = true;
}

}
