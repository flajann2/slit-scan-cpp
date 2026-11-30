// Render.h -- a setup made into a video, with no window.
//
//   slitscan render sunset.hal -o sunset.mp4 --duration 30s
//
// The GUI plays a setup in real time: the tick server sets the
// pace, videos are read at their own speed, and whatever cannot
// keep up is dropped. A render cannot work like that. It has to be
// the same video every time, with every frame in it, made as fast
// as the machine allows, and on a machine with no display at all.
//
// So the render keeps a clock of its own. Tick k happens at
// k / fps seconds of that clock, whatever the time of day. On each
// tick it works out the frame each side's gel shows at that moment
// (a video's frame by its own frame rate, a still image as it is),
// with the gel's turning as of that moment, gives them to the
// scanner, has the scanner make the output frame, and waits for it
// to be done before going on. The scanner runs lossless (see
// SlitScan::set_lossless()), and the recorder never drops a frame
// either, so every tick is one frame of the video.
//
// How the gels of a side take turns is GelSelection's way, from the
// rules in Playback.h: a still image until the slit has crossed it,
// a video until it has played through, and gels with no end of
// their own for Playback::endless_gel_seconds. Cameras are live and
// have no place in a render, so a setup with one is refused.
//
// No GTK here: nothing is ever shown, so GTK is never started and
// no display is needed. What the scanner and the recorder have to
// tell comes by way of their Glib dispatchers, which only need the
// main context to be iterated now and then; see drain().
#pragma once

#include <atomic>
#include <cerrno>
#include <cmath>
#include <csignal>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <optional>
#include <string>
#include <vector>

#include <unistd.h>

namespace Render {

  // What the command line asked for. Anything left empty is as the
  // setup, or failing that the user's settings, have it.
  struct Options {
    std::string setup;  // a setup file (.yaml, .yml) or a setup zip (.hal, .zip)
    std::string output; // the video file

    // How long the video is: at most one of these. Neither means
    // default_seconds.
    std::optional<double> seconds;
    std::optional<long long> frames;

    // Scanning done before the first frame of the video, so that it
    // starts with the strips full rather than empty.
    std::optional<double> preroll_seconds;
    std::optional<long long> preroll_frames;

    // the video configuration
    std::optional<double> fps;
    std::optional<int> width;
    std::optional<int> height;
    std::optional<std::string> format; // mp4, mkv, ...
    std::optional<std::string> codec;  // h264, h265, vp9, av1
    std::optional<std::string> effect; // vertical, horizontal

    // the settings
    std::optional<int> slit_width;
    std::optional<int> slit_spacing;
    std::optional<double> perspective_factor;
    std::optional<double> sweep_rate;

    bool force = false; // write over a file that is already there
    bool quiet = false; // say nothing unless something goes wrong
  };

  inline constexpr double default_seconds = 10.0;

  // What the user did wrong, or what could not be done. The words
  // are for the user; main() prints them and exits with 1.
  struct failure : std::runtime_error {
    using std::runtime_error::runtime_error;
  };

  // ---- Ctrl-C finishes the video at the frame it has got to,
  // rather than leaving a file the encoder never closed.

  // the signal that stopped us (SIGINT or SIGTERM), or 0
  inline volatile std::sig_atomic_t interrupted = 0;
  inline void on_interrupt(int signal) { interrupted = signal; }

  // ---- A folder of our own for an unpacked setup zip, gone again
  // when we are.
  class TempFolder {
  public:
    TempFolder() {
      std::string pattern = (std::filesystem::temp_directory_path() / "slitscan-render-XXXXXX").string();
      if (!::mkdtemp(pattern.data()))
        throw failure("Could not make a folder to unpack the setup into: "
                      + std::string(std::strerror(errno)));
      path = pattern;
    }
    ~TempFolder() {
      std::error_code ignore;
      std::filesystem::remove_all(path, ignore);
    }
    TempFolder(const TempFolder&) = delete;
    TempFolder& operator=(const TempFolder&) = delete;

    std::filesystem::path path;
  };

  // ---- A video gel, read frame by frame by the render's clock.
  //
  // The GUI's VideoGelSource reads in a thread at the video's own
  // pace, which is real time. Here the frame for a moment is worked
  // out from that moment: frame floor(t * fps) of the video, t
  // seconds into the gel's turn. Frames that fall between two ticks
  // are skipped over without being decoded into pictures.
  class VideoPlayer {
  public:
    bool open(const std::string& pathname) {
      if (!capture.open(pathname))
        return false;
      fps = capture.get(cv::CAP_PROP_FPS);
      if (!(fps >= 1.0 && fps <= 1000.0))
        fps = 30.0; // as VideoGelSource does
      return true;
    }

    // The frame `elapsed` seconds in, RGB, in `frame`. False once the
    // video has no more frames: it has played through.
    bool advance_to(double elapsed) {
      const long long want = std::max(0LL, static_cast<long long>(std::floor(elapsed * fps + 1e-9)));
      while (position < want) {
        if (!capture.grab())
          return false;
        ++position;
        if (position == want) {
          cv::Mat raw;
          if (!capture.retrieve(raw) || raw.empty())
            return false;
          frame = Gel::CaptureGelSource::to_rgb(raw); // always a fresh Mat
        }
      }
      return !frame.empty();
    }

    // back to the beginning, for another time round
    void rewind() {
      capture.set(cv::CAP_PROP_POS_FRAMES, 0);
      position = -1;
    }

    cv::Mat frame; // RGB; a new Mat for every new frame of the video

  private:
    cv::VideoCapture capture;
    double fps = 30.0;
    long long position = -1; // the frame we have, counted from 0
  };

  // ---- The render.
  class Renderer {
  public:
    explicit Renderer(const Options& options) : opts(options) {}

    int run() {
      load();
      plan();
      if (!opts.quiet)
        announce();

      scanner.set_lossless(true);
      scanner.signal_pass_finished().connect([this](Gel::SlitScan::Side side) {
        side_of(side).turn_over = true;
      });
      scanner.signal_recording_finished().connect([this](const Gel::Recorder::Result& r) {
        result = r;
        recording_closed = true;
      });

      std::signal(SIGINT, on_interrupt);
      std::signal(SIGTERM, on_interrupt);

      const auto wall_start = Gel::time_basis::now();

      // scanning before the video starts, so that it starts full
      for (long long k = 0; k < preroll_ticks && !interrupted; ++k)
        step(k);

      Gel::Recorder::Request request;
      request.pathname = output;
      request.format = video.format;
      request.codec = video.codec;
      request.fps = fps;
      request.size = cv::Size(params_now().width, params_now().height);
      if (!scanner.start_recording(request))
        throw failure("Could not record to " + output
                      + ": it cannot be written, or there is no encoder for "
                      + video.format + ".");
      if (!opts.quiet)
        std::cerr << "Encoding as " << scanner.recording_description() << '\n';

      Progress progress(record_ticks, fps, !opts.quiet);
      long long made = 0;
      for (; made < record_ticks && !interrupted; ++made) {
        step(preroll_ticks + made);
        progress.update(made + 1);
      }
      progress.done();

      // no more frames: the file is closed in the background, and
      // the recorder says when that is done
      scanner.stop_recording();
      while (!recording_closed)
        Glib::MainContext::get_default()->iteration(true);

      const double wall = Gel::seconds_between(wall_start, Gel::time_basis::now());
      return report(made, wall);
    }

  private:
    // ---- the gels

    struct GelEntry {
      Gui::GelAsset::Kind kind;
      std::string path;
      double rotate = 0.0;          // degrees
      double turns_per_second = 0.0;
      bool flip = false;
      cv::Mat image;                // still images: the picture, RGB
    };

    // One side: its gels, and whose turn it is.
    struct Side {
      Gel::SlitScan::Side which;
      std::vector<GelEntry> gels;
      std::size_t index = 0;       // whose turn it is
      unsigned serial = 1;         // goes up with every turn; tells the scanner the gels apart
      Gel::time_stamp started;     // when that turn began
      bool turn_starting = true;   // the turn begins at the next tick
      bool turn_over = false;      // the scanner says the slit has crossed the gel
      VideoPlayer player;          // for a video whose turn it is

      bool empty() const { return gels.empty(); }
      GelEntry& active() { return gels[index % gels.size()]; }
    };

    Side& side_of(Gel::SlitScan::Side which) {
      return which == Gel::SlitScan::Side::Left ? left : right;
    }

    // Reads the setup, unpacking it first if it is a zip, then lays
    // the command line over it, and loads the gels.
    void load() {
      namespace fs = std::filesystem;
      std::string pathname = opts.setup;
      if (!fs::exists(pathname))
        throw failure("There is no " + pathname + ".");

      const auto ext = fs::path(pathname).extension().string();
      if (ext == Gui::SetupArchive::extension || ext == ".zip") {
        unpacked.emplace();
        try {
          pathname = Gui::SetupArchive::unpack_into(opts.setup, unpacked->path);
        } catch (const std::exception& e) {
          throw failure(e.what());
        }
      }

      // the user's own settings, with the setup's laid over them, as
      // when the GUI loads a setup
      std::vector<std::string> notes;
      const auto user_settings = Gui::Config::load(notes);
      Gui::Setup setup;
      try {
        setup = Gui::Setup::load(pathname, notes, user_settings);
      } catch (const std::exception& e) {
        throw failure(e.what());
      }
      if (!opts.quiet)
        for (const auto& note : notes)
          std::cerr << "Note: " << note << '\n';

      settings = setup.settings;
      video = setup.video;
      apply_overrides();

      left.which = Gel::SlitScan::Side::Left;
      right.which = Gel::SlitScan::Side::Right;
      for (auto [entries, side] : {std::pair{&setup.left, &left}, std::pair{&setup.right, &right}})
        for (const auto& entry : *entries)
          side->gels.push_back(load_gel(entry));

      if (left.empty() && right.empty())
        throw failure(opts.setup + " has no gels on either side: there is nothing to scan.");
    }

    GelEntry load_gel(const Gui::Setup::GelEntry& entry) {
      if (entry.kind == Gui::GelAsset::Kind::camera)
        throw failure("The setup has a camera (device " + std::to_string(entry.device)
                      + ") as a gel. A camera is live, and a render is not: "
                        "take it out of the setup, or record it in the GUI instead.");

      GelEntry gel;
      gel.kind = entry.kind;
      gel.path = entry.path;
      gel.rotate = entry.rotate;
      gel.turns_per_second = Gui::GelConfig::revolutions_per_second(entry.rate);
      gel.flip = entry.flip;

      if (!std::filesystem::exists(gel.path))
        throw failure("The gel " + gel.path + " is not there.");

      // Like GelAsset: a picture if it reads as one, else a video.
      // The setup's word for it is not taken on trust.
      cv::Mat picture = cv::imread(gel.path, cv::IMREAD_COLOR);
      if (!picture.empty()) {
        cv::cvtColor(picture, gel.image, cv::COLOR_BGR2RGB);
        gel.kind = Gui::GelAsset::Kind::image;
      } else if (!Gel::VideoGelSource::first_frame(gel.path).empty()) {
        gel.kind = Gui::GelAsset::Kind::video;
      } else {
        throw failure("The gel " + gel.path + " is neither a picture nor a video that can be read.");
      }
      return gel;
    }

    // ---- the command line over the setup

    void apply_overrides() {
      if (opts.fps)    video.frames_per_sec = *opts.fps;
      if (opts.width)  video.res_width = *opts.width;
      if (opts.height) video.res_height = *opts.height;

      if (opts.codec) {
        bool known = false;
        for (auto c : Gui::create_codec_list())
          if (*opts.codec == Gui::Setup::codec_word(c)) { video.codec = c; known = true; }
        if (!known)
          throw failure("Unknown codec \"" + *opts.codec + "\"; it can be " + words_of_codecs() + ".");
      }
      if (opts.effect) {
        bool known = false;
        for (auto e : Gui::create_effect_list())
          if (*opts.effect == Gui::Setup::effect_word(e)) { video.effect = e; known = true; }
        if (!known)
          throw failure("Unknown effect \"" + *opts.effect + "\"; it can be vertical or horizontal.");
      }

      if (opts.slit_width)         settings.slit_width = *opts.slit_width;
      if (opts.slit_spacing)       settings.slit_spacing = *opts.slit_spacing;
      if (opts.perspective_factor) settings.perspective_factor = *opts.perspective_factor;
      if (opts.sweep_rate)         settings.sweep_rate = *opts.sweep_rate;

      // The file and its format. A file named on the command line
      // says what format it is by its extension, unless --format
      // says otherwise; with no extension it gets the format's.
      if (opts.format)
        video.format = check_format(*opts.format);
      if (!opts.output.empty()) {
        std::filesystem::path out = opts.output;
        const std::string ext = lower(out.extension().string());
        if (ext.empty())
          out += "." + video.format;
        else if (!opts.format)
          video.format = check_format(ext.substr(1));
        output = out.string();
      } else {
        std::string note;
        output = Gui::Playback::recording_pathname(video, settings, note);
        if (!note.empty() && !opts.quiet)
          std::cerr << "Note: " << note << '\n';
      }

      if (!(video.frames_per_sec > 0.0 && video.frames_per_sec <= 1000.0))
        throw failure("The frame rate must be more than 0 and at most 1000.");
      if (video.res_width < 2 || video.res_height < 2)
        throw failure("The video must be at least 2 by 2 pixels.");
      if (settings.slit_width < 1)
        throw failure("The slit must be at least 1 pixel wide.");
      if (settings.slit_spacing < 0)
        throw failure("The slit spacing cannot be less than 0.");
      if (settings.perspective_factor < 1.0)
        throw failure("The perspective factor must be at least 1.");

      if (std::filesystem::exists(output) && !opts.force)
        throw failure(output + " is already there. Give --force to write over it, "
                      "or -o for another file.");
    }

    static std::string lower(std::string s) {
      for (auto& c : s) c = char(std::tolower(static_cast<unsigned char>(c)));
      return s;
    }

    static std::string check_format(const std::string& wanted) {
      const std::string format = lower(wanted);
      std::string all;
      for (const char* f : Gui::create_format_list()) {
        if (format == f)
          return format;
        all += (all.empty() ? "" : ", ") + std::string(f);
      }
      throw failure("Slit Scan cannot write " + wanted + " files; it can write " + all + ".");
    }

    static std::string words_of_codecs() {
      std::string all;
      for (auto c : Gui::create_codec_list())
        all += (all.empty() ? "" : ", ") + std::string(Gui::Setup::codec_word(c));
      return all;
    }

    // ---- how long, in ticks

    void plan() {
      fps = Gui::Playback::fps_of(video);
      if (opts.frames)
        record_ticks = *opts.frames;
      else
        record_ticks = std::llround(opts.seconds.value_or(default_seconds) * fps);
      if (opts.preroll_frames)
        preroll_ticks = *opts.preroll_frames;
      else
        preroll_ticks = std::llround(opts.preroll_seconds.value_or(0.0) * fps);
      if (record_ticks < 1)
        throw failure("The video would have no frames: give a longer --duration.");
      if (preroll_ticks < 0)
        throw failure("The preroll cannot be less than nothing.");
    }

    void announce() const {
      std::cerr << std::format("Rendering {} to {}\n", opts.setup, output)
                << std::format("  {}x{} at {:g} fps, {}, {} {}\n"
                               , video.res_width, video.res_height, fps
                               , Gui::Setup::effect_word(video.effect)
                               , Gui::Setup::codec_word(video.codec), video.format)
                << std::format("  {} frames ({})", record_ticks, clock_text(record_ticks / fps));
      if (preroll_ticks > 0)
        std::cerr << std::format(", after {} frames of preroll", preroll_ticks);
      std::cerr << std::format("; {} gel(s) left, {} right\n", left.gels.size(), right.gels.size());
    }

    // ---- the ticks

    // the time of tick k, on the render's own clock
    Gel::time_stamp tick_time(long long k) const {
      return epoch + std::chrono::duration_cast<Gel::time_basis::duration>(
                       std::chrono::duration<double>(double(k) / fps));
    }

    Gel::SlitScan::Params params_now() {
      return Gui::Playback::scan_params(
        settings, video
        , !left.empty()  && left.active().kind  == Gui::GelAsset::Kind::video
        , !right.empty() && right.active().kind == Gui::GelAsset::Kind::video
        , left.gels.size(), right.gels.size());
    }

    // One tick: the frames of the moment to the scanner, one output
    // frame out of it, and whatever the scanner had to say heard.
    void step(long long k) {
      const Gel::time_stamp now = tick_time(k);

      cv::Mat left_frame = frame_for(left, now);
      cv::Mat right_frame = frame_for(right, now);

      scanner.configure(params_now());
      push(left, left_frame, now);
      push(right, right_frame, now);
      scanner.tick(now);

      scanner.wait_idle();
      drain();

      // The slit has crossed a still image: the next gel's turn,
      // from the next tick on.
      for (Side* side : {&left, &right})
        if (side->turn_over) {
          side->turn_over = false;
          next_gel(*side);
        }
    }

    void push(Side& side, const cv::Mat& frame, Gel::time_stamp now) {
      if (frame.empty())
        return;
      const GelEntry& gel = side.active();
      // as GelSource::pose_at(): the spin runs on the clock, from
      // the start of the render, at the gel's own rate
      const double turns = gel.turns_per_second * Gel::seconds_between(epoch, now);
      Gel::Pose pose{std::fmod(gel.rotate + 360.0 * turns, 360.0)
                     , 360.0 * gel.turns_per_second, now, gel.flip};
      scanner.push_frame(side.which, frame, now, side.serial, pose);
    }

    // What the active gel of a side shows at `now`, taking the next
    // gel's turn if this one's is over.
    cv::Mat frame_for(Side& side, Gel::time_stamp now) {
      if (side.empty())
        return {};

      // a few goes at most: each gel of the side once, and then the
      // first again (one that cannot even show its first frame)
      for (std::size_t tries = 0; tries <= side.gels.size(); ++tries) {
        GelEntry& gel = side.active();

        if (side.turn_starting) {
          side.turn_starting = false;
          side.started = now;
          if (gel.kind == Gui::GelAsset::Kind::video) {
            side.player = VideoPlayer{};
            if (!side.player.open(gel.path))
              throw failure("Could not open the video " + gel.path + ".");
          }
        }
        const double elapsed = Gel::seconds_between(side.started, now);

        // a gel with no end of its own has a fixed time
        if (side.gels.size() > 1
            && Gui::Playback::is_endless(gel.kind, settings.sweep_rate)
            && elapsed >= Gui::Playback::endless_gel_seconds) {
          next_gel(side);
          continue;
        }

        if (gel.kind == Gui::GelAsset::Kind::image)
          return gel.image; // always the same Mat: the scanner can tell nothing changed

        if (side.player.advance_to(elapsed))
          return side.player.frame;

        // the video has played through: the next gel's turn, or,
        // if it is the only one, round again from the start
        if (side.gels.size() > 1) {
          next_gel(side);
        } else {
          side.player.rewind();
          side.started = now;
          if (side.player.advance_to(0.0))
            return side.player.frame;
          throw failure("The video " + gel.path + " has no frames that can be read.");
        }
      }
      throw failure("None of the gels on one side can be read.");
    }

    void next_gel(Side& side) {
      if (side.gels.size() <= 1)
        return;
      side.index = (side.index + 1) % side.gels.size();
      ++side.serial;
      side.turn_starting = true;
    }

    // Lets the scanner's and the recorder's dispatchers deliver what
    // they have: the scanner's frames, its word that a gel has been
    // crossed, the recorder's word that the file is closed. Nothing
    // else is listening to the main context.
    static void drain() {
      auto context = Glib::MainContext::get_default();
      while (context->iteration(false)) {}
    }

    // ---- the end

    int report(long long made, double wall) const {
      if (!result.ok) {
        std::cerr << std::format("The encoder ({}) failed; {} may be incomplete. "
                                 "The encoder's own words are above.\n"
                                 , result.how, result.pathname);
        return 1;
      }
      if (result.frames != made) {
        std::cerr << std::format("{} frames were made but {} were written to {}.\n"
                                 , made, result.frames, result.pathname);
        return 1;
      }
      if (interrupted && made == 0) {
        std::cerr << "Stopped before the first frame of the video; no file was written.\n";
        return 130;
      }
      if (interrupted) {
        std::cerr << std::format("Stopped at frame {} of {}; {} has the {} frames ({}) made so far.\n"
                                 , made, record_ticks, result.pathname, made, clock_text(made / fps));
        return 130;
      }
      if (!opts.quiet)
        std::cerr << std::format("Wrote {} frames ({}) to {} in {:.1f} s ({:.1f} frames a second).\n"
                                 , made, clock_text(made / fps), result.pathname
                                 , wall, wall > 0 ? (preroll_ticks + made) / wall : 0.0);
      return 0;
    }

    // mm:ss.mmm, or h:mm:ss.mmm
    static std::string clock_text(double seconds) {
      const long long ms = std::llround(seconds * 1000.0);
      const long long h = ms / 3600000, m = ms / 60000 % 60, s = ms / 1000 % 60, f = ms % 1000;
      return h ? std::format("{}:{:02}:{:02}.{:03}", h, m, s, f)
               : std::format("{:02}:{:02}.{:03}", m, s, f);
    }

    // How far the render has got, on one line that keeps being
    // rewritten -- but only on a terminal; in a log it would be
    // thousands of lines.
    class Progress {
    public:
      Progress(long long total_, double fps_, bool wanted)
        : total(total_), fps(fps_), shown(wanted && ::isatty(STDERR_FILENO)) {}

      void update(long long made) {
        if (!shown)
          return;
        const auto now = Gel::time_basis::now();
        if (made < total && now - last < std::chrono::milliseconds(250))
          return;
        last = now;
        const double wall = Gel::seconds_between(start, now);
        const double rate = wall > 0 ? made / wall : 0.0;
        const double left_s = rate > 0 ? (total - made) / rate : 0.0;
        std::cerr << std::format("\r  frame {}/{}  {:3}%  {}  {:.1f} frames/s  {} to go   "
                                 , made, total, made * 100 / total
                                 , clock_text(made / fps), rate, clock_text(left_s))
                  << std::flush;
      }

      void done() {
        if (shown)
          std::cerr << '\n';
      }

    private:
      long long total;
      double fps;
      bool shown;
      Gel::time_stamp start = Gel::time_basis::now();
      Gel::time_stamp last{};
    };

    const Options& opts;
    std::optional<TempFolder> unpacked;

    Gui::Settings settings;
    Gui::VideoConfig::Configuration video;
    std::string output;
    double fps = 30.0;
    long long record_ticks = 0;
    long long preroll_ticks = 0;

    Side left;
    Side right;

    // The render's clock starts here. Any moment would do; the
    // scanner only ever looks at the time between two ticks.
    const Gel::time_stamp epoch = Gel::time_stamp{} + std::chrono::hours(1);

    Gel::SlitScan scanner;
    Gel::Recorder::Result result;
    bool recording_closed = false;
  };

  // Renders, and returns the exit code: 0 when the video is done,
  // 1 when it could not be.
  //
  // Cut short by Ctrl-C (or SIGTERM), it does not return at all.
  // Once the file is closed and the temporary folder gone, the
  // signal is raised again with its default action, so that we die
  // of it. That is how the shell knows we were interrupted rather
  // than finished: bash goes on to the next command of a script or
  // loop when a program merely exits, even with 130, but stops when
  // the program was killed by the Ctrl-C. Its status is then 130
  // (128 + SIGINT) all the same.
  inline int render(const Options& options) {
    int result = 1;
    try {
      Renderer renderer(options);
      result = renderer.run();
    } catch (const failure& e) {
      std::cerr << "slitscan render: " << e.what() << '\n';
    }
    if (const int signal = interrupted) {
      std::cerr.flush();
      std::signal(signal, SIG_DFL);
      std::raise(signal);
    }
    return result;
  }
}
