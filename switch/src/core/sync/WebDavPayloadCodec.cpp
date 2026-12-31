#include "core/sync/WebDavPayloadCodec.hpp"

#include <nlohmann/json.hpp>

#include "core/crypto/AesCrypto.hpp"

using json = nlohmann::json;

namespace thl {

namespace {

json snapshotToJson(const SyncSnapshotPayload& s) {
    json dArr = json::array();
    for (const auto& d : s.dramas) {
        dArr.push_back({
            {"id", d.id}, {"title", d.title}, {"coverUrl", d.coverUrl},
            {"remarks", d.remarks}, {"episodeCount", d.episodeCount},
            {"source", d.source}, {"category", d.category}
        });
    }
    json hArr = json::array();
    for (const auto& h : s.history) {
        hArr.push_back({
            {"dramaId", h.dramaId}, {"title", h.title}, {"coverUrl", h.coverUrl},
            {"episode", h.episode}, {"episodeId", h.episodeId},
            {"positionMs", h.positionMs}, {"durationMs", h.durationMs},
            {"updatedAtMs", h.updatedAtMs}
        });
    }
    return {
        {"format", s.format},
        {"version", s.version},
        {"encrypted", false},
        {"dramas", dArr},
        {"history", hArr},
        {"follows", s.follows},
        {"deletedFollows", s.deletedFollows},
        {"deletedHistory", s.deletedHistory},
        {"settings", {
            {"source", s.settings.source},
            {"danmaku", s.settings.danmaku},
            {"speed", s.settings.speed},
            {"quality", s.settings.quality},
            {"autoAdvance", s.settings.autoAdvance},
            {"verticalEpisodeSwipe", s.settings.verticalEpisodeSwipe},
            {"quietEpisodeAdvance", s.settings.quietEpisodeAdvance},
            {"updatedAt", s.settings.updatedAt}
        }},
        {"meta", {
            {"device", s.meta.device},
            {"updatedAtMs", s.meta.updatedAtMs}
        }}
    };
}

SyncSnapshotPayload snapshotFromJson(const json& j) {
    SyncSnapshotPayload s;
    s.format = j.value("format", WebDavPayloadCodec::kFormat);
    s.version = j.value("version", WebDavPayloadCodec::kVersion);
    if (j.contains("dramas") && j["dramas"].is_array()) {
        for (const auto& item : j["dramas"]) {
            if (!item.is_object()) continue;
            DramaItem d;
            d.id = item.value("id", "");
            d.title = item.value("title", "");
            d.coverUrl = item.value("coverUrl", "");
            d.remarks = item.value("remarks", "");
            d.episodeCount = item.value("episodeCount", 0);
            d.source = item.value("source", "");
            d.category = item.value("category", "");
            if (!d.id.empty()) s.dramas.push_back(d);
        }
    }
    if (j.contains("history") && j["history"].is_array()) {
        for (const auto& item : j["history"]) {
            if (!item.is_object()) continue;
            WatchHistoryItem h;
            h.dramaId = item.value("dramaId", item.value("id", ""));
            h.title = item.value("title", "");
            h.coverUrl = item.value("coverUrl", "");
            h.episode = item.value("episode", 1);
            h.episodeId = item.value("episodeId", "");
            h.positionMs = item.value("positionMs", static_cast<int64_t>(0));
            h.durationMs = item.value("durationMs", static_cast<int64_t>(0));
            h.updatedAtMs = item.value("updatedAtMs", static_cast<int64_t>(0));
            if (!h.dramaId.empty()) s.history.push_back(h);
        }
    }
    if (j.contains("follows") && j["follows"].is_array()) {
        for (const auto& id : j["follows"]) {
            if (id.is_string()) s.follows.push_back(id.get<std::string>());
        }
    }
    if (j.contains("deletedFollows") && j["deletedFollows"].is_object()) {
        for (auto it = j["deletedFollows"].begin(); it != j["deletedFollows"].end(); ++it) {
            if (it.value().is_number()) s.deletedFollows[it.key()] = it.value().get<int64_t>();
        }
    }
    if (j.contains("deletedHistory") && j["deletedHistory"].is_object()) {
        for (auto it = j["deletedHistory"].begin(); it != j["deletedHistory"].end(); ++it) {
            if (it.value().is_number()) s.deletedHistory[it.key()] = it.value().get<int64_t>();
        }
    }
    if (j.contains("settings") && j["settings"].is_object()) {
        const auto& st = j["settings"];
        s.settings.source = st.value("source", "hongguo");
        s.settings.danmaku = st.value("danmaku", true);
        s.settings.speed = st.value("speed", 1.0f);
        s.settings.quality = st.value("quality", 1080);
        s.settings.autoAdvance = st.value("autoAdvance", true);
        s.settings.verticalEpisodeSwipe = st.value("verticalEpisodeSwipe", true);
        s.settings.quietEpisodeAdvance = st.value("quietEpisodeAdvance", false);
        s.settings.updatedAt = st.value("updatedAt", static_cast<int64_t>(0));
    }
    if (j.contains("meta") && j["meta"].is_object()) {
        s.meta.device = j["meta"].value("device", "");
        s.meta.updatedAtMs = j["meta"].value("updatedAtMs", static_cast<int64_t>(0));
    }
    return s;
}

}

bool WebDavPayloadCodec::isEncryptedEnvelope(const std::string& rawText) {
    json j = json::parse(rawText, nullptr, false);
    return !j.is_discarded() && j.is_object() && j.value("encrypted", false);
}

std::string WebDavPayloadCodec::encodeSnapshot(const SyncSnapshotPayload& snapshot,
                                               const std::string& encryptionPassword,
                                               std::string* errorOut) {
    std::string plainJson = snapshotToJson(snapshot).dump();
    if (encryptionPassword.empty()) {
        return plainJson;
    }
    auto salt = AesCrypto::randomBytes(16);
    auto nonce = AesCrypto::randomBytes(12);
    std::vector<uint8_t> key;
    if (!AesCrypto::pbkdf2Sha256(encryptionPassword, salt, kPbkdf2Iterations, 32, key)) {
        if (errorOut) *errorOut = "PBKDF2 派生密钥失败";
        return "";
    }
    std::vector<uint8_t> plainBytes(plainJson.begin(), plainJson.end());
    std::vector<uint8_t> cipherWithTag;
    if (!AesCrypto::aes256GcmEncrypt(key, nonce, plainBytes, cipherWithTag)) {
        if (errorOut) *errorOut = "AES-256-GCM 加密失败";
        return "";
    }
    json env = {
        {"format", kFormat},
        {"version", kVersion},
        {"encrypted", true},
        {"kdf", "PBKDF2-SHA256"},
        {"iterations", kPbkdf2Iterations},
        {"cipher", "AES-256-GCM"},
        {"salt", AesCrypto::base64Encode(salt)},
        {"nonce", AesCrypto::base64Encode(nonce)},
        {"ciphertext", AesCrypto::base64Encode(cipherWithTag)}
    };
    return env.dump();
}

bool WebDavPayloadCodec::decodeSnapshot(const std::string& rawText,
                                        const std::string& encryptionPassword,
                                        SyncSnapshotPayload& out,
                                        std::string* errorOut) {
    json j = json::parse(rawText, nullptr, false);
    if (j.is_discarded() || !j.is_object()) {
        if (errorOut) *errorOut = "云端同步文件格式无效";
        return false;
    }
    if (!j.value("encrypted", false)) {
        out = snapshotFromJson(j);
        return true;
    }
    if (encryptionPassword.empty()) {
        if (errorOut) *errorOut = "云端文件已加密，请先填写加密密码";
        return false;
    }
    auto salt = AesCrypto::base64Decode(j.value("salt", ""));
    auto nonce = AesCrypto::base64Decode(j.value("nonce", ""));
    auto cipher = AesCrypto::base64Decode(j.value("ciphertext", ""));
    int iterations = j.value("iterations", kPbkdf2Iterations);
    std::vector<uint8_t> key;
    if (!AesCrypto::pbkdf2Sha256(encryptionPassword, salt, iterations, 32, key)) {
        if (errorOut) *errorOut = "密钥派生失败";
        return false;
    }
    std::vector<uint8_t> plainBytes;
    if (!AesCrypto::aes256GcmDecrypt(key, nonce, cipher, plainBytes)) {
        if (errorOut) *errorOut = "加密密码错误或密文已损坏";
        return false;
    }
    std::string plainText(reinterpret_cast<const char*>(plainBytes.data()), plainBytes.size());
    json inner = json::parse(plainText, nullptr, false);
    if (inner.is_discarded() || !inner.is_object()) {
        if (errorOut) *errorOut = "解密结果非有效 JSON";
        return false;
    }
    out = snapshotFromJson(inner);
    return true;
}

}
