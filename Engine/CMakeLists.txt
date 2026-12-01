cmake_minimum_required(VERSION 3.22)
project(voxnexus_mt_ios_engine LANGUAGES C CXX)

# Builds the voxnexus-mt library from the engine submodule. scripts/build-engine.sh uses it for iOS (static,
# one CPU backend for the A13 and later); scripts/build-engine-host.sh for the Swift package tests on the
# development machine (shared).

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

set(VOXNEXUS_MT_DIR "${CMAKE_CURRENT_LIST_DIR}/voxnexus-mt.cpp" CACHE PATH "voxnexus-mt.cpp source tree")
if (NOT EXISTS "${VOXNEXUS_MT_DIR}/tools/voxnexus-mt/voxnexus-mt.h")
    message(FATAL_ERROR "voxnexus-mt.cpp not found at ${VOXNEXUS_MT_DIR}: run `git submodule update --init`")
endif()

# CPU only, like the Android app: no GPU or BLAS backend, no Accelerate, the library's own threadpools.
set(GGML_OPENMP       OFF CACHE BOOL "" FORCE)
set(GGML_LLAMAFILE    OFF CACHE BOOL "" FORCE)
set(GGML_METAL        OFF CACHE BOOL "" FORCE)
set(GGML_BLAS         OFF CACHE BOOL "" FORCE)
set(GGML_ACCELERATE   OFF CACHE BOOL "" FORCE)
set(GGML_BACKEND_DL   OFF CACHE BOOL "" FORCE)
set(LLAMA_OPENSSL     OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_COMMON   OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_TOOLS    OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_TESTS    OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_SERVER   OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_APP      OFF CACHE BOOL "" FORCE)

# every library in one folder: bin/ (shared) or lib/ (static)
set(CMAKE_RUNTIME_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/bin)
set(CMAKE_LIBRARY_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/bin)
set(CMAKE_ARCHIVE_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/lib)

add_subdirectory(${VOXNEXUS_MT_DIR} voxnexus-mt.cpp)
# The translation library only needs llama and ggml; build it with `--target voxnexus-mt`, not the tools.
add_subdirectory(${VOXNEXUS_MT_DIR}/tools/voxnexus-mt voxnexus-mt)
