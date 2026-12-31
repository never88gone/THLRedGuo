#pragma once

#include <mutex>
#include <string>

#include "models/Account.hpp"

namespace thl {

class AccountService {
public:
    static AccountService& instance();

    void load();
    bool save() const;

    AccountSession session() const;
    bool isLoggedIn() const;
    void applySession(const AccountSession& session);
    void logout();

private:
    mutable std::mutex mutex_;
    AccountSession session_;
};

}
