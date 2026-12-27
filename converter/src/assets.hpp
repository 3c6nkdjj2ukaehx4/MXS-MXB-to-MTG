// The objects of a track: meshes with a picture each, in the mod's coordinates (centimetres,
// x east from the west edge, y south from the north edge, z up, same datum as the ground).
#pragma once

#include <array>
#include <iostream>
#include <unordered_map>

#include "ground.hpp"

class Assets {
public:
    // maxTexture: largest picture side, 0 to keep the source size (up to 4096).
    Assets(const fs::path& folder, int maxTexture) : folder_(folder / "assets"), maxTexture_(maxTexture ? maxTexture : 4096)
    {
        fs::remove_all(folder_);
        fs::create_directories(folder_);
    }

    void fromMap(const MapFile& map, double sizeZ)
    {
        for (size_t m = 0; m < map.materials.size(); ++m) {
            const MapMaterial& material = map.materials[m];
            const bool textured = material.texture >= 0 && material.texture < static_cast<int>(map.textures.size());
            Part part;
            std::unordered_map<uint32_t, uint32_t> moved;
            for (const MapBatch& batch : map.batches) {
                if (batch.material != m) continue;
                for (size_t t = 0; t < batch.triangles; ++t) {
                    if (!part.named) {
                        Image picture;
                        if (textured) {
                            const MapTexture& source = map.textures[material.texture];
                            int channels = 4;
                            const auto pixels = map.pixels(source.data, source.width, source.height, channels);
                            picture = Image(source.width, source.height, 4);
                            for (int y = 0; y < source.height; ++y)
                                for (int x = 0; x < source.width; ++x) {
                                    const size_t from = (static_cast<size_t>(source.height - 1 - y) * source.width + x) * channels;
                                    for (int c = 0; c < 4; ++c)
                                        picture.at(x, y)[c] = c < channels ? pixels[from + c] : 255;
                                }
                        } else {
                            picture = Image(8, 8, 4);
                            for (size_t i = 0; i < picture.pixels.size(); ++i)
                                picture.pixels[i] = i % 4 == 3 ? 255 : static_cast<uint8_t>(std::clamp(material.colour[i % 4] * 255.0f, 0.0f, 255.0f));
                        }
                        savePicture(part, std::move(picture));
                    }
                    uint32_t corner[3];
                    for (int k = 0; k < 3; ++k)
                        corner[k] = map.index(map.triangles + 4 * ((static_cast<size_t>(batch.firstTriangle) + t) * 3 + k));
                    for (uint32_t v : corner) {
                        auto slot = moved.emplace(v, static_cast<uint32_t>(part.vertices.size() / 8));
                        if (slot.second) {
                            const size_t p = map.positions + 12 * static_cast<size_t>(v), n = map.normals + 12 * static_cast<size_t>(v),
                                         uv = map.uvs + 8 * static_cast<size_t>(v);
                            // The .map has y up and z north, and counts v from the bottom of the picture.
                            const float out[8] = {map.value(p) * 100, static_cast<float>((sizeZ - map.value(p + 8)) * 100),
                                                  map.value(p + 4) * 100, map.value(n), -map.value(n + 8), map.value(n + 4),
                                                  map.value(uv), 1 - map.value(uv + 4)};
                            part.vertices.insert(part.vertices.end(), out, out + 8);
                        }
                        part.indices.push_back(slot.first->second);
                    }
                    if (part.vertices.size() / 8 >= PART_VERTICES) {
                        savePart(part);
                        moved.clear();
                    }
                }
            }
            savePart(part);
        }
    }

    void fromMxSimulator(const MxsTrack& track, const fs::path& source)
    {
        Scenery scenery(track, source, maxTexture_);
        scenery.load();
        std::map<uint32_t, std::vector<size_t>> byMaterial;
        for (size_t t = 0; t < scenery.triangleCount(); ++t) byMaterial[scenery.materialOf(t)].push_back(t);
        const double metres = track.size * 0.3048, base = track.minHeight * 30.48;
        for (const auto& [material, triangles] : byMaterial) {
            Part part;
            savePicture(part, readPicture(scenery.picture(material)));
            std::unordered_map<uint32_t, uint32_t> moved;
            for (size_t t : triangles) {
                for (uint32_t v : scenery.corners(t)) {
                    auto slot = moved.emplace(v, static_cast<uint32_t>(part.vertices.size() / 8));
                    if (slot.second) {
                        const ::Vertex& s = scenery.vertices()[v];
                        const float out[8] = {s.p[0] * 100, static_cast<float>((metres - s.p[2]) * 100), static_cast<float>(s.p[1] * 100 + base),
                                              s.n[0], -s.n[2], s.n[1], s.u, 1 - s.v};
                        part.vertices.insert(part.vertices.end(), out, out + 8);
                    }
                    part.indices.push_back(slot.first->second);
                }
                if (part.vertices.size() / 8 >= PART_VERTICES) {
                    savePart(part);
                    moved.clear();
                }
            }
            savePart(part);
        }
    }

    void finish()
    {
        writeText(folder_ / "parts.txt", list_);
        std::cout << "Objects: " << parts_ << " parts, " << triangles_ << " triangles\n";
    }

private:
    static constexpr size_t PART_VERTICES = 20000; // the game takes the meshes in pieces

    struct Part {
        bool named = false, cutout = false;
        std::string picture;
        std::vector<float> vertices; // position, normal, picture coordinates
        std::vector<uint32_t> indices;
    };

    void savePicture(Part& part, Image picture)
    {
        part.named = true;
        if (picture.pixels.empty()) picture = Image(8, 8, 4), std::fill(picture.pixels.begin(), picture.pixels.end(), 128);
        auto side = [this](int n) {
            int p = 1;
            while (p * 2 <= n && p * 2 <= maxTexture_) p *= 2;
            return p;
        };
        picture = resize(picture, side(picture.width), side(picture.height));
        size_t clear = 0;
        for (size_t i = 3; i < picture.pixels.size(); i += 4) clear += picture.pixels[i] < 192;
        part.cutout = clear * 1000 > picture.pixels.size() / 4;
        // The game's materials read alpha as opacity on cut-outs and as roughness otherwise.
        if (!part.cutout)
            for (size_t i = 3; i < picture.pixels.size(); i += 4) picture.pixels[i] = 255;
        part.picture = "p" + std::to_string(pictures_++) + ".png";
        std::vector<unsigned char> png;
        if (unsigned error = lodepng::encode(png, picture.pixels, picture.width, picture.height, LCT_RGBA, 8)) fail(lodepng_error_text(error));
        writeBytes(folder_ / part.picture, png.data(), png.size());
    }

    // Writes what has been gathered and empties the part; the picture stays for the next piece.
    void savePart(Part& part)
    {
        if (part.indices.empty()) return;
        // Fronts run the way the ground's do: clockwise in the source's terms against the normal.
        for (size_t t = 0; t + 2 < part.indices.size(); t += 3) {
            const float *a = &part.vertices[8 * part.indices[t]], *b = &part.vertices[8 * part.indices[t + 1]],
                        *c = &part.vertices[8 * part.indices[t + 2]];
            const float u[3] = {b[0] - a[0], b[1] - a[1], b[2] - a[2]}, v[3] = {c[0] - a[0], c[1] - a[1], c[2] - a[2]};
            const float facing = (u[1] * v[2] - u[2] * v[1]) * (a[3] + b[3] + c[3]) + (u[2] * v[0] - u[0] * v[2]) * (a[4] + b[4] + c[4])
                               + (u[0] * v[1] - u[1] * v[0]) * (a[5] + b[5] + c[5]);
            if (facing > 0) std::swap(part.indices[t + 1], part.indices[t + 2]);
        }
        const std::string file = "m" + std::to_string(parts_++) + ".bin";
        const uint32_t counts[2] = {static_cast<uint32_t>(part.vertices.size() / 8), static_cast<uint32_t>(part.indices.size())};
        std::ofstream out(folder_ / file, std::ios::binary);
        out.write(reinterpret_cast<const char*>(counts), sizeof(counts));
        out.write(reinterpret_cast<const char*>(part.vertices.data()), static_cast<std::streamsize>(part.vertices.size() * 4));
        out.write(reinterpret_cast<const char*>(part.indices.data()), static_cast<std::streamsize>(part.indices.size() * 4));
        if (!out) fail("cannot write " + (folder_ / file).string());
        list_ += file + " " + part.picture + " " + (part.cutout ? "1" : "0") + "\n";
        triangles_ += part.indices.size() / 3;
        part.vertices.clear();
        part.indices.clear();
    }

    fs::path folder_;
    int maxTexture_;
    std::string list_;
    size_t parts_ = 0, pictures_ = 0, triangles_ = 0;
};
