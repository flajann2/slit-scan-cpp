// Playback.h -- the rules of playing a setup, wherever it is played.
//
// The GUI plays a setup in real time, with the tick server setting
// the pace (GelSelection). A render plays it with no window, on a
// clock of its own, as fast as the machine can go (Render.h). Both
// must make the same video from the same setup, so the rules they
// share live here, and nowhere else:
//
//   + what the scanner is to do, from the settings, the video
//     configuration and the gels on each side;
//   + how the gels of a side take turns;
//   + the frame rate, and where a recording goes by default.
#pragma once

#include <string>

namespace Gui::Playback {

  // A gel with no end of its own -- a camera, or a still image the
  // slit does not sweep across -- has this many seconds as its turn.
  inline constexpr double endless_gel_seconds = 10.0;

  // Does a gel of this kind go on for ever, as far as taking turns
  // goes? Videos end when they have played through, and still
  // images when the slit has crossed them, if it sweeps at all.
  inline bool is_endless(GelAsset::Kind kind, double sweep_rate) {
    switch (kind) {
    case GelAsset::Kind::camera: return true;
    case GelAsset::Kind::video:  return false;
    default:                     return sweep_rate == 0.0;
    }
  }

  // The frame rate of the video, and of the ticks that make it.
  inline double fps_of(const VideoConfig::Configuration& vc) {
    return (vc.frames_per_sec > 0.0) ? vc.frames_per_sec : 30.0;
  }

  // What the scanner should be doing.
  //
  // `moving_left` and `moving_right`: is the gel whose turn it is
  // on that side one that moves by itself (a video or a camera)?
  // The slit sweeps across still images and holds still for those.
  //
  // `count_left` and `count_right`: how many gels each side has.
  // With several, the slit crosses each one once and then it is the
  // next one's turn.
  inline Gel::SlitScan::Params scan_params(const MainSettings::Settings& ms
                                           , const VideoConfig::Configuration& vc
                                           , bool moving_left, bool moving_right
                                           , std::size_t count_left, std::size_t count_right) {
    Gel::SlitScan::Params params;
    params.width  = vc.res_width;
    params.height = vc.res_height;
    params.effect = vc.effect;
    params.slit_width   = ms.slit_width;
    params.slit_spacing = ms.slit_spacing;
    params.perspective_factor = ms.perspective_factor;
    params.sweep_rate = ms.sweep_rate;
    params.sweep_left  = !moving_left;
    params.sweep_right = !moving_right;
    params.sequence_left  = count_left > 1;
    params.sequence_right = count_right > 1;
    return params;
  }

  // Where a recording goes when nothing more is said: the path from
  // the video configuration if there is one, and otherwise a new
  // file, named for the time, in the folder from the settings (the
  // user's Videos folder unless another was chosen). Anything worth
  // telling the user about the folder is put in `note`.
  inline std::string recording_pathname(const VideoConfig::Configuration& vc
                                        , const MainSettings::Settings& ms
                                        , std::string& note) {
    if (!vc.pathnname.empty())
      return vc.pathnname;

    const std::string dir = Paths::video_folder(ms.video_folder, note);
    const auto stamp = Glib::DateTime::create_now_local().format("%Y%m%d-%H%M%S");
    return Glib::build_filename(dir, "slitscan-" + stamp.raw() + "." + vc.format);
  }
}
