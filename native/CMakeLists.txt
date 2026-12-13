cmake_minimum_required(VERSION 3.24)
project(MioraNative VERSION 0.4.0 LANGUAGES CXX)

option(MIORA_BUILD_TESTS "Build Miora native core tests" ON)
option(MIORA_BUILD_STORAGE "Build the SQLCipher-backed repository" OFF)
option(MIORA_BUILD_BACKUP "Build the Qt/OpenSSL encrypted backup service" OFF)
option(MIORA_BUILD_APP "Build the Qt Quick Miora application" OFF)

if(ANDROID AND MIORA_BUILD_BACKUP)
    include(FetchContent)
    FetchContent_Declare(android_openssl
        GIT_REPOSITORY https://github.com/KDAB/android_openssl.git
        GIT_TAG b71f1470962019bd89534a2919f5925f93bc5779
        GIT_SHALLOW FALSE
    )
    FetchContent_MakeAvailable(android_openssl)
    include(${android_openssl_SOURCE_DIR}/android_openssl.cmake)
endif()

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
    if(NOT SQLCIPHER_INCLUDE_DIR)
        find_path(SQLCIPHER_INCLUDE_DIR sqlite3.h
            HINTS ENV SQLCIPHER_ROOT
            PATH_SUFFIXES include include/sqlcipher sqlcipher
            REQUIRED
        )
    endif()
    if(NOT SQLCIPHER_LIBRARY)
        find_library(SQLCIPHER_LIBRARY NAMES sqlcipher
            HINTS ENV SQLCIPHER_ROOT
            PATH_SUFFIXES lib lib64
            REQUIRED
        )
    endif()
    target_sources(miora_core PRIVATE src/storage.cpp)
    target_include_directories(miora_core PRIVATE ${SQLCIPHER_INCLUDE_DIR})
    target_link_libraries(miora_core PUBLIC ${SQLCIPHER_LIBRARY})
endif()

if(MIORA_BUILD_BACKUP)
    if(NOT MIORA_BUILD_STORAGE)
        message(FATAL_ERROR "MIORA_BUILD_BACKUP requires MIORA_BUILD_STORAGE.")
    endif()
    find_package(Qt6 6.6 REQUIRED COMPONENTS Core)
    if(NOT ANDROID)
        find_package(OpenSSL REQUIRED COMPONENTS Crypto)
    elseif(NOT TARGET OpenSSL::Crypto)
        message(FATAL_ERROR "Android OpenSSL package did not define OpenSSL::Crypto.")
    endif()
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

if(MIORA_BUILD_APP)
    if(NOT MIORA_BUILD_STORAGE)
        message(FATAL_ERROR "MIORA_BUILD_APP requires MIORA_BUILD_STORAGE.")
    endif()
    if(NOT MIORA_BUILD_BACKUP)
        message(FATAL_ERROR "MIORA_BUILD_APP requires MIORA_BUILD_BACKUP for encrypted export and restore.")
    endif()
    find_package(Qt6 6.6 REQUIRED COMPONENTS Core Gui Qml Quick QuickControls2)
    qt_standard_project_setup(REQUIRES 6.6)

    qt_add_executable(miora_app
        app/main.cpp
        app/AppController.cpp
        app/AppController.hpp
    )
    qt_add_qml_module(miora_app
        URI Miora
        VERSION 1.0
        QML_FILES
            ui/Main.qml
    )
    target_compile_features(miora_app PRIVATE cxx_std_20)
    target_include_directories(miora_app PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/include)
    target_link_libraries(miora_app PRIVATE
        Miora::Core
        Miora::Backup
        Qt6::Core
        Qt6::Gui
        Qt6::Qml
        Qt6::Quick
        Qt6::QuickControls2
    )

    if(ANDROID)
        set_target_properties(miora_app PROPERTIES
            QT_ANDROID_PACKAGE_NAME "com.bulldogshot10.miora"
            QT_ANDROID_MIN_SDK_VERSION 28
            QT_ANDROID_PACKAGE_SOURCE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/android"
        )

        # AppWidgetProvider stays a small Android framework adapter. It calls
        # this JNI bridge; persistence, validation and domain state live in C++.
        add_library(miora_widget SHARED android/widget/MioraWidgetNative.cpp)
        add_library(Miora::Widget ALIAS miora_widget)
        target_compile_features(miora_widget PRIVATE cxx_std_20)
        target_include_directories(miora_widget PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/include)
        target_link_libraries(miora_widget PRIVATE Miora::Core)
        set_target_properties(miora_widget PROPERTIES
            CXX_EXTENSIONS OFF
            POSITION_INDEPENDENT_CODE ON
            OUTPUT_NAME "miora_widget"
        )

        # Extra libs are deployed to APK libs/ and loaded by Qt at startup.
        # Keep the target dependency explicit so packaging cannot race the build.
        set_property(TARGET miora_app APPEND PROPERTY
            QT_ANDROID_EXTRA_LIBS "$<TARGET_FILE:miora_widget>")
        add_dependencies(miora_app miora_widget)

        # Package the ABI-matched OpenSSL 3 runtime used by encrypted backups.
        # Keep the library locations explicit in QT_ANDROID_EXTRA_LIBS; this
        # avoids relying on a helper's directory-scoped list during androiddeployqt.
        set(MIORA_OPENSSL_ROOT "${android_openssl_SOURCE_DIR}")
        if(CMAKE_BUILD_TYPE STREQUAL "Debug")
            set(MIORA_OPENSSL_ROOT "${MIORA_OPENSSL_ROOT}/no-asm")
        endif()
        set(MIORA_OPENSSL_ABI_DIR
            "${MIORA_OPENSSL_ROOT}/ssl_3/${CMAKE_ANDROID_ARCH_ABI}")
        foreach(OPENSSL_RUNTIME libcrypto_3.so libssl_3.so)
            if(NOT EXISTS "${MIORA_OPENSSL_ABI_DIR}/${OPENSSL_RUNTIME}")
                message(FATAL_ERROR
                    "Missing Android OpenSSL runtime: ${MIORA_OPENSSL_ABI_DIR}/${OPENSSL_RUNTIME}")
            endif()
        endforeach()
        target_link_libraries(miora_app PRIVATE OpenSSL::SSL OpenSSL::Crypto)
        set_property(TARGET miora_app APPEND PROPERTY QT_ANDROID_EXTRA_LIBS
            "${MIORA_OPENSSL_ABI_DIR}/libcrypto_3.so"
            "${MIORA_OPENSSL_ABI_DIR}/libssl_3.so"
        )
    endif()

    qt_finalize_executable(miora_app)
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
