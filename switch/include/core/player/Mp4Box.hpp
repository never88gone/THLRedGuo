#pragma once

#include <cstdint>
#include <string>
#include <vector>

namespace thl {

struct Mp4Box {
    std::string type;
    size_t start = 0;
    size_t size = 0;
    size_t header = 8;
    size_t payload = 8;
    size_t end = 0;
};

class Mp4BoxParser {
public:
    static uint16_t readU16(const uint8_t* data, size_t offset);
    static uint32_t readU32(const uint8_t* data, size_t offset);
    static uint64_t readU64(const uint8_t* data, size_t offset);
    static std::string readFourCC(const uint8_t* data, size_t offset);
    static void writeFourCC(uint8_t* data, size_t offset, const char cc[4]);

    static std::vector<Mp4Box> parseBoxes(const uint8_t* data, size_t start, size_t end);
    static bool findBox(const uint8_t* data, const Mp4Box& parent, const std::string& type, Mp4Box& out);
};

}
