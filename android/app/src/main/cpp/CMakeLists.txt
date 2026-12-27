cmake_minimum_required(VERSION 3.22)
project(hearsay_runtime CXX)

add_library(onnxruntime SHARED runtime.cc)
target_compile_features(onnxruntime PRIVATE cxx_std_17)
target_compile_options(onnxruntime PRIVATE -Wall -Wextra)
target_include_directories(onnxruntime PRIVATE onnxruntime)
target_link_libraries(onnxruntime PRIVATE dl)
# sherpa-onnx looks for the symbol with exactly this version.
target_link_options(onnxruntime PRIVATE
  "-Wl,--version-script=${CMAKE_CURRENT_SOURCE_DIR}/runtime.map"
  "-Wl,-z,max-page-size=16384")
