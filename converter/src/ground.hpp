// A picture of the ground seen from above, north at the top, in the colours of the source track.
#pragma once

#include <iostream>

#include "mxb_scenery.hpp"
#include "mxs_scenery.hpp"

constexpr int GROUND_PIXELS = 4096;

// MX Bikes paints the ground from layers kept in the .map. `extent`: width of the square in metres.
inline Image groundFromMap(const fs::path& mapFile, double extent)
{
    const MapFile map = MapReader::read(mapFile);
    if (map.layers.empty()) return Image();
    return GroundPainter(map, extent, GROUND_PIXELS).piece(0, 0, GROUND_PIXELS);
}

// MX Simulator builds the ground from a picture per ground type, with decals painted on top.
inline Image groundFromTiles(const MxsTrack& track, const fs::path& source)
{
    const uint8_t fallback[4][3] = {{146, 108, 72}, {196, 168, 112}, {132, 126, 118}, {86, 120, 56}};
    struct Tile {
        Image picture;
        int fallback = 0;
    };
    const int size = GROUND_PIXELS;
    // As in the game, one copy of a tile picture covers two height cells.
    const double repeat = 2 * track.size / (track.heights.width - 1); // feet
    const int across = std::max(1, static_cast<int>(std::ceil(size * repeat / track.size)));
    std::vector<Tile> tiles;
    for (const std::string& reference : track.tileTextures) {
        Tile tile;
        const std::string name = lower(reference);
        tile.fallback = name.find("sand") != std::string::npos ? 1 : name.find("grass") != std::string::npos ? 3
                        : name.find("gravel") != std::string::npos || name.find("rock") != std::string::npos ? 2 : 0;
        const Image picture = readPicture(findInTrack(source, reference));
        if (!picture.pixels.empty())
            tile.picture = resize(picture, std::min(across, picture.width), std::min(across, picture.height));
        tiles.push_back(std::move(tile));
    }
    if (tiles.empty()) tiles.emplace_back();

    Image out(size, size, 3);
    for (int y = 0; y < size; ++y)
        for (int x = 0; x < size; ++x) {
            const double u = (x + 0.5) / size, v = (y + 0.5) / size;
            size_t index = 0;
            if (!track.tiles.empty()) {
                const int n = track.tileSize;
                const int tx = std::min(static_cast<int>(u * n), n - 1), ty = std::min(static_cast<int>(v * n), n - 1);
                index = track.tiles[static_cast<size_t>(ty) * n + tx];
                if (index >= tiles.size()) index = 0;
            }
            const Tile& tile = tiles[index];
            const uint8_t* colour = tile.picture.pixels.empty()
                                        ? fallback[tile.fallback]
                                        : tile.picture.sample(std::fmod(u * track.size / repeat, 1.0), std::fmod(v * track.size / repeat, 1.0));
            std::memcpy(out.at(x, y), colour, 3);
        }

    // Decals: "[x z] angle size stretch picture".
    if (!fs::is_regular_file(source / "decals")) return out;
    const double scale = size / track.size; // pixels per foot
    std::map<std::string, Image> pictures;
    std::istringstream in(readText(source / "decals"));
    std::string line;
    while (std::getline(in, line)) {
        std::replace(line.begin(), line.end(), '[', ' ');
        std::replace(line.begin(), line.end(), ']', ' ');
        std::istringstream words(line);
        double x, z, angle, width, stretch;
        std::string name;
        if (!(words >> x >> z >> angle >> width >> stretch >> name)) continue;
        const double length = width * stretch;
        if (!(width > 0) || !(length > 0) || width > track.size * 2 || length > track.size * 2) continue;
        auto found = pictures.find(name);
        if (found == pictures.end()) {
            Image picture = readPicture(findInTrack(source, name));
            if (!picture.pixels.empty()) {
                auto fit = [](double wanted, int have) { return std::clamp(static_cast<int>(std::ceil(wanted)), 1, have); };
                picture = resize(picture, fit(length * scale * 1.5, picture.width), fit(width * scale * 1.5, picture.height));
            }
            found = pictures.emplace(name, std::move(picture)).first;
        }
        const Image& picture = found->second;
        if (picture.pixels.empty()) continue;
        const double c = std::cos(angle), s = std::sin(angle);
        const double reachX = (std::fabs(c) * length + std::fabs(s) * width) / 2;
        const double reachZ = (std::fabs(s) * length + std::fabs(c) * width) / 2;
        const int x0 = std::max(0, static_cast<int>((x - reachX) * scale)), x1 = std::min(size - 1, static_cast<int>((x + reachX) * scale));
        const int z0 = std::max(0, static_cast<int>((z - reachZ) * scale)), z1 = std::min(size - 1, static_cast<int>((z + reachZ) * scale));
        for (int row = z0; row <= z1; ++row)
            for (int col = x0; col <= x1; ++col) {
                const double dx = (col + 0.5) / scale - x, dz = (row + 0.5) / scale - z;
                const double u = (dx * c - dz * s) / length + 0.5, v = (dx * s + dz * c) / width + 0.5;
                if (u < 0 || u >= 1 || v < 0 || v >= 1) continue;
                const uint8_t* from = picture.sample(u, v);
                if (!from[3]) continue;
                uint8_t* to = out.at(col, row);
                for (int k = 0; k < 3; ++k) to[k] = static_cast<uint8_t>((from[k] * from[3] + to[k] * (255 - from[3]) + 127) / 255);
            }
    }
    return out;
}
