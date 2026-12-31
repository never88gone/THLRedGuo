#include "core/player/CencDecryptor.hpp"

#include <cstring>
#include <fstream>

#include "core/crypto/AesCrypto.hpp"
#include "core/http/HttpClient.hpp"
#include "core/log/RuntimeLogger.hpp"
#include "core/player/Mp4Box.hpp"
#include "core/storage/StoragePaths.hpp"

namespace thl {

namespace {

struct ChunkMapping {
    uint32_t firstChunk = 0;
    uint32_t samplesPerChunk = 0;
};

struct CencRegion {
    size_t offset = 0;
    size_t length = 0;
    uint8_t iv[16] = {0};
    uint64_t cipherOffset = 0;
};

void addBlockOffsetToIv(uint8_t outIv[16], const uint8_t baseIv[16], uint64_t blockOffset) {
    std::memcpy(outIv, baseIv, 16);
    uint64_t carry = blockOffset;
    for (int i = 15; i >= 0 && carry > 0; --i) {
        uint64_t sum = static_cast<uint64_t>(outIv[i]) + (carry & 0xFF);
        outIv[i] = static_cast<uint8_t>(sum & 0xFF);
        carry = (carry >> 8) + (sum >> 8);
    }
}

}

bool CencDecryptor::decryptInPlace(std::vector<uint8_t>& data, const std::string& keyHex) {
    if (keyHex.size() != 32 || data.empty()) return false;
    auto keyVec = AesCrypto::hexDecode(keyHex);
    if (keyVec.size() != 16) return false;
    uint8_t key[16];
    std::memcpy(key, keyVec.data(), 16);

    auto roots = Mp4BoxParser::parseBoxes(data.data(), 0, data.size());
    Mp4Box moov;
    bool hasMoov = false;
    for (const auto& b : roots) {
        if (b.type == "moov") {
            moov = b;
            hasMoov = true;
            break;
        }
    }
    if (!hasMoov) return false;

    auto moovBoxes = Mp4BoxParser::parseBoxes(data.data(), moov.payload, moov.end);
    std::vector<CencRegion> regions;

    for (const auto& track : moovBoxes) {
        if (track.type != "trak") continue;
        Mp4Box mdia, minf, stbl;
        if (!Mp4BoxParser::findBox(data.data(), track, "mdia", mdia)) continue;
        if (!Mp4BoxParser::findBox(data.data(), mdia, "minf", minf)) continue;
        if (!Mp4BoxParser::findBox(data.data(), minf, "stbl", stbl)) continue;

        auto stblBoxes = Mp4BoxParser::parseBoxes(data.data(), stbl.payload, stbl.end);
        Mp4Box stsd, stsz, stsc, offsetsBox, senc;
        bool hasStsd = false, hasStsz = false, hasStsc = false, hasOffsets = false, hasSenc = false;

        for (const auto& b : stblBoxes) {
            if (b.type == "stsd") { stsd = b; hasStsd = true; }
            else if (b.type == "stsz") { stsz = b; hasStsz = true; }
            else if (b.type == "stsc") { stsc = b; hasStsc = true; }
            else if (b.type == "stco" || b.type == "co64") { offsetsBox = b; hasOffsets = true; }
            else if (b.type == "senc") { senc = b; hasSenc = true; }
        }
        if (!hasStsd || stsd.payload + 8 > stsd.end) continue;

        auto descriptions = Mp4BoxParser::parseBoxes(data.data(), stsd.payload + 8, stsd.end);
        if (descriptions.empty()) continue;
        const auto& entry = descriptions[0];
        if (entry.type != "encv" && entry.type != "enca") continue;

        size_t extStart = entry.start + (entry.type == "encv" ? 86 : 36);
        if (extStart > entry.end) continue;
        auto extensions = Mp4BoxParser::parseBoxes(data.data(), extStart, entry.end);
        Mp4Box sinf;
        bool hasSinf = false;
        for (const auto& ex : extensions) {
            if (ex.type == "sinf") { sinf = ex; hasSinf = true; break; }
        }
        if (!hasSinf) continue;

        Mp4Box frma;
        if (!Mp4BoxParser::findBox(data.data(), sinf, "frma", frma) || frma.payload + 4 > frma.end) continue;

        uint8_t ivSize = 8;
        Mp4Box schi, tenc;
        if (Mp4BoxParser::findBox(data.data(), sinf, "schi", schi) &&
            Mp4BoxParser::findBox(data.data(), schi, "tenc", tenc) &&
            tenc.payload + 7 < tenc.end) {
            ivSize = data[tenc.payload + 7];
        }

        char origCodec[4];
        std::memcpy(origCodec, data.data() + frma.payload, 4);
        Mp4BoxParser::writeFourCC(data.data(), entry.start + 4, origCodec);
        Mp4BoxParser::writeFourCC(data.data(), sinf.start + 4, "free");

        if (!hasStsz || !hasStsc || !hasOffsets || !hasSenc) continue;

        uint32_t uniform = Mp4BoxParser::readU32(data.data(), stsz.payload + 4);
        uint32_t sampleCount = Mp4BoxParser::readU32(data.data(), stsz.payload + 8);
        std::vector<uint32_t> sampleSizes;
        sampleSizes.reserve(sampleCount);
        for (uint32_t i = 0; i < sampleCount; ++i) {
            uint32_t sz = uniform > 0 ? uniform : Mp4BoxParser::readU32(data.data(), stsz.payload + 12 + i * 4);
            sampleSizes.push_back(sz);
        }

        uint32_t mappingCount = Mp4BoxParser::readU32(data.data(), stsc.payload + 4);
        std::vector<ChunkMapping> mappings;
        mappings.reserve(mappingCount);
        for (uint32_t i = 0; i < mappingCount; ++i) {
            size_t p = stsc.payload + 8 + i * 12;
            if (p + 8 > stsc.end) break;
            mappings.push_back({Mp4BoxParser::readU32(data.data(), p), Mp4BoxParser::readU32(data.data(), p + 4)});
        }
        if (mappings.empty()) continue;

        bool is64 = (offsetsBox.type == "co64");
        size_t width = is64 ? 8 : 4;
        uint32_t chunks = Mp4BoxParser::readU32(data.data(), offsetsBox.payload + 4);
        std::vector<size_t> sampleOffsets;
        sampleOffsets.reserve(sampleCount);
        size_t mapIdx = 0;
        for (uint32_t chunk = 1; chunk <= chunks; ++chunk) {
            while (mapIdx + 1 < mappings.size() && mappings[mapIdx + 1].firstChunk <= chunk) {
                ++mapIdx;
            }
            size_t p = offsetsBox.payload + 8 + (chunk - 1) * width;
            if (p + width > offsetsBox.end) break;
            size_t offset = is64 ? static_cast<size_t>(Mp4BoxParser::readU64(data.data(), p))
                                 : static_cast<size_t>(Mp4BoxParser::readU32(data.data(), p));
            for (uint32_t s = 0; s < mappings[mapIdx].samplesPerChunk; ++s) {
                if (sampleOffsets.size() >= sampleCount) break;
                sampleOffsets.push_back(offset);
                offset += sampleSizes[sampleOffsets.size() - 1];
            }
        }

        uint32_t sencFlags = Mp4BoxParser::readU32(data.data(), senc.payload) & 0x00FFFFFF;
        size_t cursor = senc.payload + 4;
        if (sencFlags & 1) cursor += 20;
        if (cursor + 4 > senc.end) continue;
        cursor += 4;

        for (uint32_t s = 0; s < sampleOffsets.size(); ++s) {
            if (cursor + ivSize > senc.end) break;
            CencRegion base;
            for (uint8_t b = 0; b < ivSize && b < 16; ++b) {
                base.iv[b] = data[cursor + b];
            }
            cursor += ivSize;

            if ((sencFlags & 2) == 0) {
                base.offset = sampleOffsets[s];
                base.length = sampleSizes[s];
                base.cipherOffset = 0;
                if (base.offset + base.length <= data.size()) {
                    regions.push_back(base);
                }
                continue;
            }

            if (cursor + 2 > senc.end) break;
            uint16_t subsamples = Mp4BoxParser::readU16(data.data(), cursor);
            cursor += 2;
            size_t total = 0;
            uint64_t cipher = 0;
            for (uint16_t sub = 0; sub < subsamples; ++sub) {
                if (cursor + 6 > senc.end) break;
                uint16_t clearLen = Mp4BoxParser::readU16(data.data(), cursor);
                uint32_t encLen = Mp4BoxParser::readU32(data.data(), cursor + 2);
                cursor += 6;
                total += clearLen;
                if (encLen > 0) {
                    CencRegion r = base;
                    r.offset = sampleOffsets[s] + total;
                    r.length = encLen;
                    r.cipherOffset = cipher;
                    if (r.offset + r.length <= data.size()) {
                        regions.push_back(r);
                    }
                    total += encLen;
                    cipher += encLen;
                }
            }
        }

        for (const auto& b : stblBoxes) {
            if (b.type == "senc" || b.type == "saio" || b.type == "saiz") {
                Mp4BoxParser::writeFourCC(data.data(), b.start + 4, "free");
            }
        }
    }

    if (regions.empty()) return false;
    int64_t t0 = RuntimeLogger::nowMs();
    for (const auto& r : regions) {
        uint8_t ctr[16];
        uint64_t blockOff = r.cipherOffset / 16;
        uint64_t byteOff = r.cipherOffset % 16;
        addBlockOffsetToIv(ctr, r.iv, blockOff);
        if (byteOff == 0) {
            if (!AesCrypto::aes128CtrCrypt(key, ctr, data.data() + r.offset, r.length)) {
                return false;
            }
        } else {
            std::vector<uint8_t> tmp(byteOff + r.length, 0);
            std::memcpy(tmp.data() + byteOff, data.data() + r.offset, r.length);
            if (!AesCrypto::aes128CtrCrypt(key, ctr, tmp.data(), tmp.size())) {
                return false;
            }
            std::memcpy(data.data() + r.offset, tmp.data() + byteOff, r.length);
        }
    }
    RuntimeLogger::instance().info("CencDecryptor", "CENC 解密完成 regions=" + std::to_string(regions.size()) +
                                   " cost=" + std::to_string(RuntimeLogger::nowMs() - t0) + "ms");
    return true;
}

bool CencDecryptor::decryptFileInPlace(const std::string& filePath, const std::string& keyHex) {
    std::ifstream ifs(filePath, std::ios::binary | std::ios::ate);
    if (!ifs.is_open()) return false;
    std::streamsize size = ifs.tellg();
    if (size <= 0) return false;
    ifs.seekg(0, std::ios::beg);
    std::vector<uint8_t> data(static_cast<size_t>(size));
    if (!ifs.read(reinterpret_cast<char*>(data.data()), size)) return false;
    ifs.close();
    if (!decryptInPlace(data, keyHex)) return false;
    std::ofstream ofs(filePath, std::ios::binary | std::ios::trunc);
    if (!ofs.is_open()) return false;
    ofs.write(reinterpret_cast<const char*>(data.data()), static_cast<std::streamsize>(data.size()));
    return ofs.good();
}

std::string CencDecryptor::fetchAndDecryptToCache(const std::string& url,
                                                  const std::map<std::string, std::string>& headers,
                                                  const std::string& keyHex,
                                                  const std::string& cacheKey,
                                                  std::atomic<bool>* cancelFlag,
                                                  std::string* errorOut) {
    std::string dir = StoragePaths::instance().cacheDir() + "/video";
    StoragePaths::ensureDirectory(dir);
    std::string hash = AesCrypto::sha256Hex(cacheKey.empty() ? url : cacheKey);
    std::string finalPath = dir + "/" + hash + ".mp4";
    if (StoragePaths::fileExists(finalPath)) {
        return finalPath;
    }
    std::string tmpPath = finalPath + ".part";
    std::string err;
    if (!HttpClient::instance().downloadToFile(url, headers, tmpPath, 0, cancelFlag, nullptr, &err)) {
        std::remove(tmpPath.c_str());
        if (errorOut) *errorOut = err;
        return "";
    }
    if (keyHex.size() == 32) {
        if (!decryptFileInPlace(tmpPath, keyHex)) {
            std::remove(tmpPath.c_str());
            if (errorOut) *errorOut = "CENC decrypt failed";
            return "";
        }
    }
    std::rename(tmpPath.c_str(), finalPath.c_str());
    return finalPath;
}

}
