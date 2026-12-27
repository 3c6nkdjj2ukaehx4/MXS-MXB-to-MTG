// mtgconvert: turns an unpacked MX Bikes or MX Simulator track folder into the files the
// Motocross The Game mod reads, under <game>\CustomTracks.
//
// So far: the shape of the ground and where the start is.
#include <iostream>

#include "common.hpp"
#include "config.hpp"
#include "ground.hpp"
#include "mxb.hpp"
#include "mxs.hpp"

namespace {

constexpr int MAX_SAMPLES = 1025; // a side of the grid handed to the game

// The ground in the mod's own terms: centimetres, x east, y south, z up. Unreal's axes are
// left-handed, so this keeps the track the right way round.
struct Ground {
    std::string title;
    int samples = 0;                 // per side, rows from north to south
    double size = 0;                 // width of the square
    std::vector<float> heights;      // samples x samples
    double startX = 0, startY = 0;   // middle of the start gate
    double startYaw = 0;             // degrees from east towards south, the way the riders face
    Image picture;                   // seen from above, covering the same square
};

// Heights on a square grid, resampled from a source covering `sizeX` x `sizeY` centimetres.
template <class Height>
void resample(Ground& out, double sizeX, double sizeY, int sourceWidth, int sourceHeight, Height height)
{
    out.size = std::max(sizeX, sizeY);
    out.samples = std::min(MAX_SAMPLES, std::max(sourceWidth, sourceHeight));
    out.heights.resize(static_cast<size_t>(out.samples) * out.samples);
    for (int row = 0; row < out.samples; ++row)
        for (int col = 0; col < out.samples; ++col) {
            const double x = std::clamp(out.size * col / (out.samples - 1) / sizeX * (sourceWidth - 1), 0.0, sourceWidth - 1.0);
            const double y = std::clamp(out.size * row / (out.samples - 1) / sizeY * (sourceHeight - 1), 0.0, sourceHeight - 1.0);
            const int x0 = static_cast<int>(x), y0 = static_cast<int>(y);
            const int x1 = std::min(x0 + 1, sourceWidth - 1), y1 = std::min(y0 + 1, sourceHeight - 1);
            const double tx = x - x0, ty = y - y0;
            out.heights[static_cast<size_t>(row) * out.samples + col] = static_cast<float>(
                (height(x0, y0) * (1 - tx) + height(x1, y0) * tx) * (1 - ty) + (height(x0, y1) * (1 - tx) + height(x1, y1) * tx) * ty);
        }
}

Ground fromMxSimulator(const fs::path& folder)
{
    const MxsTrack track = readMxsTrack(folder);
    constexpr double CM = 30.48; // per foot
    Ground out;
    out.title = track.title;
    resample(out, track.size * CM, track.size * CM, track.heights.width, track.heights.height, [&](int x, int y) {
        return (track.minHeight + track.heights.at(x, y) / 65535.0 * (track.maxHeight - track.minHeight)) * CM;
    });
    if (!track.stalls.empty()) {
        for (const MxsStall& s : track.stalls) {
            out.startX += s.x * CM / track.stalls.size();
            out.startY += s.z * CM / track.stalls.size();
        }
        // A stall faces (-sin a, -cos a) in (east, south).
        const double angle = track.stalls[track.stalls.size() / 2].angle;
        out.startYaw = deg(std::atan2(-std::cos(angle), -std::sin(angle)));
    } else {
        out.startX = out.startY = out.size / 2;
    }
    out.picture = groundFromTiles(track, folder);
    return out;
}

Ground fromMxBikes(const fs::path& folder)
{
    fs::path trh, rdf, ini, map;
    for (const auto& entry : fs::directory_iterator(folder)) {
        const std::string extension = lower(entry.path().extension().string());
        if (extension == ".trh") trh = entry.path();
        if (extension == ".rdf") rdf = entry.path();
        if (extension == ".map") map = entry.path();
        if (extension == ".ini" && lower(entry.path().filename().string()) != "params.ini") ini = entry.path();
    }
    const Terrain terrain = readTrh(trh);
    Ground out;
    if (!ini.empty()) {
        const Block config = parseConfig(readText(ini));
        if (const Block* info = config.block("info")) out.title = info->text("name");
    }
    resample(out, terrain.sizeX * 100.0, terrain.sizeZ * 100.0, terrain.heights.width, terrain.heights.height,
             [&](int x, int y) { return terrain.heights.at(x, y) / 65535.0 * terrain.heightScale * 100.0; });

    out.startX = out.startY = out.size / 2;
    if (!rdf.empty() && !terrain.centerlines.empty()) {
        const Block race = parseConfig(readText(rdf));
        if (const Block* grid = race.block("starting_grid")) {
            const int stalls = std::min(static_cast<int>(grid->number("numstalls", 40)), 64);
            double x = 0, z = 0, sine = 0, cosine = 0;
            int found = 0;
            for (int i = 0; i < stalls; ++i) {
                const Block* stall = grid->block("stall" + std::to_string(i));
                if (!stall) break;
                const Pose pose = terrain.centerlines[0].at(stall->number("long"));
                const Vec2 p = pose.position + rightOf(pose.heading) * stall->number("lat");
                const double heading = pose.heading + rad(stall->number("angle"));
                x += p.x, z += p.z, sine += std::sin(heading), cosine += std::cos(heading);
                ++found;
            }
            if (found) {
                out.startX = x / found * 100;
                out.startY = (terrain.sizeZ - z / found) * 100; // the source has z northwards
                // A compass heading h points (sin h, -cos h) in (east, south).
                out.startYaw = deg(std::atan2(-cosine, sine));
            }
        }
    }
    if (!map.empty()) out.picture = groundFromMap(map, out.size / 100);
    return out;
}

void write(const fs::path& tracks, const std::string& name, const Ground& ground)
{
    const fs::path folder = tracks / name;
    fs::create_directories(folder);
    writeBytes(folder / "heights.bin", ground.heights.data(), ground.heights.size() * sizeof(float));
    char text[512];
    std::snprintf(text, sizeof(text), "samples=%d\nsize=%.3f\nstartx=%.3f\nstarty=%.3f\nstartyaw=%.3f\n", ground.samples, ground.size,
                  ground.startX, ground.startY, ground.startYaw);
    writeText(folder / "track.txt", "title=" + (ground.title.empty() ? name : ground.title) + "\n" + text);
    fs::remove(folder / "ground.png");
    if (!ground.picture.pixels.empty()) writePng(folder / "ground.png", ground.picture);
    writeText(tracks / "current.txt", name + "\n"); // the track the mod loads
    std::cout << "Ground: " << ground.samples << " x " << ground.samples << " points over " << ground.size / 100 << " m\n"
              << "Wrote " << folder.string() << "\n";
}

std::string checkGame(const fs::path& folder)
{
    std::error_code error;
    if (fs::is_regular_file(folder / "MotocrossTheGameSteam-Win64-Shipping.exe", error)) return "";
    return "That folder does not contain the game's Shipping.exe.";
}

} // namespace

int main(int argc, char** argv)
{
    int status = 0;
    try {
        const fs::path game = rememberedFolder(
            "mtg_dir.txt", "Where is Motocross The Game's Win64 folder? (...\\MotocrossTheGame\\Binaries\\Win64)",
            "C:\\Program Files (x86)\\Steam\\steamapps\\common\\Motocross The Game\\MotocrossTheGame\\Binaries\\Win64", checkGame);
        std::string track = argc > 1 ? argv[1] : "";
        if (track.empty()) {
            std::cout << "Track folder to convert, MX Bikes or MX Simulator (you can drag it onto this window):\n> " << std::flush;
            std::string answer;
            if (!readLine(answer) || answer.empty()) fail("no track folder given");
            track = fs::u8path(answer).string();
        }
        fs::path source = fs::absolute(track).lexically_normal();
        if (!source.has_filename()) source = source.parent_path();
        if (!fs::is_directory(source)) fail("expected an unpacked track folder (packaged and protected tracks are not supported)");

        bool bikes = false;
        for (const auto& entry : fs::directory_iterator(source)) bikes = bikes || lower(entry.path().extension().string()) == ".trh";
        std::cout << "Reading " << source.filename().string() << (bikes ? " (MX Bikes)\n" : " (MX Simulator)\n");
        write(game / "CustomTracks", safeName(source.filename().string()), bikes ? fromMxBikes(source) : fromMxSimulator(source));
        std::cout << "In the game, load any track and press F10 while riding.\n";
    } catch (const std::exception& e) {
        std::cerr << "error: " << e.what() << "\n";
        status = 1;
    }
    pauseBeforeClosing();
    return status;
}
