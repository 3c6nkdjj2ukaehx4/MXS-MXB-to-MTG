// mtgconvert: turns an MX Bikes or MX Simulator track folder into the files the Motocross The Game
// mod reads: the ground, its picture, the objects, the start and the race line. The mod runs it.
//
//   mtgconvert --list <Mods>                   one line per track: folder, title, name in the cache
//   mtgconvert --convert <track> <cache>       converts, unless the cache is already up to date
#include <iostream>

#include "assets.hpp"
#include "common.hpp"
#include "ground.hpp"
#include "mxb.hpp"
#include "mxs.hpp"

namespace {

constexpr int MAX_SAMPLES = 1025; // a side of the grid handed to the game

// The ground in the mod's own terms: centimetres, x east, y south, z up. Unreal's axes are
// left-handed, so this keeps the track the right way round.
// How much picture detail to keep.
struct Quality {
    const char* name;
    int texture; // largest object picture side, 0: as in the source
    int ground;  // pixels across the ground picture
};
const Quality QUALITIES[] = {{"original", 0, 8192}, {"high", 2048, 4096}, {"medium", 1024, 4096}, {"low", 512, 2048}};

struct Ground {
    std::string title;
    int samples = 0;                 // per side, rows from north to south
    double size = 0;                 // width of the square
    std::vector<float> heights;      // samples x samples
    double startX = 0, startY = 0;   // middle of the start gate
    double startYaw = 0;             // degrees from east towards south, the way the riders face
    Image picture;                   // seen from above, covering the same square
    std::vector<Vec2> lap, start;    // the race line, x east and y south: the lap from the finish line, and the way there from the gate
    double width = 1000;             // of the track at the finish line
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

Ground fromMxSimulator(const fs::path& folder, const Quality& quality, const fs::path& target)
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
    out.picture = groundFromTiles(track, folder, quality.ground);

    // The race line runs through the checkpoints; a lap ends on the last one.
    auto at = [&](int gate) { return Vec2{track.checkpoints[gate].x * CM, track.checkpoints[gate].z * CM}; };
    if (track.normalLap.size() > 1) {
        const int finish = track.normalLap.back();
        out.width = track.checkpoints[finish].width * CM;
        out.lap.push_back(at(finish));
        for (size_t i = 0; i + 1 < track.normalLap.size(); ++i) out.lap.push_back(at(track.normalLap[i]));
        out.start.push_back({out.startX, out.startY});
        for (int gate : track.firstLap) {
            out.start.push_back(at(gate));
            if (std::find(track.normalLap.begin(), track.normalLap.end(), gate) != track.normalLap.end()) break;
        }
    }

    Assets assets(target, quality.texture);
    assets.fromMxSimulator(track, folder);
    assets.finish();
    return out;
}

Ground fromMxBikes(const fs::path& folder, const Quality& quality, const fs::path& target)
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
    // Lines are measured in metres with z north; sample them every few metres.
    auto south = [&](Vec2 p) { return Vec2{p.x * 100, (terrain.sizeZ - p.z) * 100}; };
    if (!terrain.centerlines.empty()) {
        const Centerline& line = terrain.centerlines[0];
        double finish = 0;
        if (!rdf.empty()) {
            const Block race = parseConfig(readText(rdf));
            if (const Block* f = race.block("finish_line")) {
                finish = f->number("long");
                out.width = std::max(f->number("right", 5) - f->number("left", -5), 4.0) * 100;
            }
        }
        const double total = line.length();
        const int count = std::max(8, static_cast<int>(total / 8));
        for (int i = 0; i < count; ++i) out.lap.push_back(south(line.at(std::fmod(finish + total * i / count, total)).position));
        if (terrain.centerlines.size() > 1) {
            const Centerline& straight = terrain.centerlines[1];
            const int steps = std::max(2, static_cast<int>(straight.length() / 8));
            for (int i = 0; i <= steps; ++i) out.start.push_back(south(straight.at(straight.length() * i / steps).position));
        }
    }

    if (!map.empty()) {
        const MapFile scene = MapReader::read(map);
        out.picture = groundFromMap(scene, out.size / 100, quality.ground);
        Assets assets(target, quality.texture);
        assets.fromMap(scene, terrain.sizeZ);
        assets.finish();
    }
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
    char point[96];
    std::snprintf(point, sizeof(point), "width %.1f\n", ground.width);
    std::string line = point;
    for (const auto& [key, points] : {std::pair<const char*, const std::vector<Vec2>&>{"lap", ground.lap}, {"start", ground.start}})
        for (const Vec2& p : points) {
            std::snprintf(point, sizeof(point), "%s %.1f %.1f\n", key, p.x, p.z);
            line += point;
        }
    writeText(folder / "line.txt", line);
    std::cout << "Ground: " << ground.samples << " x " << ground.samples << " points over " << ground.size / 100 << " m\n"
              << "Wrote " << folder.string() << "\n";
}

// Raised whenever the files written here change, so that cached tracks are converted again.
constexpr int FORMAT = 1;

bool isBikes(const fs::path& folder)
{
    for (const auto& entry : fs::directory_iterator(folder))
        if (lower(entry.path().extension().string()) == ".trh") return true;
    return false;
}

std::string trackTitle(const fs::path& folder, bool bikes)
{
    std::string title;
    if (bikes) {
        for (const auto& entry : fs::directory_iterator(folder))
            if (lower(entry.path().extension().string()) == ".ini" && lower(entry.path().filename().string()) != "params.ini") {
                const Block config = parseConfig(readText(entry.path()));
                if (const Block* info = config.block("info")) title = info->text("name");
            }
    } else if (fs::is_regular_file(folder / "desc")) {
        title = readText(folder / "desc");
        title = title.substr(0, title.find('\n'));
    }
    while (!title.empty() && (title.back() == '\r' || title.back() == ' ')) title.pop_back();
    std::replace(title.begin(), title.end(), '\t', ' ');
    return title.empty() ? folder.filename().string() : title;
}

// Differs when the source track or the quality does.
std::string signature(const fs::path& source, const Quality& quality)
{
    uintmax_t files = 0, bytes = 0;
    long long newest = 0;
    for (const auto& entry : fs::recursive_directory_iterator(source)) {
        if (!entry.is_regular_file()) continue;
        ++files;
        bytes += entry.file_size();
        newest = std::max(newest, static_cast<long long>(entry.last_write_time().time_since_epoch().count()));
    }
    return std::to_string(FORMAT) + " " + quality.name + " " + std::to_string(files) + " " + std::to_string(bytes) + " "
           + std::to_string(newest) + "\n";
}

// "original" unless quality.txt in the Mods folder names another.
const Quality& chosenQuality(const fs::path& mods)
{
    if (fs::is_regular_file(mods / "quality.txt")) {
        const std::string text = lower(readText(mods / "quality.txt"));
        for (const Quality& quality : QUALITIES)
            if (text.rfind(quality.name, 0) == 0) return quality;
    }
    return QUALITIES[0];
}

void list(const fs::path& mods)
{
    for (const auto& entry : fs::directory_iterator(mods)) {
        try {
            if (!entry.is_directory()) continue;
            const bool bikes = isBikes(entry.path());
            if (!bikes && !fs::is_regular_file(entry.path() / "terrain.hf")) continue;
            const std::string folder = entry.path().filename().string();
            std::cout << folder << '\t' << trackTitle(entry.path(), bikes) << '\t' << safeName(folder) << '\n';
        } catch (const std::exception& e) {
            std::cerr << "skipped a folder: " << e.what() << "\n";
        }
    }
}

void convert(const fs::path& source, const fs::path& cache)
{
    const Quality& quality = chosenQuality(source.parent_path());
    const std::string name = safeName(source.filename().string());
    const fs::path target = cache / name;
    const std::string stamp = signature(source, quality);
    if (fs::is_regular_file(target / "source.txt") && readText(target / "source.txt") == stamp) {
        std::cout << "up to date\n";
        return;
    }
    // Shown in the console window; the ordinary output goes to the mod's log.
    std::cerr << "Converting " << source.filename().string() << " for Motocross The Game.\nPlease wait...\n";
    fs::create_directories(target);
    fs::remove(target / "source.txt");
    fs::remove_all(target / "assets");
    write(cache, name, isBikes(source) ? fromMxBikes(source, quality, target) : fromMxSimulator(source, quality, target));
    writeText(target / "source.txt", stamp);
}

} // namespace

int main(int argc, char** argv)
{
    try {
        const std::string command = argc > 1 ? argv[1] : "";
        if (command == "--list" && argc == 3) {
            list(fs::path(argv[2]));
        } else if (command == "--convert" && argc == 4) {
            convert(fs::path(argv[2]).lexically_normal(), fs::path(argv[3]));
        } else {
            std::cout << "Nothing to run by hand: put track folders in the Mods folder and start the game.\n"
                         "Press Enter to close." << std::flush;
            std::cin.get();
        }
        return 0;
    } catch (const std::exception& e) {
        std::cout << "error: " << e.what() << "\n";
        std::cerr << "error: " << e.what() << "\n";
        return 1;
    }
}
