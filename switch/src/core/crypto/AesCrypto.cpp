#include "core/crypto/AesCrypto.hpp"

#include <cstring>
#include <random>

#ifdef THL_HAVE_MBEDTLS
#include <mbedtls/aes.h>
#include <mbedtls/ctr_drbg.h>
#include <mbedtls/entropy.h>
#include <mbedtls/gcm.h>
#include <mbedtls/md.h>
#include <mbedtls/pkcs5.h>
#include <mbedtls/sha256.h>
#endif

namespace thl {

namespace {

const char kB64Chars[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

int b64Index(char c) {
    if (c >= 'A' && c <= 'Z') return c - 'A';
    if (c >= 'a' && c <= 'z') return c - 'a' + 26;
    if (c >= '0' && c <= '9') return c - '0' + 52;
    if (c == '+' || c == '-') return 62;
    if (c == '/' || c == '_') return 63;
    return -1;
}

int hexVal(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

}

std::string AesCrypto::base64Encode(const std::vector<uint8_t>& data) {
    return base64Encode(data.data(), data.size());
}

std::string AesCrypto::base64Encode(const uint8_t* data, size_t len) {
    if (!data || len == 0) return "";
    std::string out;
    out.reserve(((len + 2) / 3) * 4);
    for (size_t i = 0; i < len; i += 3) {
        uint32_t b0 = data[i];
        bool has1 = (i + 1) < len;
        bool has2 = (i + 2) < len;
        uint32_t b1 = has1 ? data[i + 1] : 0;
        uint32_t b2 = has2 ? data[i + 2] : 0;
        uint32_t triple = (b0 << 16) | (b1 << 8) | b2;
        out.push_back(kB64Chars[(triple >> 18) & 63]);
        out.push_back(kB64Chars[(triple >> 12) & 63]);
        out.push_back(has1 ? kB64Chars[(triple >> 6) & 63] : '=');
        out.push_back(has2 ? kB64Chars[triple & 63] : '=');
    }
    return out;
}

std::string AesCrypto::base64UrlEncodeNoPad(const std::vector<uint8_t>& data) {
    std::string b64 = base64Encode(data);
    for (char& c : b64) {
        if (c == '+') c = '-';
        else if (c == '/') c = '_';
    }
    while (!b64.empty() && b64.back() == '=') b64.pop_back();
    return b64;
}

std::vector<uint8_t> AesCrypto::base64Decode(const std::string& input) {
    std::string clean;
    clean.reserve(input.size());
    for (char c : input) {
        if (c == ' ' || c == '\t' || c == '\r' || c == '\n') continue;
        if (c == '-') clean.push_back('+');
        else if (c == '_') clean.push_back('/');
        else clean.push_back(c);
    }
    while (clean.size() % 4 != 0) clean.push_back('=');
    std::vector<uint8_t> out;
    out.reserve((clean.size() / 4) * 3);
    for (size_t i = 0; i < clean.size(); i += 4) {
        int c0 = b64Index(clean[i]);
        int c1 = b64Index(clean[i + 1]);
        int c2 = clean[i + 2] == '=' ? 0 : b64Index(clean[i + 2]);
        int c3 = clean[i + 3] == '=' ? 0 : b64Index(clean[i + 3]);
        if (c0 < 0 || c1 < 0) break;
        uint32_t triple = (static_cast<uint32_t>(c0) << 18) |
                          (static_cast<uint32_t>(c1) << 12) |
                          (static_cast<uint32_t>(c2) << 6) |
                          static_cast<uint32_t>(c3);
        out.push_back(static_cast<uint8_t>((triple >> 16) & 0xFF));
        if (clean[i + 2] != '=') out.push_back(static_cast<uint8_t>((triple >> 8) & 0xFF));
        if (clean[i + 3] != '=') out.push_back(static_cast<uint8_t>(triple & 0xFF));
    }
    return out;
}

std::string AesCrypto::hexEncode(const std::vector<uint8_t>& data) {
    static const char kHex[] = "0123456789abcdef";
    std::string out;
    out.reserve(data.size() * 2);
    for (uint8_t b : data) {
        out.push_back(kHex[(b >> 4) & 0xF]);
        out.push_back(kHex[b & 0xF]);
    }
    return out;
}

std::vector<uint8_t> AesCrypto::hexDecode(const std::string& hex) {
    std::vector<uint8_t> out;
    out.reserve(hex.size() / 2);
    for (size_t i = 0; i + 1 < hex.size(); i += 2) {
        int hi = hexVal(hex[i]);
        int lo = hexVal(hex[i + 1]);
        if (hi < 0 || lo < 0) return {};
        out.push_back(static_cast<uint8_t>((hi << 4) | lo));
    }
    return out;
}

std::vector<uint8_t> AesCrypto::randomBytes(size_t len) {
    std::vector<uint8_t> out(len);
    std::random_device rd;
    for (size_t i = 0; i < len; ++i) {
        out[i] = static_cast<uint8_t>(rd() & 0xFF);
    }
    return out;
}

std::string AesCrypto::sha256Hex(const std::string& input) {
    return sha256Hex(reinterpret_cast<const uint8_t*>(input.data()), input.size());
}

std::string AesCrypto::sha256Hex(const uint8_t* data, size_t len) {
#ifdef THL_HAVE_MBEDTLS
    std::vector<uint8_t> digest(32, 0);
    mbedtls_sha256_context ctx;
    mbedtls_sha256_init(&ctx);
#if defined(MBEDTLS_VERSION_NUMBER) && MBEDTLS_VERSION_NUMBER >= 0x03000000
    mbedtls_sha256_starts(&ctx, 0);
    mbedtls_sha256_update(&ctx, data, len);
    mbedtls_sha256_finish(&ctx, digest.data());
#else
    mbedtls_sha256_starts_ret(&ctx, 0);
    mbedtls_sha256_update_ret(&ctx, data, len);
    mbedtls_sha256_finish_ret(&ctx, digest.data());
#endif
    mbedtls_sha256_free(&ctx);
    return hexEncode(digest);
#else
    uint64_t h = 14695981039346656037ULL;
    for (size_t i = 0; i < len; ++i) {
        h ^= data[i];
        h *= 1099511628211ULL;
    }
    std::vector<uint8_t> out(8);
    for (int i = 7; i >= 0; --i) out[7 - i] = static_cast<uint8_t>((h >> (i * 8)) & 0xFF);
    return hexEncode(out);
#endif
}

bool AesCrypto::aes128CtrCrypt(const uint8_t key[16],
                               uint8_t nonceCounter[16],
                               uint8_t* data,
                               size_t len) {
#ifdef THL_HAVE_MBEDTLS
    mbedtls_aes_context ctx;
    mbedtls_aes_init(&ctx);
    if (mbedtls_aes_setkey_enc(&ctx, key, 128) != 0) {
        mbedtls_aes_free(&ctx);
        return false;
    }
    size_t ncOff = 0;
    uint8_t streamBlock[16] = {0};
    int rc = mbedtls_aes_crypt_ctr(&ctx, len, &ncOff, nonceCounter, streamBlock, data, data);
    mbedtls_aes_free(&ctx);
    return rc == 0;
#else
    (void)key;
    (void)nonceCounter;
    (void)data;
    (void)len;
    return false;
#endif
}

bool AesCrypto::aes128CbcDecryptPkcs7(const std::vector<uint8_t>& key,
                                      const std::vector<uint8_t>& iv,
                                      const std::vector<uint8_t>& cipher,
                                      std::vector<uint8_t>& plainOut) {
#ifdef THL_HAVE_MBEDTLS
    if (key.size() != 16 || iv.size() != 16 || cipher.empty() || cipher.size() % 16 != 0) {
        return false;
    }
    plainOut.assign(cipher.size(), 0);
    uint8_t ivBuf[16];
    std::memcpy(ivBuf, iv.data(), 16);
    mbedtls_aes_context ctx;
    mbedtls_aes_init(&ctx);
    if (mbedtls_aes_setkey_dec(&ctx, key.data(), 128) != 0) {
        mbedtls_aes_free(&ctx);
        return false;
    }
    int rc = mbedtls_aes_crypt_cbc(&ctx, MBEDTLS_AES_DECRYPT, cipher.size(), ivBuf, cipher.data(), plainOut.data());
    mbedtls_aes_free(&ctx);
    if (rc != 0) return false;
    uint8_t pad = plainOut.back();
    if (pad == 0 || pad > 16 || pad > plainOut.size()) return false;
    for (size_t i = 0; i < pad; ++i) {
        if (plainOut[plainOut.size() - 1 - i] != pad) return false;
    }
    plainOut.resize(plainOut.size() - pad);
    return true;
#else
    (void)key;
    (void)iv;
    (void)cipher;
    (void)plainOut;
    return false;
#endif
}

bool AesCrypto::pbkdf2Sha256(const std::string& password,
                             const std::vector<uint8_t>& salt,
                             int iterations,
                             size_t keyLen,
                             std::vector<uint8_t>& keyOut) {
#ifdef THL_HAVE_MBEDTLS
    keyOut.assign(keyLen, 0);
    const mbedtls_md_info_t* mdInfo = mbedtls_md_info_from_type(MBEDTLS_MD_SHA256);
    if (!mdInfo) return false;
#if defined(MBEDTLS_VERSION_NUMBER) && MBEDTLS_VERSION_NUMBER >= 0x03020000
    int rc = mbedtls_pkcs5_pbkdf2_hmac_ext(MBEDTLS_MD_SHA256,
                                           reinterpret_cast<const uint8_t*>(password.data()),
                                           password.size(),
                                           salt.data(),
                                           salt.size(),
                                           static_cast<unsigned int>(iterations),
                                           static_cast<uint32_t>(keyLen),
                                           keyOut.data());
#else
    mbedtls_md_context_t mdCtx;
    mbedtls_md_init(&mdCtx);
    int rc = mbedtls_md_setup(&mdCtx, mdInfo, 1);
    if (rc == 0) {
        rc = mbedtls_pkcs5_pbkdf2_hmac(&mdCtx,
                                       reinterpret_cast<const uint8_t*>(password.data()),
                                       password.size(),
                                       salt.data(),
                                       salt.size(),
                                       static_cast<unsigned int>(iterations),
                                       static_cast<uint32_t>(keyLen),
                                       keyOut.data());
    }
    mbedtls_md_free(&mdCtx);
#endif
    return rc == 0;
#else
    (void)password;
    (void)salt;
    (void)iterations;
    (void)keyLen;
    (void)keyOut;
    return false;
#endif
}

bool AesCrypto::hkdfSha256(const std::vector<uint8_t>& ikm,
                           const std::vector<uint8_t>& salt,
                           const std::vector<uint8_t>& info,
                           size_t outLen,
                           std::vector<uint8_t>& keyOut) {
#ifdef THL_HAVE_MBEDTLS
    if (outLen == 0 || outLen > 255 * 32) return false;
    const mbedtls_md_info_t* md = mbedtls_md_info_from_type(MBEDTLS_MD_SHA256);
    if (!md) return false;
    uint8_t zeroSalt[32] = {0};
    const uint8_t* sPtr = salt.empty() ? zeroSalt : salt.data();
    size_t sLen = salt.empty() ? sizeof(zeroSalt) : salt.size();
    uint8_t prk[32] = {0};
    if (mbedtls_md_hmac(md, sPtr, sLen, ikm.data(), ikm.size(), prk) != 0) {
        return false;
    }
    keyOut.clear();
    keyOut.reserve(outLen);
    std::vector<uint8_t> prev;
    uint8_t counter = 1;
    while (keyOut.size() < outLen) {
        mbedtls_md_context_t ctx;
        mbedtls_md_init(&ctx);
        int rc = mbedtls_md_setup(&ctx, md, 1);
        if (rc == 0) rc = mbedtls_md_hmac_starts(&ctx, prk, sizeof(prk));
        if (rc == 0 && !prev.empty()) rc = mbedtls_md_hmac_update(&ctx, prev.data(), prev.size());
        if (rc == 0 && !info.empty()) rc = mbedtls_md_hmac_update(&ctx, info.data(), info.size());
        if (rc == 0) rc = mbedtls_md_hmac_update(&ctx, &counter, 1);
        uint8_t t[32] = {0};
        if (rc == 0) rc = mbedtls_md_hmac_finish(&ctx, t);
        mbedtls_md_free(&ctx);
        if (rc != 0) return false;
        prev.assign(t, t + 32);
        size_t take = std::min<size_t>(32, outLen - keyOut.size());
        keyOut.insert(keyOut.end(), t, t + take);
        ++counter;
    }
    return true;
#else
    (void)ikm; (void)salt; (void)info; (void)outLen; (void)keyOut;
    return false;
#endif
}

bool AesCrypto::aes256GcmEncryptAad(const std::vector<uint8_t>& key,
                                    const std::vector<uint8_t>& nonce,
                                    const std::vector<uint8_t>& aad,
                                    const std::vector<uint8_t>& plain,
                                    std::vector<uint8_t>& cipherOut,
                                    std::vector<uint8_t>& tagOut) {
#ifdef THL_HAVE_MBEDTLS
    if (key.size() != 32 || nonce.size() != 12) return false;
    mbedtls_gcm_context ctx;
    mbedtls_gcm_init(&ctx);
    if (mbedtls_gcm_setkey(&ctx, MBEDTLS_CIPHER_ID_AES, key.data(), 256) != 0) {
        mbedtls_gcm_free(&ctx);
        return false;
    }
    cipherOut.assign(plain.size(), 0);
    tagOut.assign(16, 0);
    int rc = mbedtls_gcm_crypt_and_tag(&ctx,
                                       MBEDTLS_GCM_ENCRYPT,
                                       plain.size(),
                                       nonce.data(),
                                       nonce.size(),
                                       aad.empty() ? nullptr : aad.data(),
                                       aad.size(),
                                       plain.empty() ? nullptr : plain.data(),
                                       cipherOut.empty() ? nullptr : cipherOut.data(),
                                       16,
                                       tagOut.data());
    mbedtls_gcm_free(&ctx);
    return rc == 0;
#else
    (void)key; (void)nonce; (void)aad; (void)plain; (void)cipherOut; (void)tagOut;
    return false;
#endif
}

bool AesCrypto::aes256GcmDecryptAad(const std::vector<uint8_t>& key,
                                    const std::vector<uint8_t>& nonce,
                                    const std::vector<uint8_t>& aad,
                                    const std::vector<uint8_t>& cipher,
                                    const std::vector<uint8_t>& tag,
                                    std::vector<uint8_t>& plainOut) {
#ifdef THL_HAVE_MBEDTLS
    if (key.size() != 32 || nonce.size() != 12 || tag.size() != 16) return false;
    mbedtls_gcm_context ctx;
    mbedtls_gcm_init(&ctx);
    if (mbedtls_gcm_setkey(&ctx, MBEDTLS_CIPHER_ID_AES, key.data(), 256) != 0) {
        mbedtls_gcm_free(&ctx);
        return false;
    }
    plainOut.assign(cipher.size(), 0);
    int rc = mbedtls_gcm_auth_decrypt(&ctx,
                                      cipher.size(),
                                      nonce.data(),
                                      nonce.size(),
                                      aad.empty() ? nullptr : aad.data(),
                                      aad.size(),
                                      tag.data(),
                                      16,
                                      cipher.empty() ? nullptr : cipher.data(),
                                      plainOut.empty() ? nullptr : plainOut.data());
    mbedtls_gcm_free(&ctx);
    return rc == 0;
#else
    (void)key; (void)nonce; (void)aad; (void)cipher; (void)tag; (void)plainOut;
    return false;
#endif
}

bool AesCrypto::aes256GcmEncrypt(const std::vector<uint8_t>& key,
                                 const std::vector<uint8_t>& nonce,
                                 const std::vector<uint8_t>& plain,
                                 std::vector<uint8_t>& cipherWithTagOut) {
#ifdef THL_HAVE_MBEDTLS
    if (key.size() != 32 || nonce.size() != 12) return false;
    mbedtls_gcm_context ctx;
    mbedtls_gcm_init(&ctx);
    if (mbedtls_gcm_setkey(&ctx, MBEDTLS_CIPHER_ID_AES, key.data(), 256) != 0) {
        mbedtls_gcm_free(&ctx);
        return false;
    }
    cipherWithTagOut.assign(plain.size() + 16, 0);
    uint8_t tag[16] = {0};
    int rc = mbedtls_gcm_crypt_and_tag(&ctx,
                                       MBEDTLS_GCM_ENCRYPT,
                                       plain.size(),
                                       nonce.data(),
                                       nonce.size(),
                                       nullptr,
                                       0,
                                       plain.data(),
                                       cipherWithTagOut.data(),
                                       16,
                                       tag);
    mbedtls_gcm_free(&ctx);
    if (rc != 0) return false;
    std::memcpy(cipherWithTagOut.data() + plain.size(), tag, 16);
    return true;
#else
    (void)key;
    (void)nonce;
    (void)plain;
    (void)cipherWithTagOut;
    return false;
#endif
}

bool AesCrypto::aes256GcmDecrypt(const std::vector<uint8_t>& key,
                                 const std::vector<uint8_t>& nonce,
                                 const std::vector<uint8_t>& cipherWithTag,
                                 std::vector<uint8_t>& plainOut) {
#ifdef THL_HAVE_MBEDTLS
    if (key.size() != 32 || nonce.size() != 12 || cipherWithTag.size() < 16) return false;
    size_t cipherLen = cipherWithTag.size() - 16;
    const uint8_t* tag = cipherWithTag.data() + cipherLen;
    plainOut.assign(cipherLen, 0);
    mbedtls_gcm_context ctx;
    mbedtls_gcm_init(&ctx);
    if (mbedtls_gcm_setkey(&ctx, MBEDTLS_CIPHER_ID_AES, key.data(), 256) != 0) {
        mbedtls_gcm_free(&ctx);
        return false;
    }
    int rc = mbedtls_gcm_auth_decrypt(&ctx,
                                      cipherLen,
                                      nonce.data(),
                                      nonce.size(),
                                      nullptr,
                                      0,
                                      tag,
                                      16,
                                      cipherWithTag.data(),
                                      plainOut.data());
    mbedtls_gcm_free(&ctx);
    return rc == 0;
#else
    (void)key;
    (void)nonce;
    (void)cipherWithTag;
    (void)plainOut;
    return false;
#endif
}

std::string AesCrypto::detectImageMime(const std::vector<uint8_t>& bytes) {
    if (bytes.size() < 3) return "";
    if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) return "image/jpeg";
    if (bytes.size() >= 8 && bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47) return "image/png";
    if (bytes.size() >= 4 && bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x38) return "image/gif";
    if (bytes.size() >= 12 && bytes[0] == 0x52 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x46 &&
        bytes[8] == 0x57 && bytes[9] == 0x45 && bytes[10] == 0x42 && bytes[11] == 0x50) return "image/webp";
    if (bytes[0] == 0x42 && bytes[1] == 0x4D) return "image/bmp";
    return "";
}

}
