#include "core/account/AccountService.hpp"

#include <algorithm>
#include <cctype>
#include <sstream>
#include <vector>

#include <nlohmann/json.hpp>

#include "core/http/HttpClient.hpp"
#include "core/js/QuickJsRuntime.hpp"
#include "core/log/RuntimeLogger.hpp"
#include "core/storage/StoragePaths.hpp"

using json = nlohmann::json;

namespace thl {

namespace {

std::string trimCookieToken(const std::string& s) {
    size_t a = 0;
    while (a < s.size() && (s[a] == ' ' || s[a] == '\t' || s[a] == '\r' || s[a] == '\n')) ++a;
    size_t b = s.size();
    while (b > a && (s[b - 1] == ' ' || s[b - 1] == '\t' || s[b - 1] == '\r' || s[b - 1] == '\n')) --b;
    return s.substr(a, b - a);
}

std::string toLowerText(std::string s) {
    std::transform(s.begin(), s.end(), s.begin(), [](unsigned char c) {
        return static_cast<char>(std::tolower(c));
    });
    return s;
}

std::string extractHost(const std::string& url) {
    if (url.rfind("https://", 0) != 0) return "";
    size_t start = 8;
    size_t end = url.find_first_of("/?:", start);
    std::string host = end == std::string::npos ? url.substr(start) : url.substr(start, end - start);
    return toLowerText(host);
}

bool isSessionCookieKey(const std::string& key) {
    return key == "sessionid" || key == "sessionid_ss" ||
           key == "sid_tt" || key == "sid_guard" ||
           key == "passport_auth_status";
}

bool isCredentialCookieKey(const std::string& key) {
    return key == "sessionid" || key == "sessionid_ss" ||
           key == "sid_guard" || key == "sid_tt" ||
           key == "uid_tt" || key == "uid_tt_ss" ||
           key == "sid_ucp_v1" || key == "ssid_ucp_v1" ||
           key == "passport_auth_status" || key == "passport_auth_status_ss";
}

}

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
    QuickJsRuntime::instance().setAccountCookie(session_.loggedIn && !session_.cookieHeader.empty(),
                                                session_.cookieHeader);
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
    bool active = false;
    std::string cookie;
    std::string nick;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        session_ = session;
        session_.loggedIn = !session.cookieHeader.empty();
        session_.updatedAtMs = RuntimeLogger::nowMs();
        active = session_.loggedIn;
        cookie = session_.cookieHeader;
        nick = session_.nickname;
    }
    save();
    QuickJsRuntime::instance().setAccountCookie(active, cookie);
    RuntimeLogger::instance().info("Account", "账号会话已更新: " + nick);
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

void AccountService::mergeSetCookies(std::map<std::string, std::string>& jar,
                                     const std::vector<std::string>& setCookies) {
    for (const auto& header : setCookies) {
        size_t semi = header.find(';');
        std::string pair = semi == std::string::npos ? header : header.substr(0, semi);
        size_t eq = pair.find('=');
        if (eq == std::string::npos) continue;
        std::string key = trimCookieToken(pair.substr(0, eq));
        std::string val = trimCookieToken(pair.substr(eq + 1));
        if (key.empty()) continue;
        if (val.empty()) {
            jar.erase(key);
        } else {
            jar[key] = val;
        }
    }
}

std::string AccountService::buildCookieHeader(const std::map<std::string, std::string>& jar) {
    std::ostringstream oss;
    bool first = true;
    for (const auto& kv : jar) {
        if (!first) oss << "; ";
        first = false;
        oss << kv.first << "=" << kv.second;
    }
    return oss.str();
}

bool AccountService::hasSessionCookie(const std::map<std::string, std::string>& jar) {
    for (const auto& kv : jar) {
        if (isSessionCookieKey(kv.first) && !kv.second.empty()) return true;
    }
    return false;
}

bool AccountService::isAllowedAccountUrl(const std::string& url) {
    std::string host = extractHost(url);
    if (host.empty()) return false;
    return host == "hongguoduanju.com" ||
           host == "reading.snssdk.com" ||
           host == "api5-normal.fqnovel.com" ||
           (host.size() > 12 && host.substr(host.size() - 12) == ".fqnovel.com") ||
           (host.size() > 11 && host.substr(host.size() - 11) == ".snssdk.com");
}

bool AccountService::performAccountHttp(const std::string& action,
                                        const std::string& payloadJson,
                                        std::map<std::string, std::string>& cookieJar,
                                        std::string& parsedJsonOut,
                                        std::string& errorOut) {
    std::string reqRaw = QuickJsRuntime::instance().buildAccountRequestJson(action, payloadJson);
    json reqJson = json::parse(reqRaw, nullptr, false);
    if (reqJson.is_discarded() || !reqJson.is_object() || reqJson.contains("__error")) {
        errorOut = reqJson.is_object() ? reqJson.value("__error", "构建账号请求失败") : "构建账号请求失败";
        return false;
    }
    std::string url = reqJson.value("url", "");
    if (!isAllowedAccountUrl(url)) {
        errorOut = "账号请求地址未通过域名校验";
        return false;
    }
    HttpRequest req;
    req.url = url;
    req.method = reqJson.value("method", "GET");
    req.followRedirects = false;
    req.timeoutMs = 15000;
    req.headers["User-Agent"] = "Mozilla/5.0 THLRedLook/1.0.0";
    req.headers["Referer"] = "https://hongguoduanju.com/";
    if (reqJson.contains("headers") && reqJson["headers"].is_object()) {
        for (auto it = reqJson["headers"].begin(); it != reqJson["headers"].end(); ++it) {
            if (it.value().is_string()) req.headers[it.key()] = it.value().get<std::string>();
        }
    }
    std::string cookieStr = buildCookieHeader(cookieJar);
    if (!cookieStr.empty()) req.headers["Cookie"] = cookieStr;
    auto csrfIt = cookieJar.find("passport_csrf_token");
    if (csrfIt == cookieJar.end()) csrfIt = cookieJar.find("passport_csrf_token_default");
    if (csrfIt != cookieJar.end() && !csrfIt->second.empty()) {
        req.headers["x-tt-passport-csrf-token"] = csrfIt->second;
    }
    std::string body = reqJson.value("body", reqJson.value("data", ""));
    if (req.method == "POST" && !body.empty()) {
        req.body.assign(body.begin(), body.end());
    }

    HttpResponse resp = HttpClient::instance().perform(req);
    mergeSetCookies(cookieJar, resp.setCookies);
    for (int hop = 0; hop < 3 && (resp.status == 301 || resp.status == 302 || resp.status == 303 || resp.status == 307 || resp.status == 308); ++hop) {
        auto locIt = resp.headers.find("location");
        if (locIt == resp.headers.end() || !isAllowedAccountUrl(locIt->second)) break;
        HttpRequest r2;
        r2.url = locIt->second;
        r2.method = "GET";
        r2.followRedirects = false;
        r2.timeoutMs = 15000;
        r2.headers["User-Agent"] = "Mozilla/5.0 THLRedLook/1.0.0";
        r2.headers["Cookie"] = buildCookieHeader(cookieJar);
        resp = HttpClient::instance().perform(r2);
        mergeSetCookies(cookieJar, resp.setCookies);
    }
    if (!resp.ok()) {
        errorOut = resp.error.empty() ? ("HTTP " + std::to_string(resp.status)) : resp.error;
        return false;
    }
    std::string rawResp = resp.text();
    parsedJsonOut = QuickJsRuntime::instance().parseAccountResponseJson(action, rawResp);
    json parsed = json::parse(parsedJsonOut, nullptr, false);
    if (parsed.is_discarded() || (parsed.is_object() && parsed.contains("__error"))) {
        errorOut = (parsed.is_object() ? parsed.value("__error", "账号响应解析失败") : "账号响应解析失败");
        return false;
    }
    return true;
}

QrLoginTicket AccountService::startQrLogin() {
    QrLoginTicket ticket;
    std::string parsedStr, err;
    if (!performAccountHttp("qr", "{}", ticket.cookies, parsedStr, err)) {
        ticket.error = err;
        return ticket;
    }
    json j = json::parse(parsedStr, nullptr, false);
    if (j.is_discarded() || !j.is_object()) {
        ticket.error = "二维码响应无效";
        return ticket;
    }
    ticket.token = j.value("token", "");
    ticket.qrUrl = j.value("qrUrl", "");
    ticket.ok = !ticket.token.empty() && !ticket.qrUrl.empty();
    if (!ticket.ok) ticket.error = j.value("message", "未获取到二维码地址");
    return ticket;
}

QrPollResult AccountService::pollQrLogin(QrLoginTicket& ticket) {
    QrPollResult out;
    if (!ticket.ok || ticket.token.empty()) {
        out.status = "error";
        out.message = "二维码会话无效";
        return out;
    }
    std::string parsedStr, err;
    json payload = {{"token", ticket.token}};
    if (!performAccountHttp("poll", payload.dump(), ticket.cookies, parsedStr, err)) {
        out.status = "error";
        out.message = err;
        return out;
    }
    json j = json::parse(parsedStr, nullptr, false);
    out.status = j.is_object() ? j.value("status", "waiting") : "waiting";
    if (out.status == "confirmed" || hasSessionCookie(ticket.cookies)) {
        std::map<std::string, std::string> credJar;
        for (const auto& kv : ticket.cookies) {
            if (isCredentialCookieKey(kv.first)) credJar[kv.first] = kv.second;
        }
        if (credJar.empty()) credJar = ticket.cookies;
        std::string infoStr, infoErr;
        AccountSession s;
        s.cookieHeader = buildCookieHeader(credJar);
        s.loggedIn = !s.cookieHeader.empty();
        if (performAccountHttp("webInfo", "{}", ticket.cookies, infoStr, infoErr)) {
            json ij = json::parse(infoStr, nullptr, false);
            if (ij.is_object()) {
                s.userId = ij.value("id", ij.value("userId", ""));
                s.nickname = ij.value("nickname", ij.value("name", "红果用户"));
                s.avatarUrl = ij.value("avatar", "");
            }
        }
        if (s.nickname.empty()) s.nickname = "红果用户";
        applySession(s);
        out.loggedIn = true;
        out.status = "confirmed";
        out.session = s;
        out.message = "扫码登录成功：" + s.nickname;
    } else if (out.status == "expired") {
        out.message = "二维码已过期，请重新获取";
    } else if (out.status == "scanned") {
        out.message = "已扫码，请在手机上点击确认登录";
    } else {
        out.message = "等待手机扫码确认...";
    }
    return out;
}

LoginActionResult AccountService::sendPhoneSms(const std::string& phone,
                                               std::map<std::string, std::string>& cookieJar) {
    LoginActionResult out;
    if (phone.size() < 7) {
        out.message = "请输入有效的手机号码";
        return out;
    }
    json payload = {{"country", "86"}, {"number", phone}};
    std::string parsedStr, err;
    if (!performAccountHttp("phoneSms", payload.dump(), cookieJar, parsedStr, err)) {
        out.message = err;
        return out;
    }
    out.ok = true;
    out.message = "验证码已发送，请查收短信";
    return out;
}

LoginActionResult AccountService::loginWithPhoneCode(const std::string& phone,
                                                     const std::string& code,
                                                     std::map<std::string, std::string>& cookieJar) {
    LoginActionResult out;
    if (phone.size() < 7 || code.size() < 4) {
        out.message = "请输入有效的手机号和验证码";
        return out;
    }
    json payload = {{"country", "86"}, {"number", phone}, {"code", code}};
    std::string parsedStr, err;
    if (!performAccountHttp("phoneCode", payload.dump(), cookieJar, parsedStr, err)) {
        out.message = err;
        return out;
    }
    if (!hasSessionCookie(cookieJar)) {
        out.message = "未收到有效登录凭证，请确认验证码是否正确";
        return out;
    }
    std::map<std::string, std::string> credJar;
    for (const auto& kv : cookieJar) {
        if (isCredentialCookieKey(kv.first)) credJar[kv.first] = kv.second;
    }
    if (credJar.empty()) credJar = cookieJar;
    AccountSession s;
    s.cookieHeader = buildCookieHeader(credJar);
    s.loggedIn = true;
    json j = json::parse(parsedStr, nullptr, false);
    if (j.is_object()) {
        s.userId = j.value("id", j.value("userId", ""));
        s.nickname = j.value("nickname", j.value("name", ""));
        s.avatarUrl = j.value("avatar", "");
    }
    std::string infoStr, infoErr;
    if (performAccountHttp("webInfo", "{}", cookieJar, infoStr, infoErr)) {
        json ij = json::parse(infoStr, nullptr, false);
        if (ij.is_object()) {
            if (s.userId.empty()) s.userId = ij.value("id", ij.value("userId", ""));
            if (s.nickname.empty()) s.nickname = ij.value("nickname", ij.value("name", ""));
            if (s.avatarUrl.empty()) s.avatarUrl = ij.value("avatar", "");
        }
    }
    if (s.nickname.empty()) s.nickname = "红果用户";
    applySession(s);
    out.ok = true;
    out.session = s;
    out.message = "登录成功：" + s.nickname;
    return out;
}

LoginActionResult AccountService::verifyCurrentSession() {
    LoginActionResult out;
    AccountSession cur = session();
    if (!cur.loggedIn || cur.cookieHeader.empty()) {
        out.message = "当前未登录";
        return out;
    }
    std::map<std::string, std::string> jar;
    std::istringstream iss(cur.cookieHeader);
    std::string token;
    while (std::getline(iss, token, ';')) {
        size_t eq = token.find('=');
        if (eq == std::string::npos) continue;
        jar[trimCookieToken(token.substr(0, eq))] = trimCookieToken(token.substr(eq + 1));
    }
    std::string infoStr, err;
    if (!performAccountHttp("webInfo", "{}", jar, infoStr, err)) {
        out.message = "会话校验未通过: " + err;
        return out;
    }
    json ij = json::parse(infoStr, nullptr, false);
    if (!ij.is_object() || ij.value("id", "").empty()) {
        out.message = "账号会话可能已过期，请重新登录";
        return out;
    }
    cur.userId = ij.value("id", cur.userId);
    cur.nickname = ij.value("nickname", cur.nickname.empty() ? "红果用户" : cur.nickname);
    cur.avatarUrl = ij.value("avatar", cur.avatarUrl);
    applySession(cur);
    out.ok = true;
    out.session = cur;
    out.message = "登录状态有效：" + cur.nickname;
    return out;
}

}
