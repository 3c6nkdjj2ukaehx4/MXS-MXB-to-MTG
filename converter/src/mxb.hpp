// Reader for the plain (unpacked) MX Bikes track files. See docs/FORMATS.md.
#pragma once

#include "common.hpp"

struct Mask {
    uint32_t id = 0;
    float thickness = 0;
    int width = 0, height = 0;
    std::vector<uint8_t> data; // row 0 = south edge (z = 0)

    bool covers(double u, double v) const // u = x / size_x, v = z / size_z
    {
        if (data.empty()) return false;
        int x = std::clamp(static_cast<int>(u * width), 0, width - 1);
        int y = std::clamp(static_cast<int>(v * height), 0, height - 1);
        return data[static_cast<size_t>(y) * width + x] > 127;
    }
};

struct Terrain {
    int samplesX = 0, samplesZ = 0;
    float sizeX = 0, heightScale = 0, sizeZ = 0; // metres
    Height16 heights;                            // row 0 = north edge, height = v / 65535 * heightScale
    std::vector<Mask> materials, surfaces;
    std::vector<Centerline> centerlines;         // [0] race line, [1] start straight
};

class Reader {
public:
    explicit Reader(const std::vector<uint8_t>& data) : data_(data) {}
    size_t pos = 0;

    bool has(size_t n) const { return pos <= data_.size() && n <= data_.size() - pos; }
    template <class T> T get()
    {
        if (!has(sizeof(T))) fail("unexpected end of .trh");
        T value;
        std::memcpy(&value, data_.data() + pos, sizeof(T));
        pos += sizeof(T);
        return value;
    }
    void get(void* out, size_t n)
    {
        if (!has(n)) fail("unexpected end of .trh");
        std::memcpy(out, data_.data() + pos, n);
        pos += n;
    }

private:
    const std::vector<uint8_t>& data_;
};

inline Mask readMask(Reader& r, uint32_t id, float thickness)
{
    Mask m;
    m.id = id;
    m.thickness = thickness;
    m.width = static_cast<int>(r.get<uint32_t>());
    m.height = static_cast<int>(r.get<uint32_t>());
    if (m.width < 0 || m.height < 0 || m.width > 16384 || m.height > 16384) fail("bad mask size in .trh");
    m.data.resize(static_cast<size_t>(m.width) * m.height);
    r.get(m.data.data(), m.data.size());
    return m;
}

// A centerline is stored as a segment count followed by 60-byte records:
// type, length, radius, angle, height, start distance, then a 3x3 pose matrix.
inline bool readCenterline(const std::vector<uint8_t>& data, size_t at, Centerline& out, size_t& end)
{
    Reader r(data);
    r.pos = at;
    if (!r.has(4)) return false;
    uint32_t count = r.get<uint32_t>();
    if (count < 2 || count > 20000 || !r.has(static_cast<size_t>(count) * 60)) return false;
    Centerline line;
    double expected = 0;
    for (uint32_t i = 0; i < count; ++i) {
        uint32_t type = r.get<uint32_t>();
        float f[14];
        r.get(f, sizeof(f));
        const float length = f[0], radius = f[1], distance = f[4];
        if (type > 1 || !(length > 0) || f[11] != 0 || f[12] != 0 || f[13] != 1) return false;
        if (std::fabs(distance - expected) > 0.05 + expected * 1e-5) return false;
        expected = distance + length;
        if (i == 0) line.start = {{f[7], f[10]}, std::atan2(f[6], f[9])};
        line.segments.push_back({length, type == 1 ? radius : 0.0});
    }
    out = std::move(line);
    end = r.pos;
    return true;
}

inline Terrain readTrh(const fs::path& path)
{
    auto data = readBytes(path);
    Reader r(data);
    char magic[4];
    r.get(magic, 4);
    if (std::memcmp(magic, "TRH\0", 4) != 0)
        fail(path.string() + " is not a plain MX Bikes terrain file (protected or packed tracks are not supported)");

    Terrain t;
    t.samplesX = static_cast<int>(r.get<uint32_t>());
    t.samplesZ = static_cast<int>(r.get<uint32_t>());
    if (t.samplesX < 2 || t.samplesZ < 2 || t.samplesX > 16385 || t.samplesZ > 16385) fail("bad terrain size in .trh");

    // Stored as signed 16-bit (raw - 32768), south row first.
    t.heights = {t.samplesX, t.samplesZ, std::vector<uint16_t>(static_cast<size_t>(t.samplesX) * t.samplesZ)};
    for (int row = t.samplesZ - 1; row >= 0; --row)
        for (int x = 0; x < t.samplesX; ++x)
            t.heights.at(x, row) = static_cast<uint16_t>(static_cast<int>(r.get<int16_t>()) + 32768);

    t.sizeX = r.get<float>();
    t.heightScale = r.get<float>();
    t.sizeZ = r.get<float>();
    if (!(t.sizeX > 0) || !(t.sizeZ > 0) || !(t.heightScale >= 0)) fail("bad terrain dimensions in .trh");
    r.pos += 12; // three zero words

    uint32_t materialCount = r.get<uint32_t>();
    if (materialCount > 64) fail("bad material layer count in .trh");
    for (uint32_t i = 0; i < materialCount; ++i) {
        uint32_t id = r.get<uint32_t>();
        float thickness = r.get<float>();
        t.materials.push_back(readMask(r, id, thickness));
    }
    uint32_t surfaceCount = r.get<uint32_t>();
    if (surfaceCount > 64) fail("bad surface layer count in .trh");
    for (uint32_t i = 0; i < surfaceCount; ++i) {
        uint32_t id = r.get<uint32_t>();
        t.surfaces.push_back(readMask(r, id, 0));
    }

    // Track objects of unknown layout sit between and after the centerlines, so search for them.
    for (size_t at = r.pos; at + 64 <= data.size() && t.centerlines.size() < 2;) {
        Centerline line;
        size_t end = 0;
        if (readCenterline(data, at, line, end)) {
            t.centerlines.push_back(std::move(line));
            at = end;
        } else {
            ++at;
        }
    }
    return t;
}
