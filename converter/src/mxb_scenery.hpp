// Turns the .map scenery into MX Simulator statues and its ground layers into ground colour.
#pragma once

#include <iostream>
#include <set>
#include <tuple>
#include <unordered_map>

#include "map.hpp"

// ---------------------------------------------------------------- ground colour

// One tiling ground texture, shrunk to roughly the size it covers on the colour map.
class TiledTexture {
public:
    TiledTexture(const MapFile& map, const MapTexture& source, double wantedSize)
    {
        width_ = source.width;
        height_ = source.height;
        pixels_ = map.pixels(source.data, width_, height_, channels_);
        while (width_ / 2 >= wantedSize && height_ > 1) {
            const int w = width_ / 2, h = height_ / 2;
            std::vector<uint8_t> small(static_cast<size_t>(w) * h * channels_);
            for (int y = 0; y < h; ++y)
                for (int x = 0; x < w; ++x)
                    for (int c = 0; c < channels_; ++c) {
                        auto at = [&](int px, int py) { return pixels_[(static_cast<size_t>(py) * width_ + px) * channels_ + c]; };
                        small[(static_cast<size_t>(y) * w + x) * channels_ + c] = static_cast<uint8_t>(
                            (at(2 * x, 2 * y) + at(2 * x + 1, 2 * y) + at(2 * x, 2 * y + 1) + at(2 * x + 1, 2 * y + 1) + 2) / 4);
                    }
            pixels_ = std::move(small);
            width_ = w;
            height_ = h;
        }
    }

    // Bilinear, wrapping.
    void sample(double u, double v, double out[3]) const
    {
        const double x = (u - std::floor(u)) * width_ - 0.5, y = (v - std::floor(v)) * height_ - 0.5;
        const int x0 = static_cast<int>(std::floor(x)), y0 = static_cast<int>(std::floor(y));
        const double tx = x - x0, ty = y - y0;
        for (int c = 0; c < 3; ++c) {
            auto at = [&](int px, int py) {
                px = (px + width_) % width_;
                py = (py + height_) % height_;
                return static_cast<double>(pixels_[(static_cast<size_t>(py) * width_ + px) * channels_ + std::min(c, channels_ - 1)]);
            };
            out[c] = (at(x0, y0) * (1 - tx) + at(x0 + 1, y0) * tx) * (1 - ty)
                   + (at(x0, y0 + 1) * (1 - tx) + at(x0 + 1, y0 + 1) * tx) * ty;
        }
    }

private:
    int width_ = 0, height_ = 0, channels_ = 0;
    std::vector<uint8_t> pixels_;
};

// Blends the painted layers into a picture of the square [0, extent] metres that is `size` pixels
// across, north at the top. The picture is produced piece by piece to keep memory use down.
class GroundPainter {
public:
    GroundPainter(const MapFile& map, double extent, int size) : map_(map), extent_(extent), size_(size)
    {
        for (const MapLayer& layer : map.layers) {
            const double repeat = layer.repeat > 0 ? layer.repeat : 1;
            Prepared p{TiledTexture(map, layer.texture, size * map.sizeX / (extent * repeat)), repeat, {}, 1,
                       layer.maskWidth, layer.maskHeight};
            if (layer.mask.size) p.mask = map.pixels(layer.mask, layer.maskWidth, layer.maskHeight, p.channels);
            layers_.push_back(std::move(p));
        }
    }

    // The `pixels` x `pixels` piece whose top left corner is at (left, top) of the whole picture.
    Image piece(int left, int top, int pixels) const
    {
        Image image(pixels, pixels, 3);
        for (int row = 0; row < pixels; ++row)
            for (int col = 0; col < pixels; ++col) {
                // u, v run east and north over the terrain; masks and textures are stored bottom-up.
                const double u = (left + col + 0.5) / size_ * extent_ / map_.sizeX;
                const double v = (1 - (top + row + 0.5) / size_) * extent_ / map_.sizeZ;
                double colour[3] = {128, 128, 128};
                for (const Prepared& layer : layers_) {
                    const double weight = coverage(layer, u, v);
                    if (weight <= 0) continue;
                    double sample[3];
                    layer.texture.sample(u * layer.repeat, v * layer.repeat, sample);
                    for (int c = 0; c < 3; ++c) colour[c] += (sample[c] - colour[c]) * weight;
                }
                uint8_t* out = image.at(col, row);
                for (int c = 0; c < 3; ++c) out[c] = static_cast<uint8_t>(std::clamp(colour[c] + 0.5, 0.0, 255.0));
            }
        return image;
    }

private:
    struct Prepared {
        TiledTexture texture;
        double repeat;
        std::vector<uint8_t> mask; // empty: the layer covers everything
        int channels, width, height;
    };

    static double coverage(const Prepared& layer, double u, double v)
    {
        if (layer.mask.empty()) return 1;
        auto at = [&](int x, int y) {
            x = std::clamp(x, 0, layer.width - 1);
            y = std::clamp(y, 0, layer.height - 1);
            return layer.mask[(static_cast<size_t>(y) * layer.width + x) * layer.channels] / 255.0;
        };
        const double x = u * layer.width - 0.5, y = v * layer.height - 0.5;
        const int x0 = static_cast<int>(std::floor(x)), y0 = static_cast<int>(std::floor(y));
        const double tx = x - x0, ty = y - y0;
        return (at(x0, y0) * (1 - tx) + at(x0 + 1, y0) * tx) * (1 - ty)
             + (at(x0, y0 + 1) * (1 - tx) + at(x0 + 1, y0 + 1) * tx) * ty;
    }

    const MapFile& map_;
    double extent_;
    int size_;
    std::vector<Prepared> layers_;
};

// ---------------------------------------------------------------- scenery

// Writes one statue (model + texture) per .map material into <track>/statue and lists them in <track>/statues.
class SceneryWriter {
public:
    // `extent`: width of the square MX Simulator terrain in metres. `centreHeight`: terrain height in feet at its middle.
    SceneryWriter(const MapFile& map, const fs::path& track, const std::string& name, double extent, double centreHeight,
                  int maxTexture)
        : map_(map), track_(track), name_(name), maxTexture_(maxTexture), extent_(extent), centre_{extent / 2 * FEET_PER_METRE, centreHeight,
                                                                          extent / 2 * FEET_PER_METRE}
    {
    }

    void run()
    {
        fs::create_directories(track_ / "statue");
        std::string statues;
        size_t total = 0, models = 0;
        for (size_t m = 0; m < map_.materials.size(); ++m) {
            std::vector<uint32_t> corners;
            bool repeats = false;
            for (const MapBatch& b : map_.batches) {
                if (b.material != m) continue;
                for (size_t i = 0; i < static_cast<size_t>(b.triangles) * 3; ++i) {
                    const uint32_t v = map_.index(map_.triangles + 4 * (static_cast<size_t>(b.firstTriangle) * 3 + i));
                    corners.push_back(v);
                    for (int c = 0; c < 2; ++c) {
                        const float t = map_.value(map_.uvs + 8 * static_cast<size_t>(v) + 4 * c);
                        repeats = repeats || t < -0.001f || t > 1.001f;
                    }
                }
            }
            if (corners.empty()) continue;

            char number[16];
            std::snprintf(number, sizeof(number), "%02d", static_cast<int>(m));
            const MapMaterial& material = map_.materials[m];
            const bool textured = material.texture >= 0 && material.texture < static_cast<int>(map_.textures.size());
            std::string label = textured ? safeName(map_.textures[material.texture].name) : "colour";
            const std::string model = std::string(number) + ".jm";
            // The game only tiles textures whose names end in "-repeat".
            std::replace(label.begin(), label.end(), '-', '_');
            const std::string texture = std::string(number) + "_" + label + (repeats ? "-repeat" : "") + ".png";

            const bool cutout = writeTexture(track_ / "statue" / texture, material, textured);
            total += writeModel(track_ / "statue" / model, corners, cutout);
            ++models;

            char line[512];
            std::snprintf(line, sizeof(line), "[%.6f 0.000000 %.6f] %.6f @%s/statue/%s @%s/statue/%s null\n", centre_[0], centre_[2],
                          UPRIGHT, name_.c_str(), model.c_str(), name_.c_str(), texture.c_str());
            statues += line;
        }
        writeText(track_ / "statues", statues);
        std::cout << "Scenery: " << models << " models, " << total << " triangles\n";
    }

private:
    // A heading of -4 pi: no rotation, and the game does not lean the object with the terrain.
    static constexpr double UPRIGHT = -4 * PI;

    // Returns true if the texture has see-through parts.
    bool writeTexture(const fs::path& path, const MapMaterial& material, bool textured)
    {
        int width = 8, height = 8, channels = 4;
        std::vector<uint8_t> pixels;
        if (textured) {
            const MapTexture& source = map_.textures[material.texture];
            width = source.width;
            height = source.height;
            pixels = map_.pixels(source.data, width, height, channels);
        } else {
            pixels.assign(static_cast<size_t>(width) * height * channels, 255);
            for (size_t i = 0; i < pixels.size(); ++i)
                if (i % 4 != 3) pixels[i] = static_cast<uint8_t>(std::clamp(material.colour[i % 4] * 255.0f, 0.0f, 255.0f));
        }

        // Unless the size is kept, shrink to a power of two no larger than maxTexture_, weighting colour by alpha so cut-outs get no dark fringe.
        auto target = [this](int n) {
            if (!maxTexture_) return n; // original quality
            int p = 1;
            while (p * 2 <= n && p * 2 <= maxTexture_) p *= 2;
            return p;
        };
        const int w = target(width), h = target(height);
        Image out(w, h, 4);
        size_t clear = 0;
        for (int y = 0; y < h; ++y)
            for (int x = 0; x < w; ++x) {
                const int x0 = x * width / w, x1 = std::max((x + 1) * width / w, x0 + 1);
                const int y0 = y * height / h, y1 = std::max((y + 1) * height / h, y0 + 1);
                double sum[3] = {}, weight = 0, alpha = 0;
                for (int sy = y0; sy < y1; ++sy)
                    for (int sx = x0; sx < x1; ++sx) {
                        const uint8_t* p = &pixels[(static_cast<size_t>(sy) * width + sx) * channels];
                        const double a = channels == 4 ? p[3] : 255;
                        for (int c = 0; c < 3; ++c) sum[c] += p[std::min(c, channels - 1)] * (a + 1);
                        weight += a + 1;
                        alpha += a;
                    }
                uint8_t* q = out.at(x, h - 1 - y); // the .map stores rows bottom-up, PNG top-down
                for (int c = 0; c < 3; ++c) q[c] = static_cast<uint8_t>(sum[c] / weight + 0.5);
                q[3] = static_cast<uint8_t>(alpha / ((x1 - x0) * (y1 - y0)) + 0.5);
                clear += q[3] < 192; // the game discards pixels below 0.75
            }
        const bool cutout = clear * 1000 > static_cast<size_t>(w) * h;

        std::vector<unsigned char> data = out.pixels, png;
        if (!cutout) {
            data.clear();
            for (size_t i = 0; i < out.pixels.size(); i += 4) data.insert(data.end(), &out.pixels[i], &out.pixels[i] + 3);
        }
        if (unsigned error = lodepng::encode(png, data, w, h, cutout ? LCT_RGBA : LCT_RGB, 8)) fail(lodepng_error_text(error));
        writeBytes(path, png.data(), png.size());
        return cutout;
    }

    // MX Simulator: feet, x east, y up, z south.
    void position(uint32_t v, double out[3]) const
    {
        const size_t at = map_.positions + 12 * static_cast<size_t>(v);
        out[0] = map_.value(at) * FEET_PER_METRE;
        out[1] = map_.value(at + 4) * FEET_PER_METRE;
        out[2] = (extent_ - map_.value(at + 8)) * FEET_PER_METRE;
    }
    void normal(uint32_t v, double out[3]) const
    {
        const size_t at = map_.normals + 12 * static_cast<size_t>(v);
        out[0] = map_.value(at);
        out[1] = map_.value(at + 4);
        out[2] = -map_.value(at + 8);
    }

    // Front faces must run anticlockwise seen from the side their normals point to.
    void orient(std::vector<uint32_t>& corners) const
    {
        for (size_t t = 0; t + 2 < corners.size(); t += 3) {
            double a[3], b[3], c[3], sum[3] = {};
            position(corners[t], a);
            position(corners[t + 1], b);
            position(corners[t + 2], c);
            for (int k = 0; k < 3; ++k) {
                double n[3];
                normal(corners[t + k], n);
                for (int i = 0; i < 3; ++i) sum[i] += n[i];
            }
            const double u[3] = {b[0] - a[0], b[1] - a[1], b[2] - a[2]}, w[3] = {c[0] - a[0], c[1] - a[1], c[2] - a[2]};
            const double facing = (u[1] * w[2] - u[2] * w[1]) * sum[0] + (u[2] * w[0] - u[0] * w[2]) * sum[1]
                                + (u[0] * w[1] - u[1] * w[0]) * sum[2];
            if (facing < 0) std::swap(corners[t + 1], corners[t + 2]);
        }
    }

    using Point = std::tuple<int, int, int>;
    using Face = std::tuple<Point, Point, Point>;
    // The triangle's positions starting from the smallest, keeping the winding.
    Face face(uint32_t a, uint32_t b, uint32_t c) const
    {
        auto point = [this](uint32_t v) {
            double p[3];
            position(v, p);
            return Point{static_cast<int>(std::lround(p[0] * 200)), static_cast<int>(std::lround(p[1] * 200)),
                         static_cast<int>(std::lround(p[2] * 200))};
        };
        const Point p = point(a), q = point(b), r = point(c);
        if (p <= q && p <= r) return {p, q, r};
        if (q <= r) return {q, r, p};
        return {r, p, q};
    }

    // Returns the number of triangles written.
    size_t writeModel(const fs::path& path, std::vector<uint32_t>& corners, bool cutout)
    {
        orient(corners);

        // Vertex keys: global index * 2, plus 1 for the copy used by an added back face.
        std::unordered_map<uint64_t, uint32_t> local;
        std::vector<uint64_t> used;
        std::vector<uint32_t> indices;
        auto add = [&](uint32_t v, int back) {
            const uint64_t key = static_cast<uint64_t>(v) * 2 + back;
            auto it = local.emplace(key, static_cast<uint32_t>(used.size()));
            if (it.second) used.push_back(key);
            indices.push_back(it.first->second);
        };
        for (uint32_t v : corners) add(v, 0);

        // The game culls back faces, so leaves, fences and the like need both sides unless the map already has them.
        if (cutout) {
            std::set<Face> faces;
            for (size_t t = 0; t + 2 < corners.size(); t += 3) faces.insert(face(corners[t], corners[t + 1], corners[t + 2]));
            for (size_t t = 0; t + 2 < corners.size(); t += 3) {
                if (faces.count(face(corners[t], corners[t + 2], corners[t + 1]))) continue;
                add(corners[t], 1);
                add(corners[t + 2], 1);
                add(corners[t + 1], 1);
            }
        }

        std::string out = "JM1\n0 0 0 0 0\n" + std::to_string(used.size()) + " " + std::to_string(indices.size() / 3) + "\n";
        out.reserve(used.size() * 80 + indices.size() * 8 + 64);
        char line[256];
        for (uint64_t key : used) {
            const uint32_t v = static_cast<uint32_t>(key / 2);
            const double side = (key & 1) ? -1 : 1;
            double p[3], n[3];
            position(v, p);
            normal(v, n);
            const int length = std::snprintf(line, sizeof(line), "%.3f %.3f %.3f %.3f %.3f %.3f %.5f %.5f\n", p[0] - centre_[0],
                                             p[1] - centre_[1], p[2] - centre_[2], n[0] * side, n[1] * side, n[2] * side,
                                             map_.value(map_.uvs + 8 * static_cast<size_t>(v)),
                                             map_.value(map_.uvs + 8 * static_cast<size_t>(v) + 4));
            out.append(line, length);
        }
        for (uint32_t i : indices) out += std::to_string(i) + "\n";
        writeText(path, out);
        return indices.size() / 3;
    }

    const MapFile& map_;
    fs::path track_;
    std::string name_;
    int maxTexture_; // 0: keep the source size
    double extent_;
    double centre_[3];
};
