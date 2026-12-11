# Simpl-Setup.exe: the installer as a student meets it (windows/SetupFront/README.md). A small Win32 window drawn with
# Direct2D and DirectWrite on Mica -- Simpl's mark, Install, a thin progress line, then Simpl opens -- carrying the Inno
# Setup installer (Installer/Simpl.iss, built as Simpl-Install.exe) inside it and running that silently. Started with
# any arguments (Simpl's own updates: /VERYSILENT ... /LAUNCH) it is that installer, arguments and exit code alike --
# (0.3.124) with this window showing the update as it goes when Simpl was on screen (/SIMPLWINDOW).
cmake_minimum_required(VERSION 3.20)
project(SimplSetup LANGUAGES CXX RC)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
if(MSVC)
  add_compile_options(/W3 /utf-8 /EHsc /permissive- /O2)
  set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded") # (no C++ runtime to install: it opens on a clean PC)
endif()

set(SIMPL_INNER "" CACHE FILEPATH "The Inno Setup installer carried inside (Simpl-Install.exe)")
set(SIMPL_FILE_COUNT "0" CACHE STRING "How many files Simpl has: the progress line counts them as the installer writes them")
set(SIMPL_VERSION "0.0.0.0" CACHE STRING "Simpl's version as Windows numbers it (0.3.117.512)")
set(SIMPL_DISPLAY_VERSION "0.0.0" CACHE STRING "Simpl's version as About shows it")
if(NOT SIMPL_INNER OR NOT EXISTS "${SIMPL_INNER}")
  message(FATAL_ERROR "SIMPL_INNER must name the built Simpl-Install.exe (got '${SIMPL_INNER}')")
endif()

# (the payload and the version, written into a resource script of their own: rc reads the path as it is, slashes forward)
file(TO_CMAKE_PATH "${SIMPL_INNER}" INNER_PATH)
file(TO_CMAKE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/../SimplFluent/Assets/Simpl-256.png" LOGO_PATH)
file(TO_CMAKE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/../SimplFluent/Assets/Simpl.ico" ICON_PATH)
string(REPLACE "." "," VERSION_COMMAS "${SIMPL_VERSION}")
configure_file(src/payload.rc.in ${CMAKE_CURRENT_BINARY_DIR}/generated/payload.rc @ONLY)
# (0.3.124) the version as a student reads it, for an update's "Simpl is up to date" (src/main.cpp)
file(CONFIGURE OUTPUT ${CMAKE_CURRENT_BINARY_DIR}/generated/version.h CONTENT "#define SIMPL_DISPLAY_VERSION_TEXT L\"@SIMPL_DISPLAY_VERSION@\"\n" @ONLY)

add_executable(SimplSetup WIN32 src/main.cpp src/setup.manifest ${CMAKE_CURRENT_BINARY_DIR}/generated/payload.rc)
set_target_properties(SimplSetup PROPERTIES OUTPUT_NAME "Simpl-Setup")
target_compile_definitions(SimplSetup PRIVATE UNICODE _UNICODE NOMINMAX WIN32_LEAN_AND_MEAN SIMPL_FILE_COUNT=${SIMPL_FILE_COUNT})
target_include_directories(SimplSetup PRIVATE ${CMAKE_CURRENT_BINARY_DIR}/generated)
target_link_libraries(SimplSetup PRIVATE d2d1 dwrite windowscodecs dwmapi ole32 shell32 user32 advapi32 shlwapi)
