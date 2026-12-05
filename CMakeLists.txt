### Project Slit Scan

cmake_minimum_required(VERSION 3.28)

if(CMAKE_SOURCE_DIR STREQUAL CMAKE_BINARY_DIR)
  message(FATAL_ERROR
    "In-source builds are not allowed; they overwrite the project Makefile.\n"
    "Use 'make' or: cmake -S . -B build -GNinja\n"
    "Then remove what this attempt left behind: rm -rf CMakeCache.txt CMakeFiles")
endif()

# The compiler is not set here, so that whoever builds can choose:
# pass -DCMAKE_CXX_COMPILER=clang++ -DCMAKE_C_COMPILER=clang for
# Clang. Both Clang and GCC (14 or newer) build Slit Scan.
set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_EXTENSIONS ON)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

# Project name and version
project(slit-scan VERSION 0.3.2 LANGUAGES CXX C)

# The application's ID, which names its desktop file, icon and
# metadata, and which Wayland and Flatpak know it by.
set(SLITSCAN_APP_ID "de.atomlogik.SlitScan")

# The version from project() above, made available to the code.
configure_file(
  "${CMAKE_SOURCE_DIR}/Version.h.in"
  "${CMAKE_BINARY_DIR}/generated/Version.h"
  @ONLY)

# Hekate, the command-line parser. Installed (the AUR's hekate or
# hekate-git, or `make install` in hekate) or the git submodule in
# third_party/, which the Flatpak and distros without a hekate
# package use.
#   SLITSCAN_HEKATE=AUTO     installed if found, else the submodule
#   SLITSCAN_HEKATE=SYSTEM   installed only (the AUR packages)
#   SLITSCAN_HEKATE=BUNDLED  the submodule only
set(SLITSCAN_HEKATE_MIN 0.3)
set(SLITSCAN_HEKATE AUTO CACHE STRING "Hekate to use: AUTO, SYSTEM or BUNDLED")
set_property(CACHE SLITSCAN_HEKATE PROPERTY STRINGS AUTO SYSTEM BUNDLED)

if(NOT SLITSCAN_HEKATE STREQUAL "BUNDLED")
  if(SLITSCAN_HEKATE STREQUAL "SYSTEM")
    find_package(hekate CONFIG REQUIRED)
  else()
    find_package(hekate CONFIG QUIET)
  endif()
  if(hekate_FOUND AND hekate_VERSION VERSION_LESS SLITSCAN_HEKATE_MIN)
    if(SLITSCAN_HEKATE STREQUAL "SYSTEM")
      message(FATAL_ERROR "Hekate ${hekate_VERSION} is installed; "
        "Slit Scan needs ${SLITSCAN_HEKATE_MIN} or newer.")
    endif()
    message(STATUS "Installed Hekate ${hekate_VERSION} is older than "
      "${SLITSCAN_HEKATE_MIN}; using the submodule")
    set(hekate_FOUND FALSE)
  endif()
endif()

# slitscan_hekate is whichever Hekate was chosen; an older installed
# one, passed over, still defines hekate::hekate, so that name is not
# reused for the submodule.
add_library(slitscan_hekate INTERFACE)
if(hekate_FOUND)
  message(STATUS "Hekate ${hekate_VERSION}: installed (${hekate_DIR})")
  target_link_libraries(slitscan_hekate INTERFACE hekate::hekate)
else()
  if(NOT EXISTS "${CMAKE_SOURCE_DIR}/third_party/hekate/include/hekate/hekate.h")
    message(FATAL_ERROR
      "Hekate is not installed, and third_party/hekate is empty: the "
      "submodule has not been fetched.\n"
      "Install it (Arch: aura -A hekate), or run: git submodule update --init")
  endif()
  message(STATUS "Hekate: submodule in third_party/hekate")
  # Only its headers are used, so it is not added as a subproject:
  # that would bring its install rules along, and our packages would
  # install hekate's headers and CMake files too.
  target_include_directories(slitscan_hekate SYSTEM INTERFACE
    "${CMAKE_SOURCE_DIR}/third_party/hekate/include")
endif()

find_package(yaml-cpp REQUIRED)
include_directories(${YAML_CPP_INCLUDE_DIRS})

find_package(OpenCV REQUIRED)
include_directories(${OpenCV_INCLUDE_DIRS})

option(ENABLE_PLAYGROUND "Enable playground" ON)

# The UI files in gui/ui/ are made from the Cambalache project, and
# are committed. Off, the committed files are used as they are, and
# Cambalache is not needed: this is what packages want.
option(SLITSCAN_REGENERATE_UI "Regenerate the UI files from the Cambalache project" ON)
option(ENABLE_TESTS "Enable testing" OFF)
option(ENABLE_DOCS "Enable documentation" OFF)

include(CTest)

# Debug unless asked for something else; packages ask for Release.
if (NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
  set(CMAKE_BUILD_TYPE Debug CACHE STRING "Build type" FORCE)
endif()

# Define GNU standard installation direories
include(GNUInstallDirs)
include_directories(
  ${CMAKE_BINARY_DIR}/generated
  ${CMAKE_SOURCE_DIR}/main/include
  ${CMAKE_SOURCE_DIR}/gui/include
  ${CMAKE_SOURCE_DIR}/maths/include
  ${CMAKE_SOURCE_DIR}/gels/include
  )

# Subsystems
add_subdirectory (main)
add_subdirectory (gui)
add_subdirectory (maths)
add_subdirectory (gels)

if (ENABLE_DOCS)
  add_subdirectory(docs)
endif()

if (ENABLE_PLAYGROUND)
  add_subdirectory(playground)
endif()

# The desktop launcher, the icon and the application's metadata
add_subdirectory(data)

if (ENABLE_TESTS)
  enable_testing()
  add_subdirectory(tests)
endif()
