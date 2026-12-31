#include "core/sync/WebDavPayloadCodec.hpp"

#include <algorithm>
#include <cctype>
#include <cstdio>
#include <ctime>

#include <nlohmann/json.hpp>

#include "core/crypto/AesCrypto.hpp"

using json = nlohmann::json;

namespace thl {

namespace {

std::string toLowerAscii(std::string s) {
    std::transform(s.begin(), s.end(), s.begin(), [](unsigned char c) {
        return static_cast<char>(std::tolower(c));
    });
    return s;
}

std::string formatIso8601Utc(int64_t ms) {
    if (ms <= 0) return "";
    std::time_t secs = static_cast<std::time_t>(ms / 1000);
    int millis = static_cast<int>(ms % 1000);
    std::tm utc{};
    gmtime_r(&secs, &utc);
    char buf[40];
    std::snprintf(buf, sizeof(buf), "%04d-%02d-%02dT%02d:%02d:%02d.%03dZ",
                  utc.tm_year + 1900, utc.tm_mon + 1, utc.tm_mday,
                  utc.tm_hour, utc.tm_min, utc.tm_sec, millis);
    return buf;
}

int64_t daysFromCivil(int y, unsigned m, unsigned d) {
    y -= m <= 2;
    const int era = (y >= 0 ? y : y - 399) / 400;
    const unsigned yoe = static_cast<unsigned>(y - era * 400);
    const unsigned doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1;
    const unsigned doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    return static_cast<int64_t>(era) * 146097 + static_cast<int64_t>(doe) - 719468;
}

int64_t parseTimestampMs(const json& v) {
    if (v.is_number_integer() || v.is_number_unsigned()) return v.get<int64_t>();
    if (v.is_number_float()) return static_cast<int64_t>(v.get<double>());
    if (!v.is_string()) return 0;
    std::string s = v.get<std::string>();
    int Y = 0, M = 0, D = 0, h = 0, m = 0, sec = 0;
    if (std::sscanf(s.c_str(), "%d-%d-%dT%d:%d:%d", &Y, &M, &D, &h, &m, &sec) == 6 &&
        M >= 1 && M <= 12 && D >= 1 && D <= 31) {
        int64_t days = daysFromCivil(Y, static_cast<unsigned>(M), static_cast<unsigned>(D));
        int64_t totalSecs = days * 86400 + h * 3600 + m * 60 + sec;
        return totalSecs * 1000;
    }
    return 0;
}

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
    json followsObj = json::object();
    for (const auto& id : s.follows) {
        if (!id.empty()) followsObj[id] = "watching";
    }
    json settingsObj = {
        {"source", s.settings.source},
        {"danmaku", s.settings.danmaku},
        {"speed", s.settings.speed},
        {"quality", s.settings.quality},
        {"autoAdvance", s.settings.autoAdvance},
        {"verticalEpisodeSwipe", s.settings.verticalEpisodeSwipe},
        {"quietEpisodeAdvance", s.settings.quietEpisodeAdvance},
        {"updatedAt", s.settings.updatedAt > 0 ? json(formatIso8601Utc(s.settings.updatedAt)) : json(0)}
    };
    return {
        {"format", s.format},
        {"version", s.version},
        {"encrypted", false},
        {"dramas", dArr},
        {"history", hArr},
        {"follows", followsObj},
        {"deletedFollows", s.deletedFollows},
        {"deletedHistory", s.deletedHistory},
        {"settings", settingsObj},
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
            if (item.contains("updatedAtMs")) h.updatedAtMs = parseTimestampMs(item["updatedAtMs"]);
            else if (item.contains("updatedAt")) h.updatedAtMs = parseTimestampMs(item["updatedAt"]);
            if (!h.dramaId.empty()) s.history.push_back(h);
        }
    }
    if (j.contains("follows")) {
        if (j["follows"].is_array()) {
            for (const auto& id : j["follows"]) {
                if (id.is_string()) s.follows.push_back(id.get<std::string>());
            }
        } else if (j["follows"].is_object()) {
            for (auto it = j["follows"].begin(); it != j["follows"].end(); ++it) {
                if (!it.key().empty()) s.follows.push_back(it.key());
            }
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
        if (st.contains("updatedAt")) s.settings.updatedAt = parseTimestampMs(st["updatedAt"]);
    }
    if (j.contains("meta") && j["meta"].is_object()) {
        s.meta.device = j["meta"].value("device", "");
        if (j["meta"].contains("updatedAtMs")) s.meta.updatedAtMs = parseTimestampMs(j["meta"]["updatedAtMs"]);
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
        {"kdf", "pbkdf2-sha256"},
        {"iterations", kPbkdf2Iterations},
        {"cipher", "aes-256-gcm"},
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
    std::string kdf = toLowerAscii(j.value("kdf", "pbkdf2-sha256"));
    std::string cipherName = toLowerAscii(j.value("cipher", "aes-256-gcm"));
    if (kdf != "pbkdf2-sha256" || cipherName != "aes-256-gcm") {
        if (errorOut) *errorOut = "不支持的云端加密算法格式";
        return false;
    }
    auto salt = AesCrypto::base64Decode(j.value("salt", ""));
    auto nonce = AesCrypto::base64Decode(j.value("nonce", ""));
    auto cipher = AesCrypto::base64Decode(j.value("ciphertext", ""));
    int iterations = j.value("iterations", kPbkdf2Iterations);
    if (salt.empty() || nonce.size() != 12 || cipher.size() <= 16 || iterations < 1000 || iterations > 1000000) {
        if (errorOut) *errorOut = "云端加密头参数无效";
        return false;
    }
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
