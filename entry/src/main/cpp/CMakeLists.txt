cmake_minimum_required(VERSION 3.22)
project(radio LANGUAGES CXX)
add_library(radio SHARED bridge.cpp scan.cpp live.cpp
    core/audfprint_extractor.cpp core/conversation_engine.cpp core/fp_index.cpp
    core/mic_array_dsp.cpp core/police_matcher.cpp core/recognition_session.cpp
    core/spectral_denoiser.cpp core/tracker.cpp)
target_compile_features(radio PRIVATE cxx_std_20)
target_compile_options(radio PRIVATE -O2 -fexceptions)
target_link_libraries(radio PRIVATE libace_napi.z.so z)

