![img](/docs/images/promo.webp)


# Introduction

Slit Scan makes moving slit-scan images: the streaming tunnels of light made famous by the Stargate sequence in *2001: A Space Odyssey*, and later by the title sequences of *Doctor Who*.

In 1968 Douglas Trumbull made the Stargate with a camera, a motorised rig and a narrow slit, exposing one frame at a time over long minutes. Slit Scan does the same thing digitally and live. You give it pictures, which it calls *gels*, and it pulls a thin slit across them, frame after frame, and builds those slivers into a picture that streams out of the centre of the screen towards you.

Gels can be still images, videos, or a live camera. You can watch the result as it is made, record it to a video file, save the whole setup to come back to later, and share it, gels and all, with someone else.

What it is for:

-   *Music visuals*: footage for music videos, live sets and VJ performances.
-   *Title sequences and motion graphics*: openings, transitions and backgrounds with that hand-made 1960s look.
-   *Experimenting*: feed it anything, a painting, a texture, your own face on a webcam, and see what comes out.


## Platform support

Slit Scan is currently supported on **Linux**. Support for **macOS** and **Windows** is forthcoming.


# Contents

-   [How a slit scan is made](#how-a-slit-scan-is-made)
-   [Features](#features)
-   [Installing](#installing)
-   [Building](#building)
-   [Using Slit Scan](#using-slit-scan)
-   [Setups: saving and sharing](#setups-saving-and-sharing)
-   [Troubleshooting](#troubleshooting)
-   [For developers](#for-developers)
-   [Roadmap](#roadmap)
-   [Credits, Copyright, License](#credits-copyright-license)


<a id="how-a-slit-scan-is-made"></a>

# How a slit scan is made

![img](/docs/images/how-it-works.png)

1.  **The gel.** A narrow slit sweeps slowly across the gel. Every tick (30 times a second, or whatever frame rate you choose), the slit cuts a thin sliver from the gel.
2.  **The strip.** Each new sliver goes in at the left edge of a strip, and everything already there moves along to the right. The strip is a record of what the slit has seen over time, newest first.
3.  **Perspective.** The strip is stretched so that its newest edge stays its own height while its oldest edge becomes many times taller (the *perspective factor*). Old slivers loom towards you.
4.  **Mirrored.** A mirror image of that makes the other half. The two halves meet in the middle, where the newest slivers appear, and the picture streams outwards from there as time goes on.

With gels on both sides, each half has its own gel. The **horizontal** slit scan is the same thing turned on its side: the halves are the top and the bottom, and they meet along a line across the middle.

![img](/docs/images/scan-horizontal.jpg)

*A horizontal slit scan: the top half from one gel, the bottom half from another.*


<a id="features"></a>

# Features

-   **Vertical and horizontal slit scans**, switchable while playing.
-   **Three kinds of gel**: still images (JPEG, PNG, GIF, WebP), videos (anything FFmpeg can read) and a live camera.
-   **Any number of gels on each side**, taking turns in order and starting over at the top. Drag them to reorder them, or across to the other side; remove them with a click.
-   **Per-gel rotation, spin and flip**, with a live, spinning preview.
-   **Smooth, anti-aliased output**: the slit and the perspective are filtered, so fine detail streams without jaggies or shimmer. A spinning gel is turned slit by slit, each at the angle of its own moment, so it streams out in smooth curves and not in steps.
-   **Live control**: slit width, spacing, perspective and sweep speed take effect while the scan is playing.
-   **A time counter** that shows where each frame is in the video, to the millisecond.
-   **Recording** to MP4, MKV, MOV, WebM, AVI or Ogg, in H.264, H.265, VP9 or AV1, at resolutions up to 7680 × 4320.
-   **Setups** saved as plain, readable YAML files.
-   **Sharing**: export a setup and all its gels as one `.hal` file, and import someone else's with one click.
-   **Plays well with tiling window managers**: dialogs are made to float under Hyprland, Sway and the like.


<a id="installing"></a>

# Installing


## Arch Linux (AUR)

```shell
aura -A slit-scan
```

Or for the pre-built binary:

```shell
aura -A slit-scan-bin
```

Or with any other AUR helper, or by hand with `makepkg`.


## Flatpak

Until Slit Scan is on Flathub, build the Flatpak from the source (see [packaging/README.org](/packaging/README.org)):

```shell
make flatpak flatpak-run
```

That needs `flatpak` and `flatpak-builder`, and the GNOME runtime and SDK the manifest asks for; on Arch, `make flatpak-deps` installs all of it in one go. The first build compiles the C++ GTK bindings, the video encoders, FFmpeg and OpenCV, so it takes a while; later builds rebuild only what changed.

The Flatpak carries its own FFmpeg, with all four recording formats. Its settings are kept apart from a distribution package's, under `~/.var/app/de.atomlogik.SlitScan/`.


<a id="building"></a>

# Building


## Requirements

| What                | Needed for                           |
|------------------- |------------------------------------ |
| A C++23 compiler    | building (Clang, or GCC 14 or newer) |
| CMake 3.28 or newer | building                             |
| Ninja (or Make)     | building                             |
| gtkmm 4             | the user interface                   |
| OpenCV 4 or 5       | images, videos, cameras              |
| yaml-cpp            | setup files                          |
| libzip              | sharing setups (`.hal` files)        |
| FreeType, GLib      | text, resources                      |
| FFmpeg              | recording (strongly recommended)     |
| Hekate 0.3 or newer | the command line (or the submodule)  |
| Cambalache          | only for changing the UI design      |

On Arch Linux:

```shell
sudo pacman -S clang cmake ninja gtkmm-4.0 opencv yaml-cpp libzip ffmpeg
aura -A hekate
```

`make deps` does the same through [aura](https://github.com/fosskers/aura), if you have it.

Other distributions have the same libraries under their own package names, usually with `-dev` or `-devel` on the end.

FFmpeg is used at run time, not when building. Without it Slit Scan still records, through OpenCV's own video writer, but with fewer codecs and no control over encoding speed (see [Recording](#recording)).


## Build and run

The command-line parser, [Hekate](https://github.com/flajann2/hekate), is header-only. On Arch it is in the AUR (`hekate`, or `hekate-git`), and CMake uses it when it is installed. Elsewhere it comes from the git submodule in `third_party/hekate`: clone with `--recurse-submodules`, or fetch it in a clone you already have:

```shell
git submodule update --init
```

`-DSLITSCAN_HEKATE=SYSTEM` insists on the installed Hekate (the AUR packages build this way), and `-DSLITSCAN_HEKATE=BUNDLED` on the submodule; the default, `AUTO`, takes the installed one if it is there.

Then:

```shell
cmake -S . -B build -GNinja -DCMAKE_EXPORT_COMPILE_COMMANDS=ON
ninja -C build
./build/main/slitscan
```

The compiler is CMake's default; add `-DCMAKE_CXX_COMPILER=clang++` for Clang. Without `CMAKE_BUILD_TYPE` the build is a Debug build.

| Option                         | Default | What it does                                    |
|------------------------------ |------- |----------------------------------------------- |
| `-DENABLE_PLAYGROUND=OFF`      | `ON`    | Leaves out the experiments in `playground/`     |
| `-DSLITSCAN_REGENERATE_UI=OFF` | `ON`    | Never runs Cambalache; uses the committed files |
| `-DCAMBALACHE=/path/to/it`     |         | Where Cambalache is, if not the Flatpak         |

To install system-wide (the program, its desktop entry, AppStream metadata and icon):

```shell
cmake -S . -B build -GNinja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr -DENABLE_PLAYGROUND=OFF
ninja -C build
sudo cmake --install build
```


## About the UI files

The window and dialogs are designed in [Cambalache](https://gitlab.gnome.org/jpu/cambalache). The project file is `gui/ui/slitscan_main.cmb`; the `.ui` files beside it, and `resources.c`, are generated from it and are committed too, so an ordinary build does not need Cambalache at all.

If a `.ui` file is newer than `resources.c`, whether Cambalache wrote it or it was edited by hand, the build compiles the resource again; that takes only `glib-compile-resources`, which comes with GLib.

If the `.cmb` file is newer than the files made from it, the build runs Cambalache to regenerate them. It expects the Flatpak version:

```shell
flatpak install flathub ar.xjuan.Cambalache
```

Its location is the `CAMBALACHE` cache variable. If you have not changed the design, and the build tries to run Cambalache anyway (after a checkout or patch has given the `.cmb` a newer time), make the generated files newer instead:

```shell
touch gui/ui/*.ui gui/ui/resources.c
```


## Command line

With no command, `slitscan` opens the window. A setup named on the command line is opened in it: a `.yaml` is loaded, as Load does, and a `.hal` is imported, as Import does.

```shell
slitscan
slitscan --no-splash sunset.hal
```

| Option            | What it does                    |
|----------------- |------------------------------- |
| `--no-splash`     | Start without the splash screen |
| `-V`, `--version` | Show the version                |
| `-h`, `--help`    | List the options and commands   |

`slitscan render` makes a video of a setup with no window (see [Rendering](#rendering)); `slitscan render --help` lists its options.

![img](/docs/images/splash.png)

*The splash screen. It goes after fifteen seconds, or at once on a click, on a key, or when you go to the window behind it.*


<a id="using-slit-scan"></a>

# Using Slit Scan


## Quick start

1.  Click **Left Gel Load** and choose an image or a video.
2.  Click **PLAY**. The slit scan streams out of the centre of the picture. With a gel on one side only, it is mirrored to fill both.
3.  Add a gel with **Right Gel Load** to give the other half a picture of its own.
4.  Open **Settings** and try a different **Perspective Factor** or **Slit Sweep Rate** while it plays.
5.  Click **REC** to record, and **REC** again to finish the file.


## The main window

![img](/docs/images/main-window.png)

-   **Across the top**: Load, Save, Save as, Import, Export, New and Settings. See [Setups: saving and sharing](#setups-saving-and-sharing) and [Settings](#settings).
-   **Left and right**: the gels of each side, with the buttons to add them.
-   **In the middle**: the slit scan, scaled to fit the window. It is made, and recorded, at the resolution set in Video Setup.
-   **Above the slit scan**: the time counter, as minutes, seconds and milliseconds (`mm:ss:nnn`). It says where the frame on show is in the run, counted in frames at the frame rate of Video Setup, and not by the clock: it stands still while PLAY is off, and RESTART and New set it back to zero. In a recording started at the beginning of the run, it is the frame's time in the file.
-   **Along the bottom**:
    -   **PLAY** starts the scan, and stops it when clicked again.
    -   **RESTART** starts the scan over from the beginning: the picture goes black, each side goes back to its first gel, videos rewind, and spinning gels return to where they started. If PLAY is on it goes straight on playing; if not, it is ready to.
    -   **Video Setup** opens the [Video Setup](#video-setup) dialog.
    -   **REC** records; see [Recording](#recording).


## Gels


### Adding gels

-   **Left Gel Load** / **Right Gel Load** add images or videos to that side. Several can be chosen at once.
-   **Left Camera** / **Right Camera** add the computer's camera. There can be one camera gel, and it is switched on only while it is being scanned or its dialog is open.

Each gel in a list shows a thumbnail (hover over it for its file), a **⚙** button for its dialog, and a **✕** button to remove it.


### Several gels on a side

The gels of a side take turns, from the top of the list down, and start over at the top after the last one. A gel's turn ends:

-   for a **still image**, when the slit has crossed the whole of it;
-   for a **video**, when it has played through once;
-   for a **camera**, or an image while the Slit Sweep Rate is 0, after 10 seconds, since these never end by themselves.

With a single gel on a side, the slit sweeps over it and back again for as long as the scan plays.

Clicking a gel in its list makes it that gel's turn there and then. The two sides take turns independently.


### Reordering and removing

-   **Drag** a gel onto another to put it in that one's place.
-   **Drag** a gel to an empty part of a column to put it at the end of that side's list. This also moves gels between the left and the right.
-   **✕** removes a gel. If it was the one being scanned, the next one takes over.


### A gel's own dialog

![img](/docs/images/gel-dialog.png)

Click a gel's **⚙** to rotate, spin or flip it. The preview shows the gel exactly as the scan receives it: spinning at the rate set, and live for videos and cameras.

| Control | Range       | What it does                                                   |
|------- |----------- |-------------------------------------------------------------- |
| Rotate  | −180 to 180 | A fixed rotation, in degrees. Right of centre is anticlockwise |
| Rate    | −100 to 100 | Spin, in revolutions per minute. The sign is the direction     |
| Flip    | on / off    | Mirrors the gel left to right                                  |

Both sliders start in the middle, at 0. Changing the rate carries on from the angle the gel has reached, so the picture never jumps.


<a id="settings"></a>

## Settings

![img](/docs/images/settings.png)

The **Slit Scan** page of **Settings**. All four apply at once, also while playing.

| Setting            | Default | Meaning                                                             |
|------------------ |------- |------------------------------------------------------------------- |
| Slit Width         | 3       | How wide each slit is in the picture, in pixels                     |
| Slit Spacing       | 0       | Blank pixels between slits, for a striped look                      |
| Perspective Factor | 10      | How many times taller the oldest slivers are than the newest        |
| Slit Sweep Rate    | 0.05    | How fast the slit crosses a still image, in image widths per second |

A Slit Sweep Rate of 0 holds the slit still in the centre of the gel. The slit always holds still on videos and cameras, which move by themselves.

While a box does not hold a number (as when you clear it to type a new one) it is marked in red, and the setting keeps its old value.

The **Video** page has the folder recordings are written to. Type it in, or click **Choose…** for a folder dialog. Left empty, recordings go to your Videos folder. A folder that does not exist yet is made when the first recording goes into it.


### Where the settings are kept

What you set in Settings is yours, not a setup's. It is written to `~/.config/slitscan/config.yaml` when you close the dialog, and read again the next time Slit Scan starts:

```yaml
# Slit Scan settings, as set in the Settings dialog
slitscan_config: 1
settings:
  slit_width: 3
  slit_spacing: 0
  perspective_factor: 10
  sweep_rate: 0.05
  video_folder: ""     # empty for your Videos folder
```

A setup has settings of its own. When you **Load** or **Import** one, what it says overrides yours for as long as the setup is in use, and what it does not mention stays as you have it. Your own file is not changed by that: it changes only when you change something in the dialog, and then only in what you changed. **New** brings your own settings back.

(`$XDG_CONFIG_HOME/slitscan`, if that is set. The same folder holds `state.ini`, where the folders last used in the file dialogs are remembered.)


<a id="video-setup"></a>

## Video Setup


### Format

![img](/docs/images/video-setup-format.png)

| Choice      | Options                                                             |
|----------- |------------------------------------------------------------------- |
| Resolution  | 800 × 600 up to 7680 × 4320, in 12 common sizes. Default 1280 × 800 |
| FPS         | 24, 25, 30, 50, 60. Default 30                                      |
| File Format | mp4, avi, mov, webm, mkv, ogg. Default mp4                          |
| Codec       | H.264, H.265 (HEVC), VP9, AV1. Default H.264                        |

The resolution and frame rate are those of the scan itself, not only of the recording.

Not every file format can hold every codec, so the two boxes keep each other right: choose one the other cannot go with, and the other changes to match.

| File format | Codecs it can hold                         |
|----------- |------------------------------------------ |
| mp4, mkv    | H.264, H.265, VP9, AV1                     |
| mov         | H.264, H.265                               |
| webm        | VP9, AV1                                   |
| avi         | H.264                                      |
| ogg         | none of the four: it is recorded as Theora |


### Effects

![img](/docs/images/video-setup-effects.png)

**Slit Scan**: **Vertical** (the default) or **Horizontal**. It can be changed while playing; the scan starts afresh in the new direction.


<a id="recording"></a>

## Recording

**REC** records the scan as it is made, one video frame per tick, at the resolution, frame rate, file format and codec set in Video Setup. REC records while PLAY is on; clicking REC with PLAY off gets it ready, and recording begins when you press PLAY.

Click **REC** again to finish. The file is closed in the background, and REC's tooltip says how it went, for example *Recorded 450 frames to …*. New, and quitting, also finish a recording properly.

Stopping PLAY pauses a recording; it carries on in the same file when PLAY is pressed again.

Recordings go to the folder set on the Video page of [Settings](#settings), which is your Videos folder (or your home folder, if there is none) unless you choose another. They are named for the time they were started, such as `slitscan-20261111-164730.mp4`. To record to a particular file instead, set `output` in the setup file (see below).

When the `ffmpeg` program is installed, Slit Scan uses it to encode, with settings chosen to keep up with the scan as it happens, and writes files that phones and messaging apps play: `yuv420p`, and for MP4 and MOV the index at the front of the file. Without it, OpenCV's own writer is used; it offers fewer codecs, and some of them cannot keep up in real time.


<a id="rendering"></a>

## Rendering

`slitscan render` makes a video of a setup with no window at all, so it also runs over SSH, in a script, or on a machine with no display:

```shell
slitscan render sunset.hal -o sunset.mp4 --duration 30s
```

A render is not a recording of the scan as it plays. It keeps a clock of its own: every frame of the video is one tick, each video gel shows the frame due at that moment by its own frame rate, and nothing is dropped, however long a frame takes. So it runs as fast as your machine can go, faster or slower than real time, and the same setup gives the same video every time. Gels take turns just as they do when playing. Images and videos can be gels; a camera cannot, since a render is not live.

| Option                                                            | What it does                                                  |
|----------------------------------------------------------------- |------------------------------------------------------------- |
| `-o`, `--output` *file*                                           | The video file; its extension says the format                 |
| `-d`, `--duration` *length*                                       | How long the video is; 10 seconds unless you say              |
| `--preroll` *length*                                              | Scanning before the video starts, so that it starts full      |
| `-r`, `--fps` *number*                                            | Frames per second; any rate, not only the ones in Video Setup |
| `-s`, `--size` *W* `x` *H*                                        | The size, as `1920x1080`; any size, not only the presets      |
| `--format` *name*                                                 | `mp4`, `avi`, `mov`, `webm`, `mkv` or `ogg`                   |
| `--codec` *name*                                                  | `h264`, `h265`, `vp9` or `av1`                                |
| `--effect` *name*                                                 | `vertical` or `horizontal`                                    |
| `--slit-width`, `--slit-spacing`, `--perspective`, `--sweep-rate` | As in [Settings](#settings)                                   |
| `-f`, `--force`                                                   | Write over the video file if it is already there              |
| `-q`, `--quiet`                                                   | Say nothing unless something goes wrong                       |

Lengths take a unit: `30s` (or just `30`), `1500ms`, `2m`, `1h`, or `900f` for a number of frames. Anything not given on the command line is as the setup says, and failing that as your own settings. With no `--output` the video goes where REC would put it.

Ctrl-C stops a render and still closes the file properly, with the frames made so far. `render` exits with 0 when the video is made, 1 when it could not be, 2 when the command line is wrong, and 130 when stopped by Ctrl-C. A render stopped by Ctrl-C stops a script or loop it is part of as well, in any shell.


### Examples

A small, quick preview, to see whether a setup is worth a full render:

```shell
slitscan render sunset.hal -o preview.mp4 -d 5s -s 640x400 -r 24
```

Thirty seconds that start with the picture already full. Without `--preroll` a video starts black and fills in from the middle; twenty seconds of scanning first is usually plenty:

```shell
slitscan render sunset.hal -o sunset.mp4 -d 30s --preroll 20s
```

An exact number of frames, say for a piece of music cut to frames. Frames are at the setup's own frame rate unless `--fps` says otherwise, so at 25 frames a second this is 36 seconds:

```shell
slitscan render sunset.hal -o loop.mp4 -d 900f
```

The extension of `--output` chooses the format. A codec the format cannot hold is replaced by the format's own (VP9 for WebM), and `--codec` chooses among the ones it can:

```shell
slitscan render sunset.hal -o sunset.webm
slitscan render sunset.hal -o sunset.mkv --codec av1
```

The same setup as a horizontal scan, and with wider slits, more perspective and a slower sweep, without touching the setup itself:

```shell
slitscan render sunset.hal -o tunnel.mp4 --effect horizontal
slitscan render sunset.hal -o wide.mp4 --slit-width 6 --perspective 20 --sweep-rate 0.1
```

With no `--output`, the video goes to your recordings folder (see [Settings](#settings)), named for the time, as REC names its files:

```shell
slitscan render sunset.hal -d 1m
```


### Scripting renders

`render` is made to be scripted: it needs no window, says nothing with `--quiet` unless something goes wrong, and its exit status says how it went. `--force` lets a script render the same files again.

Every setup in a folder, each to a video of the same name. In fish:

```fish
for setup in *.hal
    slitscan render $setup -o (path change-extension mp4 $setup) -d 30s --preroll 20s -q -f
    or echo "failed: $setup"
end
```

In bash:

```bash
for setup in *.hal; do
    slitscan render "$setup" -o "${setup%.*}.mp4" -d 30s --preroll 20s -q -f ||
        echo "failed: $setup"
done
```

A setup that fails (a missing gel, say) is reported and the loop goes on to the next; Ctrl-C stops the whole loop.

One setting tried several ways, to compare them side by side. In fish:

```fish
for p in 5 10 20 40
    slitscan render sunset.hal -o sunset-p$p.mp4 --perspective $p -d 10s -q -f
end
```

Several renders at once. A render keeps one core busy scanning, and the encoder takes a few more, so on a machine with many cores two or three side by side finish sooner than one after another. Put `&` after the `slitscan` line of either loop above, and `wait` after the loop:

```fish
for setup in *.hal
    slitscan render $setup -o (path change-extension mp4 $setup) -d 30s -q -f &
end
wait
```

A long render on another machine, over SSH, that carries on when you log out. With no terminal to write to, the progress line is left out and the log gets just the summary:

```shell
nohup slitscan render big.hal -o big.mp4 -d 10m --preroll 20s -f > big.log 2>&1 &
```


## Appearance

Slit Scan has no theme of its own. Its buttons, dialogs and panels are drawn by GTK in whatever theme your desktop uses, and it follows the desktop's light or dark preference as that changes, while it is running.

On GNOME or KDE that preference is in the system's own settings. On a desktop that has none, such as Hyprland or Sway, set it yourself:

```shell
gsettings set org.gnome.desktop.interface color-scheme prefer-dark
```

`default` puts it back to light. The preference reaches Slit Scan through the desktop portal, so `xdg-desktop-portal-gtk`, or another portal that carries the appearance settings, has to be running. Without one, every GTK 4 program stays light whatever the setting says.

To see how it looks without changing anything:

```shell
GTK_THEME=Adwaita:dark ./build/main/slitscan
```

That one is a debugging override, not a way to configure it.

The slit scan itself, and the splash screen, are drawn by Slit Scan and look the same under every theme.


<a id="setups-saving-and-sharing"></a>

# Setups: saving and sharing

A *setup* is everything you have set up: the gels of both sides, in order, with their rotation, spin and flip; the Settings; and Video Setup.


## Load, Save, Save as, New

| Button  | What it does                                                                 |
|------- |---------------------------------------------------------------------------- |
| Load    | Opens a setup file, in place of the current setup. It does not start playing |
| Save    | Saves to the setup's file. A setup with no file yet is asked for one         |
| Save as | Saves to a new file                                                          |
| New     | Stops everything and starts afresh, as when Slit Scan was first opened       |

The window's title shows the name of the setup's file.

If a setup file names a gel that can no longer be found, the rest of the setup still loads, and a message lists what was left out.


## The setup file

Setups are saved as YAML, which you can read and edit by hand:

```yaml
# Slit Scan setup
slitscan: 1
settings:
  slit_width: 3
  slit_spacing: 0
  perspective_factor: 10
  sweep_rate: 0.05
  video_folder: ""     # where REC writes; empty for your Videos folder
video:
  width: 1280
  height: 800
  fps: 30
  format: mp4
  codec: h264          # h264, h265, vp9, av1
  effect: vertical     # vertical, horizontal
  output: ""           # the very file REC writes; empty for a new one
                       # each time, in video_folder
gels:
  left:
    - kind: image      # image, video, camera
      path: "gels/streaks.jpg"
      rotate: 0        # degrees
      rate: 12         # revolutions per minute
      flip: false
    - kind: camera
      device: 0
      rotate: 0
      rate: 0
      flip: false
  right: []
```

A gel in the same folder as the setup file, or in a folder below it, is saved with a path relative to the setup file. Keep a setup and its gels together in one folder, and the folder can be moved or copied anywhere and still works. Gels elsewhere are saved with their full path.

Anything missing from a setup file takes its default, except under `settings`, where it stays as you have it in [Settings](#settings). A `video_folder` that is not on your computer, as in a setup someone else made, is passed over in favour of yours.


## Sharing: Export and Import

**Export** packs the setup and every gel it uses into a single `.hal` file, ready to send to someone else.

**Import** opens a `.hal` file. It is unpacked into a new folder beside it, named after it (`Sunset.hal` becomes `Sunset/`, or `Sunset-2/` if that is taken), and the setup is loaded from there. From then on it is an ordinary setup: Save keeps your changes in that folder. If the `.hal` file's folder cannot be written to, the setup goes in `Slit Scan` in your Documents folder instead.

Some details:

-   Each gel file goes in once, however often it is used. Two different gels with the same file name are kept apart as `name.png` and `name-2.png`.
-   If any gel file is missing, nothing is exported, and you are told which.
-   A camera gel travels as a camera, and uses whatever camera the other computer has.
-   A `.hal` file is an ordinary zip file inside. Import also accepts a `.zip` of a setup folder, made by hand, as long as there is a setup file in it.
-   Import refuses archives that would write outside their own folder, or unpack to more than 16 GiB, before writing anything.


<a id="troubleshooting"></a>

# Troubleshooting


## File dialogs fill the screen on Hyprland

Slit Scan's file dialogs (the Gel Chooser, Load, Save, Import, Export, and the video folder in Settings) are the system's own, shown through the desktop portal. On Hyprland they come from `xdg-desktop-portal-gtk`, as a window of that class. Hyprland floats them, but may give them a size as large as the screen, and the dialog then remembers that size and opens at it every time.

The cure is a window rule that gives the portal's dialogs a sensible size, centred. With a Lua configuration:

```lua
-- File dialogs from the portal: float at a sensible size, centred
hl.window_rule({
    name   = "portal-file-dialog",
    match  = { class = "^(xdg-desktop-portal-gtk)$" },
    float  = true,
    size   = { 1000, 700 },
    center = true,
})
```

Or in `hyprland.conf`:

```conf
windowrule = match:class ^(xdg-desktop-portal-gtk)$, float on
windowrule = match:class ^(xdg-desktop-portal-gtk)$, size 1000 700
windowrule = match:class ^(xdg-desktop-portal-gtk)$, center on
```

Older Hyprland releases use the `windowrulev2` syntax instead:

```conf
windowrulev2 = float, class:^(xdg-desktop-portal-gtk)$
windowrulev2 = size 1000 700, class:^(xdg-desktop-portal-gtk)$
windowrulev2 = center, class:^(xdg-desktop-portal-gtk)$
```

After reloading Hyprland, reset the size the dialog has remembered, with the portal stopped so that it cannot write the old size back:

```sh
systemctl --user stop xdg-desktop-portal-gtk
gsettings set org.gtk.Settings.FileChooser window-size '(1000, 700)'
```

The portal starts again by itself the next time a dialog is opened. The rule is for every program that uses the portal, not only Slit Scan.


## The Flatpak looks different from the packaged version

Two reasons, both expected.

A Flatpak cannot use the themes installed on your computer: `/usr` inside the sandbox belongs to the runtime, and your own themes are not in it. Unless a theme is packaged as a Flatpak extension of its own, GTK falls back to Adwaita. Light and dark still follow your desktop, because that arrives through the portal and not from a theme.

The GTK in the runtime is also not the GTK on your computer, and Adwaita itself changes a little from one version to the next. The same program, built both ways, will not match pixel for pixel.


<a id="for-developers"></a>

# For developers


## Layout of the source

| Folder          | What is in it                                                                       |
|--------------- |----------------------------------------------------------------------------------- |
| `main/`         | The program's entry point, the command line, and rendering (`Render.h`)             |
| `gui/include/`  | The main window, the dialogs, settings, setups and sharing                          |
| `gui/ui/`       | The Cambalache project, and the UI files and resources made from it                 |
| `gels/include/` | Gel sources, the scanner (`SlitScan.h`), the recorder and video encoding            |
| `maths/`        | Reserved                                                                            |
| `playground/`   | Experiments, including `SSTest.cpp`, where the slit-scan algorithm began            |
| `docs/`         | Notes, and the images in this README                                                |
| `data/`         | Desktop entry, AppStream metadata and icon                                          |
| `packaging/`    | The Flatpak manifest and the AUR packages                                           |
| `third_party/`  | Hekate, the command-line parser (a git submodule, used when Hekate isn't installed) |


## How it fits together

-   Each gel has a *source* (`ImageGelSource`, `VideoGelSource`, `CameraGelSource`), which broadcasts its frames as they come, together with the gel's rotation, spin and flip.
-   A *master tick server* sets the pace, at the Video Setup frame rate.
-   The *scanner* (`Gel::SlitScan`) runs in a thread of its own. It cuts the slits, turning and mirroring the gel as it does, keeps the strips, renders the perspective, and hands each finished picture back to the window.
-   The *recorder* (`Gel::Recorder`) writes the pictures to a video file, also in a thread of its own, so the buttons never wait for the encoder.
-   Where files are kept on the system (the settings, the remembered state, the default folder for recordings) is decided in one place, `gui/include/Paths.h`. That is where the conventions of macOS and Windows go when Slit Scan is ported to them.


## Things you can tune

| Constant              | File                         | Default | What it controls                                                    |
|--------------------- |---------------------------- |------- |------------------------------------------------------------------- |
| `rate_minutes`        | `gui/include/GelConfig.h`    | 1.0     | The Rate slider is revolutions per this many minutes                |
| `endless_gel_seconds` | `gui/include/GelSelection.h` | 10.0    | How long a camera, or a still image with no sweep, has for its turn |
| `splash_seconds`      | `gui/include/Splash.h`       | 15.0    | How long the splash screen stays                                    |
| `slits_per_second`    | `gels/include/SlitScan.h`    | 30.0    | How many slits are cut per second, whatever the frame rate          |
| `turned_softness`     | `gels/include/SlitScan.h`    | 1.0     | How much a rotated or spinning gel is softened; 0 is not at all     |
| `defaults()`          | `gui/include/MainSettings.h` |         | The Settings a new setup starts with                                |

The encoder settings for each codec (quality and speed) are in `gels/include/VideoEncoding.h`.

To add an effect, see the comment at the top of `gels/include/ScanEffect.h`.


<a id="roadmap"></a>

# Roadmap

-   **macOS and Windows.** Forthcoming. The libraries Slit Scan uses all run on both; the main piece of work is the recorder's link to FFmpeg, which needs a Windows version.
-   **More effects** on the Effects page, such as loop slit scans.
-   **Time-shifted slit scans** of videos and live cameras.
-   Choosing which camera to use, when there is more than one.


<a id="credits-copyright-license"></a>

# Credits, Copyright, License

-   MIT License; see `LICENSE`.
-   Copyright 2024–2026 Fred Mitchell.
-   Credit for the inspiration goes to Douglas Trumbull, for his awesome special effects long before CGI.
-   Credit goes to Arthur C. Clarke for the story, and to Stanley Kubrick for bringing it to the big silver screen, in what many regard as the first serious science-fiction film, and which stands to this day.
