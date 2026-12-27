// mtgconvert: turns an unpacked MX Bikes or MX Simulator track folder into the files the
// Motocross The Game mod reads, under the project's Mods folder.
//
// The ground, its picture, the objects, the start and the race line.
#include <iostream>

#include "assets.hpp"
#include "common.hpp"
#include "config.hpp"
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

const Quality& askQuality()
{
    std::cout << "Quality:\n  1) original (default)\n  2) high\n  3) medium\n  4) low\n";
    std::string answer;
    for (;;) {
        std::cout << "Choose 1-4 [1]: " << std::flush;
        if (!readLine(answer) || answer.empty()) return QUALITIES[0];
        for (int i = 0; i < 4; ++i)
            if (lower(answer) == QUALITIES[i].name || answer == std::to_string(i + 1)) return QUALITIES[i];
    }
}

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
    std::string location, description; // for the game's loading screen
    Image preview;                     // likewise; the ground picture stands in if there is none
};

// A picture for the loading screen: at most 1024 wide, and opaque.
Image previewPicture(Image picture)
{
    if (picture.pixels.empty()) return picture;
    if (picture.width > 1024) picture = resize(picture, 1024, std::max(1, picture.height * 1024 / picture.width));
    for (size_t i = 0; i + 3 < picture.pixels.size(); i += 4) {
        const int alpha = picture.pixels[i + 3];
        for (int c = 0; c < 3; ++c) picture.pixels[i + c] = static_cast<uint8_t>((picture.pixels[i + c] * alpha + 34 * (255 - alpha)) / 255);
        picture.pixels[i + 3] = 255;
    }
    return picture;
}

// Heights on a square grid, resampled from a source covering `sizeX` x `sizeY` centimetres.
template <class Height>
void resample(Ground& out, double sizeX, double sizeY, int sourceWidth, int sourceHeight, Height height)
{
    out.size = std::max(sizeX, sizeY);
    out.samples = std::min(MAX_SAMPLES, std::max(sourceWidth, sourceHeight));
    out.heights.resize(static_cast<size_t>(out.samples) * out.samples);
    // A source grid finer than ours is averaged over each new cell. Picking single points out of it
    // instead keeps every other wrinkle at full height, which rides and looks rough.
    const double stepX = out.size / (out.samples - 1) / sizeX * (sourceWidth - 1); // source cells per cell
    const double stepY = out.size / (out.samples - 1) / sizeY * (sourceHeight - 1);
    auto at = [&](double x, double y) {
        x = std::clamp(x, 0.0, sourceWidth - 1.0);
        y = std::clamp(y, 0.0, sourceHeight - 1.0);
        const int x0 = static_cast<int>(x), y0 = static_cast<int>(y);
        const int x1 = std::min(x0 + 1, sourceWidth - 1), y1 = std::min(y0 + 1, sourceHeight - 1);
        const double tx = x - x0, ty = y - y0;
        return (height(x0, y0) * (1 - tx) + height(x1, y0) * tx) * (1 - ty) + (height(x0, y1) * (1 - tx) + height(x1, y1) * tx) * ty;
    };
    const int reachX = stepX > 1.001 ? static_cast<int>(std::ceil(stepX)) - 1 : 0;
    const int reachY = stepY > 1.001 ? static_cast<int>(std::ceil(stepY)) - 1 : 0;
    for (int row = 0; row < out.samples; ++row)
        for (int col = 0; col < out.samples; ++col) {
            double sum = 0, total = 0;
            for (int dy = -reachY; dy <= reachY; ++dy)
                for (int dx = -reachX; dx <= reachX; ++dx) {
                    const double weight = (reachX + 1 - std::abs(dx)) * (reachY + 1 - std::abs(dy));
                    sum += weight * at(col * stepX + dx, row * stepY + dy);
                    total += weight;
                }
            out.heights[static_cast<size_t>(row) * out.samples + col] = static_cast<float>(sum / total);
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
    out.location = "MX Simulator";
    out.description = "Converted from MX Simulator.";
    out.preview = previewPicture(readPicture(folder / "map.png"));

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
        if (const Block* ui = config.block("ui")) {
            out.location = ui->text("location");
            const std::string author = ui->text("author");
            out.description = author.empty() ? "" : "By " + author + ". ";
            for (const char* key : {"pic_info", "pic"}) {
                const std::string file = ui->text(key);
                if (out.preview.pixels.empty() && !file.empty()) out.preview = previewPicture(readPicture(findInTrack(folder, file)));
            }
        }
    }
    if (out.location.empty()) out.location = "MX Bikes";
    out.description += "Converted from MX Bikes.";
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
    writeText(folder / "track.txt", "title=" + (ground.title.empty() ? name : ground.title) + "\nlocation=" + ground.location
                                        + "\ndescription=" + ground.description + "\n" + text);
    fs::remove(folder / "preview.png");
    if (!ground.preview.pixels.empty()) {
        std::vector<unsigned char> png;
        if (unsigned error = lodepng::encode(png, ground.preview.pixels, ground.preview.width, ground.preview.height, LCT_RGBA, 8))
            fail(lodepng_error_text(error));
        writeBytes(folder / "preview.png", png.data(), png.size());
    }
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
    writeText(tracks / "current.txt", name + "\n"); // the track the mod loads
    std::cout << "Ground: " << ground.samples << " x " << ground.samples << " points over " << ground.size / 100 << " m\n"
              << "Wrote " << folder.string() << "\n";
}

// The project's Mods folder (found from where the converter was built), or one beside the converter.
fs::path modsFolder()
{
    std::error_code error;
    for (fs::path folder = exeFolder(); folder != folder.parent_path(); folder = folder.parent_path())
        if (fs::is_regular_file(folder / "install.ps1", error)) return folder / "Mods";
    return exeFolder() / "Mods";
}

} // namespace

int main(int argc, char** argv)
{
    int status = 0;
    try {
        const fs::path mods = modsFolder();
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
        const Quality& quality = askQuality();
        const std::string name = safeName(source.filename().string());
        const fs::path target = mods / name;
        fs::create_directories(target);
        write(mods, name, bikes ? fromMxBikes(source, quality, target) : fromMxSimulator(source, quality, target));
        std::cout << "Restart the game, then pick the track under Mods.\n";
    } catch (const std::exception& e) {
        std::cerr << "error: " << e.what() << "\n";
        status = 1;
    }
    pauseBeforeClosing();
    return status;
}
