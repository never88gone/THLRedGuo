#pragma once

#include <cstdint>
#include <deque>
#include <mutex>
#include <string>
#include <vector>

namespace thl {

struct LogEntry {
    int64_t timestampMs = 0;
    std::string level;
    std::string tag;
    std::string message;
};

struct NetworkDiagnosticEntry {
    int64_t timeMs = 0;
    std::string method;
    std::string url;
    int status = 0;
    int64_t durationMs = 0;
    bool ok = false;
    std::string error;
};

class RuntimeLogger {
public:
    static RuntimeLogger& instance();

    void info(const std::string& tag, const std::string& message);
    void warn(const std::string& tag, const std::string& message);
    void error(const std::string& tag, const std::string& message);

    void recordNetwork(const NetworkDiagnosticEntry& entry);
    std::vector<LogEntry> logs(size_t limit = 200) const;
    std::vector<NetworkDiagnosticEntry> networkLogs(size_t limit = 60) const;
    void clear();
    std::string exportText() const;

    static int64_t nowMs();

private:
    void push(const std::string& level, const std::string& tag, const std::string& message);

    mutable std::mutex mutex_;
    std::deque<LogEntry> logs_;
    std::deque<NetworkDiagnosticEntry> networkLogs_;
};

}
