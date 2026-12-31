#include "core/log/RuntimeLogger.hpp"

#include <chrono>
#include <sstream>

namespace thl {

RuntimeLogger& RuntimeLogger::instance() {
    static RuntimeLogger inst;
    return inst;
}

int64_t RuntimeLogger::nowMs() {
    auto now = std::chrono::system_clock::now().time_since_epoch();
    return std::chrono::duration_cast<std::chrono::milliseconds>(now).count();
}

void RuntimeLogger::push(const std::string& level, const std::string& tag, const std::string& message) {
    std::lock_guard<std::mutex> lock(mutex_);
    logs_.push_front({nowMs(), level, tag, message});
    while (logs_.size() > 500) {
        logs_.pop_back();
    }
}

void RuntimeLogger::info(const std::string& tag, const std::string& message) {
    push("INFO", tag, message);
}

void RuntimeLogger::warn(const std::string& tag, const std::string& message) {
    push("WARN", tag, message);
}

void RuntimeLogger::error(const std::string& tag, const std::string& message) {
    push("ERROR", tag, message);
}

void RuntimeLogger::recordNetwork(const NetworkDiagnosticEntry& entry) {
    std::lock_guard<std::mutex> lock(mutex_);
    NetworkDiagnosticEntry clean = entry;
    auto qpos = clean.url.find('?');
    if (qpos != std::string::npos) {
        clean.url = clean.url.substr(0, qpos);
    }
    if (clean.timeMs == 0) clean.timeMs = nowMs();
    networkLogs_.push_front(clean);
    while (networkLogs_.size() > 100) {
        networkLogs_.pop_back();
    }
}

std::vector<LogEntry> RuntimeLogger::logs(size_t limit) const {
    std::lock_guard<std::mutex> lock(mutex_);
    std::vector<LogEntry> out;
    size_t count = std::min(limit, logs_.size());
    out.reserve(count);
    for (size_t i = 0; i < count; ++i) {
        out.push_back(logs_[i]);
    }
    return out;
}

std::vector<NetworkDiagnosticEntry> RuntimeLogger::networkLogs(size_t limit) const {
    std::lock_guard<std::mutex> lock(mutex_);
    std::vector<NetworkDiagnosticEntry> out;
    size_t count = std::min(limit, networkLogs_.size());
    out.reserve(count);
    for (size_t i = 0; i < count; ++i) {
        out.push_back(networkLogs_[i]);
    }
    return out;
}

void RuntimeLogger::clear() {
    std::lock_guard<std::mutex> lock(mutex_);
    logs_.clear();
    networkLogs_.clear();
}

std::string RuntimeLogger::exportText() const {
    std::lock_guard<std::mutex> lock(mutex_);
    std::ostringstream oss;
    oss << "=== Runtime Logs ===\n";
    for (const auto& entry : logs_) {
        oss << "[" << entry.timestampMs << "][" << entry.level << "][" << entry.tag << "] "
            << entry.message << "\n";
    }
    oss << "\n=== Network Diagnostics ===\n";
    for (const auto& n : networkLogs_) {
        oss << "[" << n.timeMs << "] " << n.method << " " << n.url
            << " -> " << n.status << " (" << n.durationMs << "ms)"
            << (n.error.empty() ? "" : (" err=" + n.error)) << "\n";
    }
    return oss.str();
}

}
