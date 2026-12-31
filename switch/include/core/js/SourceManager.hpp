#pragma once

#include <string>
#include <vector>

namespace thl {

struct JsSourceMeta {
    std::string id;
    std::string name;
    std::string version;
    std::string description;
    std::vector<std::string> features;
    std::string filePath;
    std::string sha256;
    bool builtIn = false;

    bool hasFeature(const std::string& feature) const {
        for (const auto& f : features) {
            if (f == feature) return true;
        }
        return false;
    }
};

class SourceManager {
public:
    static SourceManager& instance();

    void scan();
    std::vector<JsSourceMeta> sources() const { return sources_; }
    JsSourceMeta activeSource() const;
    bool setActiveSource(const std::string& sourceId);
    bool importFromFile(const std::string& filePath, std::string* errorOut = nullptr);
    bool importFromUrl(const std::string& url, std::string* errorOut = nullptr);
    bool importFromScript(const std::string& fileName, const std::string& script, std::string* errorOut = nullptr);
    bool removeSource(const std::string& sourceId);
    std::string loadScript(const JsSourceMeta& meta) const;

    static JsSourceMeta parseMetaFromScript(const std::string& script);
    static bool isOfficialTrusted(const JsSourceMeta& meta);

private:
    std::vector<JsSourceMeta> sources_;
};

}
