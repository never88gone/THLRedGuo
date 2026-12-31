#include "core/player/Mp4Box.hpp"

#include <cstring>

namespace thl {

uint16_t Mp4BoxParser::readU16(const uint8_t* data, size_t offset) {
    return static_cast<uint16_t>((static_cast<uint16_t>(data[offset]) << 8) | data[offset + 1]);
}

uint32_t Mp4BoxParser::readU32(const uint8_t* data, size_t offset) {
    return (static_cast<uint32_t>(data[offset]) << 24) |
           (static_cast<uint32_t>(data[offset + 1]) << 16) |
           (static_cast<uint32_t>(data[offset + 2]) << 8) |
           static_cast<uint32_t>(data[offset + 3]);
}

uint64_t Mp4BoxParser::readU64(const uint8_t* data, size_t offset) {
    return (static_cast<uint64_t>(readU32(data, offset)) << 32) |
           static_cast<uint64_t>(readU32(data, offset + 4));
}

std::string Mp4BoxParser::readFourCC(const uint8_t* data, size_t offset) {
    return std::string(reinterpret_cast<const char*>(data + offset), 4);
}

void Mp4BoxParser::writeFourCC(uint8_t* data, size_t offset, const char cc[4]) {
    std::memcpy(data + offset, cc, 4);
}

std::vector<Mp4Box> Mp4BoxParser::parseBoxes(const uint8_t* data, size_t start, size_t end) {
    std::vector<Mp4Box> result;
    size_t cursor = start;
    while (cursor + 8 <= end) {
        uint32_t rawSize = readU32(data, cursor);
        size_t header = (rawSize == 1) ? 16 : 8;
        if (cursor + header > end) break;
        uint64_t size = rawSize == 1 ? readU64(data, cursor + 8)
                      : rawSize == 0 ? static_cast<uint64_t>(end - cursor)
                                     : static_cast<uint64_t>(rawSize);
        if (size < header || cursor + size > end) break;
        Mp4Box box;
        box.type = readFourCC(data, cursor + 4);
        box.start = cursor;
        box.size = static_cast<size_t>(size);
        box.header = header;
        box.payload = cursor + header;
        box.end = cursor + static_cast<size_t>(size);
        result.push_back(box);
        cursor = box.end;
    }
    return result;
}

bool Mp4BoxParser::findBox(const uint8_t* data, const Mp4Box& parent, const std::string& type, Mp4Box& out) {
    auto boxes = parseBoxes(data, parent.payload, parent.end);
    for (const auto& b : boxes) {
        if (b.type == type) {
            out = b;
            return true;
        }
    }
    return false;
}

}
