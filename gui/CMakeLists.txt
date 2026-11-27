### GUI for Slit Scan

FILE(GLOB GUIPP *.cpp)
FILE(GLOB GUIC  ui/*.c)

set_source_files_properties(${GUIC} PROPERTIES LANGUAGE C)
set_source_files_properties(${GUIPP} PROPERTIES LANGUAGE CXX)

set(UI_SOURCE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/ui")
set(UI_BINARY_DIR "${CMAKE_CURRENT_BINARY_DIR}/ui")

set(CMB  "${UI_SOURCE_DIR}/slitscan_main.cmb")
set(CMBO "${UI_SOURCE_DIR}/slitscan_main.ui")
set(CREX "${UI_SOURCE_DIR}/gresource.xml")
set(CREC "${UI_SOURCE_DIR}/resources.c")

message(STATUS "CMB:   ${CMB}")
message(STATUS "CMBO:  ${CMBO}")
message(STATUS "CREX:  ${CREX}")
message(STATUS "CREC:  ${CREC}")
message(STATUS "GUIPP: ${GUIPP}")
message(STATUS "GUIC:  ${GUIC}")

find_package(PkgConfig REQUIRED)
pkg_check_modules(GTK4 REQUIRED IMPORTED_TARGET gtkmm-4.0 freetype2)

find_package(Freetype REQUIRED)
include_directories(${FREETYPE_INCLUDE_DIRS})

# Find the Freetype package
pkg_check_modules(FREETYPE REQUIRED freetype2)

# Include the GTK4 and Freetype include directories
include_directories(${GTK4_INCLUDE_DIRS} ${FREETYPE_INCLUDE_DIRS})

# Link against the GTK4 and Freetype libraries
link_directories(${GTK4_LIBRARY_DIRS} ${FREETYPE_LIBRARY_DIRS})
# target_link_libraries(${PROJECT_NAME} ${GTK4_LIBRARIES} ${FREETYPE_LIBRARIES})

add_library(GuiLib STATIC
  ${GUIPP}
  ${GUIC})

target_link_libraries(GuiLib PRIVATE ${COMMON_LIBS})

# libzip: Export and Import of setups
pkg_check_modules(LIBZIP REQUIRED IMPORTED_TARGET libzip)
target_link_libraries(GuiLib PRIVATE PkgConfig::LIBZIP)

if (SLITSCAN_REGENERATE_UI)
  set(CAMBALACHE "/var/lib/flatpak/exports/bin/ar.xjuan.Cambalache"
      CACHE FILEPATH "Cambalache, which makes the UI files")

  # every .ui file that goes into the resource; see gresource.xml
  set(UI_FILES
    ${CMBO}
    "${UI_SOURCE_DIR}/slitscan_main_settings.ui"
    "${UI_SOURCE_DIR}/file_gel_select.ui"
    "${UI_SOURCE_DIR}/gel_config.ui"
    "${UI_SOURCE_DIR}/video_config.ui")

  # the Cambalache project is newer than what was made from it:
  # have Cambalache write the .ui files again. Without Cambalache
  # the committed .ui files are used as they are.
  if (EXISTS "${CAMBALACHE}")
    add_custom_command(
      OUTPUT ${CMBO}
      COMMAND ${CAMBALACHE} -E ${CMB}
      DEPENDS ${CMB}
      WORKING_DIRECTORY ${UI_SOURCE_DIR}
      COMMENT "generate the ui files"
      VERBATIM
    )
  else()
    message(STATUS "Cambalache not found at ${CAMBALACHE}: "
                   "the committed .ui files are used as they are")
  endif()

  # a .ui file is newer than the resource, whoever changed it:
  # compile the resource again
  add_custom_command(
    OUTPUT ${CREC}
    COMMAND glib-compile-resources ${CREX} --target=${CREC} --generate-source -C clang
    DEPENDS ${UI_FILES} ${CREX}
    WORKING_DIRECTORY ${UI_SOURCE_DIR}
    COMMENT "compile the ui files into the resource"
    VERBATIM
  )

  add_custom_target(
    SlitscanUI ALL
    DEPENDS ${CMB} ${CREC}
  )

  add_dependencies(SlitscanUI GuiLib)
endif()

# Specify the include directories for the library
target_include_directories(GuiLib PUBLIC
    $<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>
    $<INSTALL_INTERFACE:include>
)

# GuiLib is part of the program, linked into it, and is not installed.
