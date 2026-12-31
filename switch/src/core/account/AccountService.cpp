#include "core/account/AccountService.hpp"

#include <nlohmann/json.hpp>

#include "core/js/QuickJsRuntime.hpp"
#include "core/log/RuntimeLogger.hpp"
#include "core/storage/StoragePaths.hpp"

using json = nlohmann::json;

namespace thl {

AccountService& AccountService::instance() {
    static AccountService inst;
    return inst;
}

void AccountService::load() {
    std::lock_guard<std::mutex> lock(mutex_);
    std::string raw = StoragePaths::readTextFile(StoragePaths::instance().accountFile());
    if (raw.empty()) return;
    json j = json::parse(raw, nullptr, false);
    if (j.is_discarded() || !j.is_object()) return;
    session_.loggedIn = j.value("loggedIn", false);
    session_.userId = j.value("userId", "");
    session_.nickname = j.value("nickname", "");
    session_.avatarUrl = j.value("avatarUrl", "");
    session_.cookieHeader = j.value("cookieHeader", "");
    session_.updatedAtMs = j.value("updatedAtMs", static_cast<int64_t>(0));
    QuickJsRuntime::instance().setAccountCookie(session_.loggedIn, session_.cookieHeader);
}

bool AccountService::save() const {
    std::lock_guard<std::mutex> lock(mutex_);
    json j = {
        {"loggedIn", session_.loggedIn},
        {"userId", session_.userId},
        {"nickname", session_.nickname},
        {"avatarUrl", session_.avatarUrl},
        {"cookieHeader", session_.cookieHeader},
        {"updatedAtMs", session_.updatedAtMs}
    };
    return StoragePaths::writeTextFile(StoragePaths::instance().accountFile(), j.dump(2));
}

AccountSession AccountService::session() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return session_;
}

bool AccountService::isLoggedIn() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return session_.loggedIn && !session_.cookieHeader.empty();
}

void AccountService::applySession(const AccountSession& session) {
    {
        std::lock_guard<std::mutex> lock(mutex_);
        session_ = session;
        session_.loggedIn = !session.cookieHeader.empty();
        session_.updatedAtMs = RuntimeLogger::nowMs();
    }
    save();
    QuickJsRuntime::instance().setAccountCookie(session_.loggedIn, session_.cookieHeader);
    RuntimeLogger::instance().info("Account", "账号会话已更新: " + session_.nickname);
}

void AccountService::logout() {
    {
        std::lock_guard<std::mutex> lock(mutex_);
        session_ = {};
    }
    save();
    QuickJsRuntime::instance().setAccountCookie(false, "");
    RuntimeLogger::instance().info("Account", "已退出登录");
}

}
