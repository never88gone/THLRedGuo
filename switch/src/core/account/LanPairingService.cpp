#include "core/account/LanPairingService.hpp"

#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>

#include <cstring>
#include <random>
#include <sstream>

#include <nlohmann/json.hpp>

#include "core/account/AccountService.hpp"
#include "core/log/RuntimeLogger.hpp"

using json = nlohmann::json;

namespace thl {

LanPairingService& LanPairingService::instance() {
    static LanPairingService inst;
    return inst;
}

bool LanPairingService::start(int port) {
    stop();
    port_ = port;
    std::random_device rd;
    int num = 100000 + static_cast<int>(rd() % 900000);
    code_ = std::to_string(num);

    serverFd_ = ::socket(AF_INET, SOCK_STREAM, 0);
    if (serverFd_ < 0) return false;
    int opt = 1;
    ::setsockopt(serverFd_, SOL_SOCKET, SO_REUSEADDR, &opt, sizeof(opt));

    sockaddr_in addr{};
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = INADDR_ANY;
    addr.sin_port = htons(static_cast<uint16_t>(port_));
    if (::bind(serverFd_, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) < 0 ||
        ::listen(serverFd_, 4) < 0) {
        ::close(serverFd_);
        serverFd_ = -1;
        return false;
    }
    running_ = true;
    worker_ = std::thread([this]() { acceptLoop(); });
    RuntimeLogger::instance().info("LanPairing", "局域网配对服务已启动 :" + std::to_string(port_) + " code=" + code_);
    return true;
}

void LanPairingService::stop() {
    if (!running_ && serverFd_ < 0) return;
    running_ = false;
    if (serverFd_ >= 0) {
        ::shutdown(serverFd_, SHUT_RDWR);
        ::close(serverFd_);
        serverFd_ = -1;
    }
    if (worker_.joinable()) {
        worker_.join();
    }
}

std::string LanPairingService::localAddress() const {
    return "http://<Switch-IP>:" + std::to_string(port_) + "/pair";
}

void LanPairingService::acceptLoop() {
    while (running_) {
        sockaddr_in clientAddr{};
        socklen_t len = sizeof(clientAddr);
        int fd = ::accept(serverFd_, reinterpret_cast<sockaddr*>(&clientAddr), &len);
        if (fd < 0) break;
        handleClient(fd);
        ::close(fd);
    }
}

void LanPairingService::handleClient(int clientFd) {
    char buf[8192];
    ssize_t n = ::recv(clientFd, buf, sizeof(buf) - 1, 0);
    if (n <= 0) return;
    buf[n] = '\0';
    std::string req(buf, static_cast<size_t>(n));
    auto bodyPos = req.find("\r\n\r\n");
    std::string body = bodyPos != std::string::npos ? req.substr(bodyPos + 4) : "";

    auto sendJson = [&](int status, const std::string& jsonBody) {
        std::ostringstream oss;
        oss << "HTTP/1.1 " << status << (status == 200 ? " OK" : " Bad Request") << "\r\n"
            << "Content-Type: application/json; charset=utf-8\r\n"
            << "Content-Length: " << jsonBody.size() << "\r\n"
            << "Connection: close\r\n\r\n" << jsonBody;
        std::string resp = oss.str();
        ::send(clientFd, resp.data(), resp.size(), 0);
    };

    if (req.rfind("GET /ping", 0) == 0) {
        sendJson(200, R"({"ok":true,"device":"Nintendo Switch"})");
        return;
    }
    if (req.rfind("POST /pair", 0) != 0) {
        sendJson(404, R"({"ok":false,"error":"not found"})");
        return;
    }
    json j = json::parse(body, nullptr, false);
    if (j.is_discarded() || !j.is_object()) {
        sendJson(400, R"({"ok":false,"error":"invalid json"})");
        return;
    }
    if (j.value("code", "") != code_) {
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
    if (onPaired_) onPaired_(session);
    sendJson(200, R"({"ok":true})");
}

}
