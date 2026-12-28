cmake_minimum_required(VERSION 3.22.1)

project("nocturne_piano" LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(oboe REQUIRED CONFIG)

add_library(nocturne_piano SHARED
    piano_engine.cpp
    ../../../../../shared/dsp/piano_dsp.cpp
)

target_include_directories(nocturne_piano PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}
    ${CMAKE_CURRENT_SOURCE_DIR}/../../../../../shared/dsp
)

target_link_libraries(nocturne_piano
    oboe::oboe
    android
    log
)
