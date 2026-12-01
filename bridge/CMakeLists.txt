# Ultrareal native bridge: pure-C GDExtension statically linking the Go core
# (core/cabi built with -buildmode=c-archive). Driven by tools/build_native.sh.
#
#   cmake -S bridge -B build/bridge -DCMAKE_BUILD_TYPE=Release \
#         -DUR_CORE_ARCHIVE=/abs/path/libur_core.a -DUR_OUTPUT_NAME=ultrareal_native.macos.arm64
cmake_minimum_required(VERSION 3.20)
project(ultrareal_native C)

set(UR_CORE_ARCHIVE "" CACHE FILEPATH "Go c-archive built from core/cabi")
set(UR_OUTPUT_NAME "ultrareal_native" CACHE STRING "library base name (without lib prefix / extension)")
set(UR_OUTPUT_DIR "${CMAKE_CURRENT_SOURCE_DIR}/proof/bin" CACHE PATH "where the library is placed")
if(NOT EXISTS "${UR_CORE_ARCHIVE}")
  message(FATAL_ERROR "UR_CORE_ARCHIVE not found: '${UR_CORE_ARCHIVE}' (run tools/build_native.sh)")
endif()

add_library(ultrareal_native SHARED src/ultrareal_native.c)
set_target_properties(ultrareal_native PROPERTIES
  C_STANDARD 11
  C_VISIBILITY_PRESET hidden
  OUTPUT_NAME "${UR_OUTPUT_NAME}"
  PREFIX "lib"
  LIBRARY_OUTPUT_DIRECTORY "${UR_OUTPUT_DIR}"
  RUNTIME_OUTPUT_DIRECTORY "${UR_OUTPUT_DIR}"
  ARCHIVE_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}")
foreach(cfg DEBUG RELEASE RELWITHDEBINFO MINSIZEREL)
  set_target_properties(ultrareal_native PROPERTIES
    LIBRARY_OUTPUT_DIRECTORY_${cfg} "${UR_OUTPUT_DIR}"
    RUNTIME_OUTPUT_DIRECTORY_${cfg} "${UR_OUTPUT_DIR}")
endforeach()
if(NOT MSVC)
  target_compile_options(ultrareal_native PRIVATE -Wall -Wextra -Wno-unused-parameter -Wno-cast-function-type)  # get_proc_address returns a generic function pointer by design
endif()
target_include_directories(ultrareal_native PRIVATE gdextension include)
target_link_libraries(ultrareal_native PRIVATE "${UR_CORE_ARCHIVE}")

if(APPLE)
  # Export only the GDExtension entry symbol; keep the Go runtime's symbols private.
  target_link_options(ultrareal_native PRIVATE
    "-Wl,-exported_symbol,_ultrareal_native_init")
elseif(WIN32)
  # Go c-archives on Windows need a MinGW-w64 toolchain (gcc or llvm-mingw clang).
  target_link_libraries(ultrareal_native PRIVATE ws2_32 winmm ntdll)
  # Self-contained DLL: no libgcc / libwinpthread DLLs needed on the player's machine.
  target_link_options(ultrareal_native PRIVATE -static)
else()
  # Hide the Go runtime's symbols (avoids clashes with other Go libraries in the process).
  target_link_options(ultrareal_native PRIVATE "-Wl,--exclude-libs,ALL" "-Wl,-Bsymbolic")
  target_link_libraries(ultrareal_native PRIVATE pthread dl m)
endif()
