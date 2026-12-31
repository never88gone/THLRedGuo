#pragma once

#include <cstdint>
#include <optional>
#include <string>
#include <vector>

#include "core/crypto/AesCrypto.hpp"

namespace thl {

struct NativeHongguoSigningConfig {
    std::string id;
    std::string material;
};

namespace HongguoNativeSigningConfig {

inline const std::vector<std::string>& trustedSourceSHA256s() {
    static const std::vector<std::string> kHashes = {};
    return kHashes;
}

inline std::optional<NativeHongguoSigningConfig> current() {
    static const std::vector<uint8_t> kMask = {};
    static const std::vector<uint8_t> kMaskedId = {};
    static const std::vector<uint8_t> kMaskedMaterial = {};
    if (kMask.empty() || kMaskedId.empty() || kMaskedMaterial.empty()) {
        return std::nullopt;
    }
    std::vector<uint8_t> idBytes(kMaskedId.size());
    for (size_t i = 0; i < kMaskedId.size(); ++i) {
        idBytes[i] = static_cast<uint8_t>(kMaskedId[i] ^ kMask[i % kMask.size()]);
    }
    std::vector<uint8_t> matBytes(kMaskedMaterial.size());
    for (size_t i = 0; i < kMaskedMaterial.size(); ++i) {
        matBytes[i] = static_cast<uint8_t>(kMaskedMaterial[i] ^ kMask[i % kMask.size()]);
    }
    return NativeHongguoSigningConfig{
        AesCrypto::base64Encode(idBytes),
        AesCrypto::base64Encode(matBytes)
    };
}

}

}
