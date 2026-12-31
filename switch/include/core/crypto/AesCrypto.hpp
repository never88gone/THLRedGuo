#pragma once

#include <cstdint>
#include <string>
#include <vector>

namespace thl {

class AesCrypto {
public:
    static std::string base64Encode(const std::vector<uint8_t>& data);
    static std::string base64Encode(const uint8_t* data, size_t len);
    static std::string base64UrlEncodeNoPad(const std::vector<uint8_t>& data);
    static std::vector<uint8_t> base64Decode(const std::string& input);

    static std::string hexEncode(const std::vector<uint8_t>& data);
    static std::vector<uint8_t> hexDecode(const std::string& hex);

    static std::vector<uint8_t> randomBytes(size_t len);
    static std::string sha256Hex(const std::string& input);
    static std::string sha256Hex(const uint8_t* data, size_t len);

    static bool aes128CtrCrypt(const uint8_t key[16],
                               uint8_t nonceCounter[16],
                               uint8_t* data,
                               size_t len);

    static bool aes128CbcDecryptPkcs7(const std::vector<uint8_t>& key,
                                      const std::vector<uint8_t>& iv,
                                      const std::vector<uint8_t>& cipher,
                                      std::vector<uint8_t>& plainOut);

    static bool pbkdf2Sha256(const std::string& password,
                             const std::vector<uint8_t>& salt,
                             int iterations,
                             size_t keyLen,
                             std::vector<uint8_t>& keyOut);

    static bool hkdfSha256(const std::vector<uint8_t>& ikm,
                           const std::vector<uint8_t>& salt,
                           const std::vector<uint8_t>& info,
                           size_t outLen,
                           std::vector<uint8_t>& keyOut);

    static bool aes256GcmEncrypt(const std::vector<uint8_t>& key,
                                 const std::vector<uint8_t>& nonce,
                                 const std::vector<uint8_t>& plain,
                                 std::vector<uint8_t>& cipherWithTagOut);

    static bool aes256GcmEncryptAad(const std::vector<uint8_t>& key,
                                    const std::vector<uint8_t>& nonce,
                                    const std::vector<uint8_t>& aad,
                                    const std::vector<uint8_t>& plain,
                                    std::vector<uint8_t>& cipherOut,
                                    std::vector<uint8_t>& tagOut);

    static bool aes256GcmDecrypt(const std::vector<uint8_t>& key,
                                 const std::vector<uint8_t>& nonce,
                                 const std::vector<uint8_t>& cipherWithTag,
                                 std::vector<uint8_t>& plainOut);

    static bool aes256GcmDecryptAad(const std::vector<uint8_t>& key,
                                    const std::vector<uint8_t>& nonce,
                                    const std::vector<uint8_t>& aad,
                                    const std::vector<uint8_t>& cipher,
                                    const std::vector<uint8_t>& tag,
                                    std::vector<uint8_t>& plainOut);

    static std::string detectImageMime(const std::vector<uint8_t>& bytes);
};

}
