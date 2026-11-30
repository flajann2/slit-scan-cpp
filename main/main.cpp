// SlitScan main

#include <main.h>
#include <chrono>
#include <cstdlib>
#include <thread>
#include <Builder.h>
#include <Render.h>
#include "Version.h"

#include <hekate/hekate>

using namespace std;

extern "C" GResource *gresource_get_resource (void);

namespace Gui {
  GResource* resource = nullptr;
  shared_ptr<Gtk::Builder> app_builder;

  shared_ptr<Gtk::Builder> obtain_new_builder() {
    if (!resource)
      resource = gresource_get_resource(); // this loads and "registers" the resouce by way of PFM!

    auto builder = Gtk::Builder::create_from_resource(ss::resource + "slitscan_main.ui");
    builder->add_from_resource(ss::resource + "slitscan_main_settings.ui");
    builder->add_from_resource(ss::resource + "file_gel_select.ui");
    builder->add_from_resource(ss::resource + "gel_config.ui");
    builder->add_from_resource(ss::resource + "video_config.ui");
    return builder;
  }

  shared_ptr<Gtk::Builder> obtain_builder() {
    if (!app_builder) {
      app_builder = obtain_new_builder();
    }
    return app_builder;
  }

  // static and therefore "global" configurations.
  MainSettings::Settings MainSettings::main_settings;
  VideoConfig::Configuration VideoConfig::video_configuration;
}

namespace Gel {
  MasterTickServer MasterTickServer::master_tick_server;
  MasterTickServer& obtain_master_tick_server() { return MasterTickServer::master_tick_server; }
}

// what the process exits with if the tidying up at the end hangs
constexpr int result_when_stuck = 3;

// The GUI, with no command-line arguments of its own: those are all
// hekate's business now (see main()).
static int run_gui(const char* program, bool splash, const std::string& setup) {
  auto& app = SSA::get_ss_app();
  app.set_show_splash(splash);
  if (!setup.empty())
    app.set_setup_to_open(std::filesystem::absolute(setup).string());

  const char* argv[] = {program, nullptr};
  const int result = app.run(1, const_cast<char**>(argv));

  // The window is closed. What remains is tidying up: stopping the
  // threads, closing the camera, finishing a recording. All of
  // that normally takes a moment. But should any of it get stuck,
  // the process must not live on with no window to show for it,
  // so it is given ten seconds and then shown the door.
  std::thread([] {
    std::this_thread::sleep_for(std::chrono::seconds(10));
    std::cerr << "SlitScan: still tidying up ten seconds after the window "
                 "closed; leaving anyway." << std::endl;
    std::_Exit(result_when_stuck);
  }).detach();

  return result;
}

// A length of time from the command line, as hekate's unitary
// option gives it: 30, 30s, 1500ms, 2m, 1h, or 900f for frames.
// Exactly one of seconds and frames is set.
static void read_length(const hekate::cmd& c, std::string_view option
                        , std::optional<double>& seconds
                        , std::optional<long long>& frames) {
  const auto length = c.unitary(option);
  if (!length)
    return;
  const double v = length->value;
  const std::string& unit = length->unit;
  if (v < 0)
    throw Render::failure(std::format("{} cannot be negative.", option));
  if (unit == "f" || unit == "frames") {
    if (v != std::floor(v))
      throw Render::failure(std::format("{} in frames must be a whole number.", option));
    frames = static_cast<long long>(v);
  }
  else if (unit.empty() || unit == "s")  seconds = v;
  else if (unit == "ms")                 seconds = v / 1000.0;
  else if (unit == "m" || unit == "min") seconds = v * 60.0;
  else if (unit == "h")                  seconds = v * 3600.0;
  else
    throw Render::failure(std::format("{}: '{}' is not a unit of time; use s, ms, m, h, "
                                      "or f for frames.", option, unit));
}

// WIDTHxHEIGHT, as 1920x1080
static void read_size(const std::string& text, std::optional<int>& width, std::optional<int>& height) {
  int w = 0, h = 0;
  char x = 0, extra = 0;
  if (std::sscanf(text.c_str(), "%d%c%d%c", &w, &x, &h, &extra) != 3 || (x != 'x' && x != 'X'))
    throw Render::failure("--size wants WIDTHxHEIGHT, as 1920x1080, not '" + text + "'.");
  width = w;
  height = h;
}

static std::optional<int> whole(const hekate::cmd& c, std::string_view option) {
  const auto v = c.number(option);
  if (!v)
    return {};
  if (*v != std::floor(*v))
    throw Render::failure(std::format("{} must be a whole number.", option));
  return static_cast<int>(*v);
}

static int render_command(const hekate::cmd& c) {
  Render::Options o;
  try {
    o.setup = c.params(0).front();
    o.output = c.value("--output").value_or("");
    read_length(c, "--duration", o.seconds, o.frames);
    read_length(c, "--preroll", o.preroll_seconds, o.preroll_frames);
    o.fps = c.number("--fps");
    if (auto size = c.value("--size"))
      read_size(*size, o.width, o.height);
    o.format = c.value("--format");
    o.codec  = c.value("--codec");
    o.effect = c.value("--effect");
    o.slit_width   = whole(c, "--slit-width");
    o.slit_spacing = whole(c, "--slit-spacing");
    o.perspective_factor = c.number("--perspective");
    o.sweep_rate = c.number("--sweep-rate");
    o.force = c.flag("--force");
    o.quiet = c.flag("--quiet");
  } catch (const Render::failure& e) {
    std::cerr << "slitscan render: " << e.what() << '\n'
              << "Try 'slitscan render --help' for more information.\n";
    return 2;
  }
  return Render::render(o);
}

int main(int argc, char* argv[]) {
  using namespace hekate;
  const char* program = argc > 0 ? argv[0] : "slitscan";
  bool done = false; // --version has been answered; nothing more to do

  cli app("slitscan", [&](cmd& c) {
    c << about("Slit Scan: the slit-scan effect of 2001's Stargate, live or "
               "rendered. With no command, opens the window; a setup given "
               "is opened in it.")
      << opt<type::flag>("-V", "--version", "Show the version and exit")
      << opt<type::flag>("--splash", "Show the splash screen at the start (the default)")
      << param<type::string, 0, 1>("setup", "A setup (.yaml) or setup zip (.hal) to open")

      << cmd("render", [&](cmd& c) {
           c << about("Make a video of a setup, with no window. Images and "
                      "videos as gels; cameras cannot be rendered. Lengths "
                      "take a unit: 30s, 1500ms, 2m, or 900f for frames.")
             << param<type::string, 1, 1>("setup", "The setup (.yaml) or setup zip (.hal)")
             << opt<type::string>("-o", "--output", "The video file (default: as the setup or your settings say)")
             << opt<type::unitary>("-d", "--duration", "How long the video is (default: 10s)")
             << opt<type::unitary>("--preroll", "Scanning before the video starts, so it starts full")
             << opt<type::numeric>("-r", "--fps", "Frames per second")
             << opt<type::string>("-s", "--size", "WIDTHxHEIGHT, as 1920x1080")
             << opt<type::string>("--format", "mp4, avi, mov, webm, mkv or ogg (default: from --output)")
             << opt<type::string>("--codec", "h264, h265, vp9 or av1")
             << opt<type::string>("--effect", "vertical or horizontal")
             << opt<type::numeric>("--slit-width", "Width of each slit, in pixels")
             << opt<type::numeric>("--slit-spacing", "Blank pixels between slits")
             << opt<type::numeric>("--perspective", "Magnification at the outer edge")
             << opt<type::numeric>("--sweep-rate", "Sweep across still gels, in gel widths per second")
             << opt<type::flag>("-f", "--force", "Write over the video file if it is there")
             << opt<type::flag>("-q", "--quiet", "Say nothing unless something goes wrong")
             << [&](cmd& c) { return done ? 0 : render_command(c); };
         })

      << [&](cmd& c) {
           if (c.flag("--version")) {
             std::cout << "slitscan " << App::version << '\n';
             done = true;
             return 0;
           }
           if (c.selected())
             return 0; // a command: its own callback does the work
           const auto& setup = c.params(0);
           const bool splash = !c.has("--splash") || c.flag("--splash");
           return run_gui(program, splash, setup.empty() ? "" : setup.front());
         };
  });

  return app(argc, argv);
}
