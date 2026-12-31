#pragma once

#include <map>
#include <mutex>
#include <string>

#include "models/Account.hpp"

namespace thl {

struct QrLoginTicket {
    bool ok = false;
    std::string token;
    std::string qrUrl;
    std::string error;
    std::map<std::string, std::string> cookies;
};

struct QrPollResult {
    std::string status;
    std::string message;
    bool loggedIn = false;
    AccountSession session;
};

struct LoginActionResult {
    bool ok = false;
    std::string message;
    AccountSession session;
};

class AccountService {
public:
    static AccountService& instance();

    void load();
    bool save() const;

    AccountSession session() const;
    bool isLoggedIn() const;
    void applySession(const AccountSession& session);
    void logout();

    QrLoginTicket startQrLogin();
    QrPollResult pollQrLogin(QrLoginTicket& ticket);
    LoginActionResult sendPhoneSms(const std::string& phone, std::map<std::string, std::string>& cookieJar);
    LoginActionResult loginWithPhoneCode(const std::string& phone,
                                         const std::string& code,
                                         std::map<std::string, std::string>& cookieJar);
    LoginActionResult verifyCurrentSession();

private:
    bool performAccountHttp(const std::string& action,
                            const std::string& payloadJson,
                            std::map<std::string, std::string>& cookieJar,
                            std::string& parsedJsonOut,
                            std::string& errorOut);
    static void mergeSetCookies(std::map<std::string, std::string>& jar,
                                const std::vector<std::string>& setCookies);
    static std::string buildCookieHeader(const std::map<std::string, std::string>& jar);
    static bool hasSessionCookie(const std::map<std::string, std::string>& jar);
    static bool isAllowedAccountUrl(const std::string& url);

    mutable std::mutex mutex_;
    AccountSession session_;
};

}
