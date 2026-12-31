#include "core/account/LanPairingService.hpp"

#include <arpa/inet.h>
#if !defined(__SWITCH__)
#include <ifaddrs.h>
#endif
#include <net/if.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>

#include <algorithm>
#include <cstring>
#include <ctime>
#include <sstream>

#include <nlohmann/json.hpp>

#ifdef __SWITCH__
#include <switch.h>
#endif

#include "core/account/AccountService.hpp"
#include "core/crypto/AesCrypto.hpp"
#include "core/log/RuntimeLogger.hpp"

using json = nlohmann::json;

namespace thl {

namespace {

bool isPrivateIpv4(uint32_t hostOrderIp, bool allowLoopback) {
    uint8_t b0 = static_cast<uint8_t>((hostOrderIp >> 24) & 0xFF);
    uint8_t b1 = static_cast<uint8_t>((hostOrderIp >> 16) & 0xFF);
    if (b0 == 127) return allowLoopback;
    if (b0 == 10) return true;
    if (b0 == 172 && b1 >= 16 && b1 <= 31) return true;
    if (b0 == 192 && b1 == 168) return true;
    if (b0 == 169 && b1 == 254) return true;
    return false;
}

std::string urlEncodeParam(const std::string& raw) {
    std::ostringstream oss;
    static const char kHex[] = "0123456789ABCDEF";
    for (unsigned char c : raw) {
        if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
            (c >= '0' && c <= '9') || c == '-' || c == '_' || c == '.' || c == '~') {
            oss << static_cast<char>(c);
        } else {
            oss << '%' << kHex[(c >> 4) & 0xF] << kHex[c & 0xF];
        }
    }
    return oss.str();
}

}

LanPairingService& LanPairingService::instance() {
    static LanPairingService inst;
    return inst;
}

std::string LanPairingService::detectLocalIpv4(bool allowLoopback) {
#ifdef __SWITCH__
    if (R_SUCCEEDED(nifmInitialize(NifmServiceType_User))) {
        u32 ip = 0;
        Result rc = nifmGetCurrentIpAddress(&ip);
        nifmExit();
        if (R_SUCCEEDED(rc) && ip != 0) {
            in_addr addr{};
            addr.s_addr = ip;
            char buf[INET_ADDRSTRLEN] = {0};
            if (::inet_ntop(AF_INET, &addr, buf, sizeof(buf))) {
                return buf;
            }
        }
    }
#endif
#if !defined(__SWITCH__)
    struct ifaddrs* ifaddr = nullptr;
    if (::getifaddrs(&ifaddr) == 0 && ifaddr) {
        std::string fallback;
        for (auto* ifa = ifaddr; ifa != nullptr; ifa = ifa->ifa_next) {
            if (!ifa->ifa_addr || ifa->ifa_addr->sa_family != AF_INET) continue;
            if ((ifa->ifa_flags & IFF_UP) == 0) continue;
            auto* sin = reinterpret_cast<sockaddr_in*>(ifa->ifa_addr);
            uint32_t hostIp = ntohl(sin->sin_addr.s_addr);
            char buf[INET_ADDRSTRLEN] = {0};
            if (!::inet_ntop(AF_INET, &sin->sin_addr, buf, sizeof(buf))) continue;
            if ((ifa->ifa_flags & IFF_LOOPBACK) == 0 && isPrivateIpv4(hostIp, false)) {
                ::freeifaddrs(ifaddr);
                return buf;
            }
            if (allowLoopback && (ifa->ifa_flags & IFF_LOOPBACK) != 0 && fallback.empty()) {
                fallback = buf;
            }
        }
        ::freeifaddrs(ifaddr);
        if (!fallback.empty()) return fallback;
    }
#endif
    return allowLoopback ? "127.0.0.1" : "";
}

bool LanPairingService::start(int port, bool allowLoopback) {
    stop();
    std::string detectedIp = detectLocalIpv4(allowLoopback);
    if (detectedIp.empty()) {
        RuntimeLogger::instance().warn("LanPairing", "未检测到可用的局域网 IPv4 地址");
        return false;
    }

    int fd = ::socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) return false;
    int opt = 1;
    ::setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &opt, sizeof(opt));

    sockaddr_in addr{};
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = INADDR_ANY;
    addr.sin_port = htons(static_cast<uint16_t>(std::max(0, port)));
    if (::bind(fd, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) < 0 ||
        ::listen(fd, 4) < 0) {
        ::close(fd);
        return false;
    }

    sockaddr_in bound{};
    socklen_t len = sizeof(bound);
    int actualPort = port;
    if (::getsockname(fd, reinterpret_cast<sockaddr*>(&bound), &len) == 0) {
        actualPort = ntohs(bound.sin_port);
    }

    auto idBytes = AesCrypto::randomBytes(16);
    auto randKey = AesCrypto::randomBytes(32);
    auto codeRand = AesCrypto::randomBytes(4);
    uint32_t rawNum = (static_cast<uint32_t>(codeRand[0]) << 24) |
                      (static_cast<uint32_t>(codeRand[1]) << 16) |
                      (static_cast<uint32_t>(codeRand[2]) << 8) |
                      static_cast<uint32_t>(codeRand[3]);

    {
        std::lock_guard<std::mutex> lock(mutex_);
        allowLoopback_ = allowLoopback;
        serverFd_ = fd;
        port_ = actualPort;
        host_ = detectedIp;
        pairId_ = AesCrypto::hexEncode(idBytes);
        key_ = randKey;
        code_ = std::to_string(100000 + (rawNum % 900000));
        expiresAtSec_ = static_cast<int64_t>(std::time(nullptr)) + 120;
        hasPrepared_ = false;
        transferId_.clear();
        preparedSession_ = {};
        seenNonces_.clear();
    }

    running_ = true;
    worker_ = std::thread([this]() { acceptLoop(); });
    RuntimeLogger::instance().info("LanPairing", "加密局域网配对服务已启动 " + detectedIp + ":" + std::to_string(actualPort));
    return true;
}

void LanPairingService::stop() {
    if (!running_ && serverFd_ < 0) return;
    running_ = false;
    int fd = -1;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        fd = serverFd_;
        serverFd_ = -1;
    }
    if (fd >= 0) {
        ::shutdown(fd, SHUT_RDWR);
        ::close(fd);
    }
    if (worker_.joinable()) {
        worker_.join();
    }
}

std::string LanPairingService::pairingId() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return pairId_;
}

std::string LanPairingService::pairingCode() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return code_;
}

std::string LanPairingService::localIp() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return host_;
}

std::string LanPairingService::localAddress() const {
    std::lock_guard<std::mutex> lock(mutex_);
    if (host_.empty()) return "";
    return "http://" + host_ + ":" + std::to_string(port_) + "/thl/account-pair/v1";
}

std::string LanPairingService::pairingUri() const {
    std::lock_guard<std::mutex> lock(mutex_);
    if (host_.empty() || key_.size() != 32 || pairId_.empty()) return "";
    return "thlhaw://account-pair?v=1&id=" + pairId_ +
           "&host=" + urlEncodeParam(host_) +
           "&port=" + std::to_string(port_) +
           "&name=" + urlEncodeParam("Nintendo Switch") +
           "&expires=" + std::to_string(expiresAtSec_) +
           "#key=" + AesCrypto::base64UrlEncodeNoPad(key_);
}

void LanPairingService::setOnPaired(std::function<void(const AccountSession&)> cb) {
    std::lock_guard<std::mutex> lock(mutex_);
    onPaired_ = std::move(cb);
}

std::vector<uint8_t> LanPairingService::directionKey(bool response) const {
    std::vector<uint8_t> salt(pairId_.begin(), pairId_.end());
    std::string infoStr = response ? "THL-HAW/ACCOUNT/v1/server" : "THL-HAW/ACCOUNT/v1/client";
    std::vector<uint8_t> info(infoStr.begin(), infoStr.end());
    std::vector<uint8_t> derived;
    AesCrypto::hkdfSha256(key_, salt, info, 32, derived);
    return derived;
}

bool LanPairingService::sealEnvelope(const std::string& plainJson, bool response, std::string& outJson) const {
    auto dkey = directionKey(response);
    if (dkey.size() != 32) return false;
    auto nonce = AesCrypto::randomBytes(12);
    std::string aadStr = "THL-HAW/ACCOUNT/v1/" + pairId_ + (response ? "/response" : "/request");
    std::vector<uint8_t> aad(aadStr.begin(), aadStr.end());
    std::vector<uint8_t> plain(plainJson.begin(), plainJson.end());
    std::vector<uint8_t> cipher, tag;
    if (!AesCrypto::aes256GcmEncryptAad(dkey, nonce, aad, plain, cipher, tag)) return false;
    json env = {
        {"v", 1},
        {"id", pairId_},
        {"nonce", AesCrypto::base64UrlEncodeNoPad(nonce)},
        {"cipher", AesCrypto::base64UrlEncodeNoPad(cipher)},
        {"tag", AesCrypto::base64UrlEncodeNoPad(tag)}
    };
    outJson = env.dump();
    return true;
}

bool LanPairingService::openEnvelope(const std::string& envJson,
                                     bool response,
                                     std::string& plainJsonOut,
                                     std::string& nonceOut) const {
    if (static_cast<int64_t>(std::time(nullptr)) >= expiresAtSec_) return false;
    json env = json::parse(envJson, nullptr, false);
    if (env.is_discarded() || !env.is_object()) return false;
    if (env.value("v", 0) != 1 || env.value("id", "") != pairId_) return false;
    std::string nonceB64 = env.value("nonce", "");
    std::string cipherB64 = env.value("cipher", "");
    std::string tagB64 = env.value("tag", "");
    auto nonce = AesCrypto::base64Decode(nonceB64);
    auto cipher = AesCrypto::base64Decode(cipherB64);
    auto tag = AesCrypto::base64Decode(tagB64);
    if (nonce.size() != 12 || tag.size() != 16 || cipher.size() > 68 * 1024) return false;
    auto dkey = directionKey(response);
    if (dkey.size() != 32) return false;
    std::string aadStr = "THL-HAW/ACCOUNT/v1/" + pairId_ + (response ? "/response" : "/request");
    std::vector<uint8_t> aad(aadStr.begin(), aadStr.end());
    std::vector<uint8_t> plain;
    if (!AesCrypto::aes256GcmDecryptAad(dkey, nonce, aad, cipher, tag, plain)) return false;
    plainJsonOut.assign(reinterpret_cast<const char*>(plain.data()), plain.size());
    nonceOut = nonceB64;
    return true;
}

bool LanPairingService::handleEncryptedPair(const std::string& body, std::string& replyJsonOut) {
    std::function<void(const AccountSession&)> cb;
    AccountSession acceptedSession;
    bool notifyPaired = false;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        std::string plainStr, nonce;
        if (!openEnvelope(body, false, plainStr, nonce)) return false;
        if (seenNonces_.count(nonce) || seenNonces_.size() >= 20) return false;
        seenNonces_.insert(nonce);

        json payload = json::parse(plainStr, nullptr, false);
        if (payload.is_discarded() || !payload.is_object()) return false;
        std::string action = payload.value("action", "");
        std::string reqId = payload.value("requestId", "");
        if (reqId.size() != 32) return false;

        if (action == "hello") {
            json reply = {{"requestId", reqId}, {"status", "ready"}, {"name", "Nintendo Switch"}};
            return sealEnvelope(reply.dump(), true, replyJsonOut);
        }
        if (action == "session") {
            std::string sessB64 = payload.value("session", "");
            auto sessBytes = AesCrypto::base64Decode(sessB64);
            std::string sessStr(reinterpret_cast<const char*>(sessBytes.data()), sessBytes.size());
            json sj = json::parse(sessStr, nullptr, false);
            bool valid = !sj.is_discarded() && sj.is_object() &&
                         sj.value("v", 0) == 1 &&
                         sj.contains("cookies") && sj["cookies"].is_array() &&
                         !sj["cookies"].empty();
            if (valid) {
                std::ostringstream oss;
                bool first = true;
                for (const auto& c : sj["cookies"]) {
                    if (!c.is_object()) continue;
                    std::string k = c.value("name", "");
                    std::string v = c.value("value", "");
                    if (k.empty() || v.empty()) continue;
                    if (!first) oss << "; ";
                    first = false;
                    oss << k << "=" << v;
                }
                preparedSession_ = {};
                preparedSession_.userId = sj.value("id", "");
                preparedSession_.nickname = sj.value("nickname", "已配对红果账号");
                preparedSession_.cookieHeader = oss.str();
                preparedSession_.loggedIn = !preparedSession_.cookieHeader.empty();
                valid = preparedSession_.loggedIn;
                if (valid) {
                    hasPrepared_ = true;
                    transferId_ = reqId;
                }
            }
            json reply = {{"requestId", reqId}, {"status", valid ? "validated" : "rejected"}};
            return sealEnvelope(reply.dump(), true, replyJsonOut);
        }
        if (action == "commit") {
            if (!hasPrepared_ || payload.value("transferId", "") != transferId_) return false;
            acceptedSession = preparedSession_;
            hasPrepared_ = false;
            transferId_.clear();
            cb = onPaired_;
            notifyPaired = true;
            json reply = {{"requestId", reqId}, {"status", "accepted"}};
            if (!sealEnvelope(reply.dump(), true, replyJsonOut)) return false;
        } else {
            return false;
        }
    }

    if (notifyPaired) {
        AccountService::instance().applySession(acceptedSession);
        if (cb) cb(acceptedSession);
    }
    return true;
}

void LanPairingService::acceptLoop() {
    while (running_) {
        int srv = -1;
        {
            std::lock_guard<std::mutex> lock(mutex_);
            srv = serverFd_;
        }
        if (srv < 0) break;
        sockaddr_in clientAddr{};
        socklen_t len = sizeof(clientAddr);
        int fd = ::accept(srv, reinterpret_cast<sockaddr*>(&clientAddr), &len);
        if (fd < 0) break;
        uint32_t remoteIp = ntohl(clientAddr.sin_addr.s_addr);
        if (isPrivateIpv4(remoteIp, allowLoopback_)) {
            handleClient(fd);
        }
        ::close(fd);
    }
}

void LanPairingService::handleClient(int clientFd) {
    std::string raw;
    char buf[4096];
    for (int i = 0; i < 32 && raw.size() < 110 * 1024; ++i) {
        ssize_t n = ::recv(clientFd, buf, sizeof(buf), 0);
        if (n <= 0) break;
        raw.append(buf, static_cast<size_t>(n));
        auto hdrEnd = raw.find("\r\n\r\n");
        if (hdrEnd != std::string::npos) {
            std::string headers = raw.substr(0, hdrEnd);
            size_t contentLen = 0;
            auto clPos = headers.find("Content-Length:");
            if (clPos == std::string::npos) clPos = headers.find("content-length:");
            if (clPos != std::string::npos) {
                contentLen = static_cast<size_t>(std::strtoul(headers.c_str() + clPos + 15, nullptr, 10));
            }
            if (raw.size() >= hdrEnd + 4 + contentLen) break;
        }
    }
    if (raw.empty()) return;

    auto bodyPos = raw.find("\r\n\r\n");
    std::string body = bodyPos != std::string::npos ? raw.substr(bodyPos + 4) : "";

    auto sendJson = [&](int status, const std::string& jsonBody) {
        const char* statusText = status == 200 ? "OK" : (status == 403 ? "Forbidden" : (status == 404 ? "Not Found" : "Bad Request"));
        std::ostringstream oss;
        oss << "HTTP/1.1 " << status << " " << statusText << "\r\n"
            << "Content-Type: application/json; charset=utf-8\r\n"
            << "Cache-Control: no-store\r\n"
            << "Content-Length: " << jsonBody.size() << "\r\n"
            << "Connection: close\r\n\r\n" << jsonBody;
        std::string resp = oss.str();
        ::send(clientFd, resp.data(), resp.size(), 0);
    };

    if (raw.rfind("GET /ping", 0) == 0) {
        sendJson(200, R"({"ok":true,"device":"Nintendo Switch","protocol":"thl/account-pair/v1"})");
        return;
    }

    if (raw.rfind("POST /thl/account-pair/v1", 0) == 0) {
        std::string replyJson;
        if (!handleEncryptedPair(body, replyJson)) {
            sendJson(400, R"({"error":"PAIR_INVALID"})");
            return;
        }
        sendJson(200, replyJson);
        return;
    }

    if (raw.rfind("POST /pair", 0) == 0) {
        json j = json::parse(body, nullptr, false);
        if (j.is_discarded() || !j.is_object()) {
            sendJson(400, R"({"ok":false,"error":"invalid json"})");
            return;
        }
        std::string expected;
        std::function<void(const AccountSession&)> cb;
        {
            std::lock_guard<std::mutex> lock(mutex_);
            expected = code_;
            cb = onPaired_;
        }
        if (j.value("code", "") != expected) {
            sendJson(403, R"({"ok":false,"error":"invalid pairing code"})");
            return;
        }
        AccountSession session;
        session.userId = j.value("userId", "");
        session.nickname = j.value("nickname", "已配对账号");
        session.avatarUrl = j.value("avatarUrl", "");
        session.cookieHeader = j.value("cookieHeader", "");
        session.loggedIn = !session.cookieHeader.empty();
        if (!session.loggedIn) {
            sendJson(400, R"({"ok":false,"error":"missing cookieHeader"})");
            return;
        }
        AccountService::instance().applySession(session);
        if (cb) cb(session);
        sendJson(200, R"({"ok":true})");
        return;
    }

    sendJson(404, R"({"ok":false,"error":"not found"})");
}

}
