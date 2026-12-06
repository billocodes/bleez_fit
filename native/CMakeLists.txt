cmake_minimum_required(VERSION 3.13)
project(bleez_engine CXX)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

set(ENGINE_SOURCES food_data.cpp text_utils.cpp kitchen.cpp pantry.cpp
                   recipe_engine.cpp cook.cpp calorie.cpp meal.cpp meal_data.cpp bleez_ffi.cpp)

# Builds the engine as a shared library, which the Flutter app loads with dart:ffi (libbleez_engine.so)
add_library(bleez_engine SHARED ${ENGINE_SOURCES})

if(ANDROID)
  # Android 15 and newer devices can use 16 KB memory pages, and this option makes the library work on them
  target_link_options(bleez_engine PRIVATE "-Wl,-z,max-page-size=16384")
endif()

# Console program for the demo (only built on desktop, not for Android or iOS)
if(NOT ANDROID AND NOT IOS)
  add_executable(bleez_cli main.cpp ${ENGINE_SOURCES})
endif()
