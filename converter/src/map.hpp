// Reader for MX Bikes .map files: the scenery meshes, their textures and the painted ground layers.
// Layout notes are in docs/FORMATS.md. Only unpacked, unprotected track folders are read.
#pragma once

#include "common.hpp"

// A compressed image inside the file: {int32 format, int32 unused, raw deflate stream}.
struct MapBlob {
    size_t offset = 0, size = 0;
};

struct MapTexture {
    std::string name;
    int width = 0, height = 0;
    MapBlob data; // first mip / colour image, rows stored bottom-up
};

struct MapMaterial {
    int texture = -1; // index into MapFile::textures
    float colour[3] = {1, 1, 1};
};

struct MapBatch {
    uint32_t material, firstTriangle, triangles;
};

struct MapLayer {
    MapTexture texture;
    float repeat = 1; // times the texture repeats across the terrain
    int maskWidth = 0, maskHeight = 0;
    MapBlob mask; // empty: the layer covers everything
};

struct MapFile {
    std::vector<uint8_t> bytes;
    uint32_t version = 0;
    uint32_t vertexCount = 0, triangleCount = 0;
    size_t positions = 0, uvs = 0, normals = 0, triangles = 0; // offsets into bytes
    std::vector<MapMaterial> materials;
    std::vector<MapTexture> textures;
    std::vector<MapBatch> batches;
    std::vector<MapLayer> layers;
    float sizeX = 0, sizeZ = 0; // terrain size in metres

    float value(size_t offset) const
    {
        float f;
        std::memcpy(&f, bytes.data() + offset, 4);
        return f;
    }
    uint32_t index(size_t offset) const
    {
        uint32_t v;
        std::memcpy(&v, bytes.data() + offset, 4);
        return v;
    }

    // Decompressed pixels; `channels` receives the bytes per pixel.
    std::vector<uint8_t> pixels(const MapBlob& blob, int width, int height, int& channels) const
    {
        if (blob.size <= 8) fail("empty image in .map");
        const uint32_t format = index(blob.offset);
        channels = (format == 0 || format == 4) ? 4 : (format == 1 || format == 5) ? 3 : 1;
        LodePNGDecompressSettings settings = lodepng_default_decompress_settings;
        unsigned char* out = nullptr;
        size_t outSize = 0;
        unsigned error = lodepng_inflate(&out, &outSize, bytes.data() + blob.offset + 8, blob.size - 8, &settings);
        std::vector<uint8_t> result;
        if (!error) result.assign(out, out + outSize);
        free(out);
        if (error) fail("corrupt image in .map");
        const size_t wanted = static_cast<size_t>(width) * height * channels;
        if (result.size() < wanted) fail("short image in .map");
        result.resize(wanted);
        return result;
    }
};

class MapReader {
public:
    static MapFile read(const fs::path& path)
    {
        MapFile map;
        std::ifstream in(path, std::ios::binary);
        if (!in) fail("cannot open " + path.string());
        map.bytes.resize(static_cast<size_t>(fs::file_size(path)));
        in.read(reinterpret_cast<char*>(map.bytes.data()), static_cast<std::streamsize>(map.bytes.size()));
        if (!in) fail("cannot read " + path.string());
        MapReader(map).parse();
        return map;
    }

private:
    explicit MapReader(MapFile& map) : map_(map) {}

    size_t skip(size_t count, size_t size = 1)
    {
        if (size && count > (map_.bytes.size() - pos_) / size) fail("unsupported or damaged .map file");
        const size_t at = pos_;
        pos_ += count * size;
        return at;
    }
    uint32_t u32() { return map_.index(skip(4)); }
    float f32() { return map_.value(skip(4)); }
    void table(size_t recordSize) { skip(u32(), recordSize); }

    MapBlob blob()
    {
        MapBlob b;
        b.size = u32();
        b.offset = skip(b.size);
        return b;
    }

    MapTexture image(bool animated, bool hasFlags)
    {
        MapTexture t;
        const char* name = reinterpret_cast<const char*>(map_.bytes.data() + skip(100));
        t.name.assign(name, strnlen(name, 100));
        if (hasFlags) u32();
        t.width = static_cast<int>(u32());
        t.height = static_cast<int>(u32());
        skip(16); // hash
        uint32_t frames = 0;
        if (animated) {
            frames = u32();
            skip(frames, 16);
        }
        t.data = blob();
        for (uint32_t i = 0; i < frames; ++i) blob();
        return t;
    }

    // A texture with its optional normal, specular, reflection and environment maps.
    MapTexture texture()
    {
        MapTexture base = image(true, true);
        const uint32_t mode = u32();
        if (!mode) return base;
        const bool two = mode == 2;
        if (u32()) {
            skip(12);
            if (u32()) image(two, false);
            if (u32()) image(false, false);
        }
        if (u32()) {
            skip(4);
            if (u32()) image(two, false);
        }
        if (u32()) {
            skip(4);
            image(true, false);
        }
        if (two) {
            if (u32()) skip(12);
            skip(4);
        }
        return base;
    }

    // Octree nodes, each followed by the draw batches inside it.
    void nodes(std::vector<MapBatch>* out)
    {
        const uint32_t count = u32();
        for (uint32_t i = 0; i < count; ++i) {
            const size_t head = skip(44);
            const uint32_t batches = map_.index(head + 40);
            const size_t at = skip(batches, 24);
            if (!out) continue;
            for (uint32_t b = 0; b < batches; ++b) {
                const size_t r = at + 24 * static_cast<size_t>(b);
                out->push_back({map_.index(r + 4), map_.index(r + 8), map_.index(r + 12)});
            }
        }
    }

    void parse()
    {
        if (std::memcmp(map_.bytes.data() + skip(4), "MP2\0", 4) != 0) fail("not an MX Bikes .map file");
        map_.version = u32();
        if (map_.version < 288) fail("this .map was made by an older TerrainEd (version " + std::to_string(map_.version) + ")");

        const uint32_t materials = u32();
        for (uint32_t i = 0; i < materials; ++i) {
            const size_t at = skip(56);
            MapMaterial m;
            for (int c = 0; c < 3; ++c) m.colour[c] = map_.value(at + 4 + 4 * c);
            m.texture = static_cast<int>(map_.index(at + 44)) - 1;
            map_.materials.push_back(m);
        }

        map_.vertexCount = u32();
        const size_t nv = map_.vertexCount;
        const size_t vertices = skip(nv, 80);
        map_.positions = vertices;
        map_.uvs = vertices + 12 * nv;
        map_.normals = vertices + 52 * nv;
        map_.triangleCount = u32();
        map_.triangles = skip(map_.triangleCount, 12);
        nodes(&map_.batches);

        const uint32_t textures = u32();
        for (uint32_t i = 0; i < textures; ++i) {
            map_.textures.push_back(texture());
            const uint32_t frames = u32();
            for (uint32_t f = 0; f < frames; ++f) {
                skip(56);
                texture();
            }
        }

        // Sections this converter does not use, skipped to reach the ground layers.
        const uint32_t groups = u32();
        for (uint32_t g = 0; g < groups; ++g) {
            table(68);
            table(40);
            uint32_t header[8];
            for (uint32_t& h : header) h = u32();
            skip(header[7]);
            const uint32_t w = u32(), h = u32();
            if (w && h) skip(static_cast<size_t>(w) * h, 4);
            const uint32_t w2 = u32(), h2 = u32();
            if (w2 && h2) skip(static_cast<size_t>(w2) * h2);
        }
        table(20);
        table(12);
        for (uint32_t i = 0, n = u32(); i < n; ++i) {
            skip(8);
            table(1);
        }
        for (uint32_t i = 0, n = u32(); i < n; ++i) skip(map_.index(skip(44) + 40), 20);
        table(12);
        table(12);
        table(40);
        table(72);
        table(12);
        nodes(nullptr);
        skip(48);
        table(32);
        u32();
        table(1);
        table(80);
        table(20);

        const uint32_t width = u32(), height = u32();
        skip(static_cast<size_t>(width) * height, 2);
        map_.sizeX = f32();
        map_.sizeZ = f32();
        skip(16);

        const uint32_t layers = u32();
        for (uint32_t i = 0; i < layers; ++i) {
            MapLayer layer;
            skip(56);
            const uint32_t count = u32();
            for (uint32_t t = 0; t < count; ++t) {
                MapTexture tex = texture();
                if (t == 0) layer.texture = tex;
            }
            if (count) {
                const uint32_t repeat = u32();
                std::memcpy(&layer.repeat, &repeat, 4);
                if (map_.version != 288) u32();
            }
            if (u32()) {
                layer.maskWidth = static_cast<int>(u32());
                layer.maskHeight = static_cast<int>(u32());
                layer.mask = blob();
            }
            u32();
            if (count) map_.layers.push_back(layer);
        }

        for (const MapBatch& b : map_.batches)
            if (b.material >= map_.materials.size() || b.firstTriangle > map_.triangleCount
                || b.triangles > map_.triangleCount - b.firstTriangle)
                fail("unsupported or damaged .map file");
        for (size_t i = 0; i < static_cast<size_t>(map_.triangleCount) * 3; ++i)
            if (map_.index(map_.triangles + 4 * i) >= map_.vertexCount) fail("unsupported or damaged .map file");
    }

    MapFile& map_;
    size_t pos_ = 0;
};
