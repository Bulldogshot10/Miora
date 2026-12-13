cmake_minimum_required(VERSION 3.24)
project(MioraNative VERSION 0.4.0 LANGUAGES CXX)

option(MIORA_BUILD_TESTS "Build Miora native core tests" ON)
option(MIORA_BUILD_STORAGE "Build the SQLCipher-backed repository" OFF)
option(MIORA_BUILD_BACKUP "Build the Qt/OpenSSL encrypted backup service" OFF)

add_library(miora_core STATIC
    src/date.cpp
    src/engine.cpp
    src/validation.cpp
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
        PATH_SUFFIXES include include/sqlcipher sqlcipher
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

if(MIORA_BUILD_BACKUP)
    if(NOT MIORA_BUILD_STORAGE)
        message(FATAL_ERROR "MIORA_BUILD_BACKUP requires MIORA_BUILD_STORAGE.")
    endif()
    find_package(Qt6 6.6 REQUIRED COMPONENTS Core)
    find_package(OpenSSL REQUIRED COMPONENTS Crypto)
    add_library(miora_backup STATIC src/backup.cpp)
    add_library(Miora::Backup ALIAS miora_backup)
    target_compile_features(miora_backup PUBLIC cxx_std_20)
    target_include_directories(miora_backup PUBLIC ${CMAKE_CURRENT_SOURCE_DIR}/include)
    target_link_libraries(miora_backup
        PUBLIC
            Miora::Core
            Qt6::Core
            OpenSSL::Crypto
    )
    set_target_properties(miora_backup PROPERTIES
        CXX_EXTENSIONS OFF
        POSITION_INDEPENDENT_CODE ON
    )
endif()

if(MIORA_BUILD_TESTS)
    enable_testing()
    add_executable(miora_core_tests tests/core_tests.cpp)
    target_link_libraries(miora_core_tests PRIVATE Miora::Core)
    add_test(NAME miora_core_tests COMMAND miora_core_tests)

    if(MIORA_BUILD_STORAGE)
        add_executable(miora_storage_tests tests/storage_tests.cpp)
        target_include_directories(miora_storage_tests PRIVATE ${SQLCIPHER_INCLUDE_DIR})
        target_link_libraries(miora_storage_tests PRIVATE Miora::Core)
        add_test(NAME miora_storage_tests COMMAND miora_storage_tests)
    endif()

    if(MIORA_BUILD_BACKUP)
        add_executable(miora_backup_tests tests/backup_tests.cpp)
        target_link_libraries(miora_backup_tests PRIVATE Miora::Backup)
        add_test(NAME miora_backup_tests COMMAND miora_backup_tests)
    endif()
endif()
