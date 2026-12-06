cmake_minimum_required(VERSION 3.24)
project(MioraNative VERSION 0.4.0 LANGUAGES CXX)

option(MIORA_BUILD_TESTS "Build Miora native core tests" ON)
option(MIORA_BUILD_STORAGE "Build the SQLCipher-backed repository" OFF)

add_library(miora_core STATIC
    src/date.cpp
    src/engine.cpp
    src/application.cpp
)
add_library(Miora::Core ALIAS miora_core)

target_compile_features(miora_core PUBLIC cxx_std_20)
target_include_directories(miora_core
    PUBLIC
        $<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>
        $<INSTALL_INTERFACE:include>
)
set_target_properties(miora_core PROPERTIES
    CXX_EXTENSIONS OFF
    POSITION_INDEPENDENT_CODE ON
)

if(MSVC)
    target_compile_options(miora_core PRIVATE /W4 /permissive-)
else()
    target_compile_options(miora_core PRIVATE -Wall -Wextra -Wpedantic -Wconversion -Wshadow)
endif()

if(MIORA_BUILD_STORAGE)
    find_path(SQLCIPHER_INCLUDE_DIR sqlite3.h
        HINTS ENV SQLCIPHER_ROOT
        PATH_SUFFIXES include
        REQUIRED
    )
    find_library(SQLCIPHER_LIBRARY NAMES sqlcipher
        HINTS ENV SQLCIPHER_ROOT
        PATH_SUFFIXES lib lib64
        REQUIRED
    )
    target_sources(miora_core PRIVATE src/storage.cpp)
    target_include_directories(miora_core PRIVATE ${SQLCIPHER_INCLUDE_DIR})
    target_link_libraries(miora_core PUBLIC ${SQLCIPHER_LIBRARY})
endif()

if(MIORA_BUILD_TESTS)
    enable_testing()
    add_executable(miora_core_tests tests/core_tests.cpp)
    target_link_libraries(miora_core_tests PRIVATE Miora::Core)
    add_test(NAME miora_core_tests COMMAND miora_core_tests)
endif()
