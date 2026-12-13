# Native SendSpin engine: sendspin-cpp (the protocol reference implementation)
# plus a JNI bridge. The library is fetched pinned to a release commit; its own
# dependencies (ArduinoJson, micro-flac, micro-opus, IXWebSocket) are fetched
# transitively by its build.
cmake_minimum_required(VERSION 3.22)
project(kiosk_satellite_native LANGUAGES C CXX ASM)

# Hide internal symbols across static dependencies so the linker drops
# unreferenced functions, data and symbol tables while keeping JNIEXPORT
# and explicit default-visibility FFI entry points.
set(CMAKE_C_VISIBILITY_PRESET hidden)
set(CMAKE_CXX_VISIBILITY_PRESET hidden)
set(CMAKE_VISIBILITY_INLINES_HIDDEN ON)
add_compile_options(-ffunction-sections -fdata-sections)
add_link_options(-Wl,--gc-sections -Wl,--exclude-libs,ALL)

include(FetchContent)

# v0.7.0
FetchContent_Declare(
    sendspin_cpp
    GIT_REPOSITORY https://github.com/Sendspin/sendspin-cpp.git
    GIT_TAG        254603c283bc137aa2f748ff5b2c99a39c56faf2
)

# Player, controller, metadata and artwork are the roles the app uses. The
# artwork role carries the cover as bytes for a kiosk that cannot reach the
# metadata's artwork_url. The spectrum tap runs on decoded PCM in the shell, so
# the color and visualizer roles stay out of the binary.
set(SENDSPIN_ENABLE_ARTWORK ON CACHE BOOL "" FORCE)
set(SENDSPIN_ENABLE_COLOR OFF CACHE BOOL "" FORCE)
set(SENDSPIN_ENABLE_VISUALIZER OFF CACHE BOOL "" FORCE)

FetchContent_MakeAvailable(sendspin_cpp)

# Soft sync corrects one frame per chunk, which a clock drifting faster than
# that outruns, so the error climbs to a hard sync and an audible skip. The
# patch scales the correction with the error. Restoring the two files first
# keeps this safe across repeated CMake configuration runs and patch edits.
set(sendspin_sync_patch "${CMAKE_CURRENT_LIST_DIR}/patches/sendspin-soft-sync-scale.patch")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${sendspin_sync_patch}")
execute_process(
    COMMAND git checkout -- src/sync_task.cpp src/sync_task.h
    WORKING_DIRECTORY "${sendspin_cpp_SOURCE_DIR}"
    OUTPUT_QUIET ERROR_QUIET)
execute_process(
    COMMAND git apply "${sendspin_sync_patch}"
    WORKING_DIRECTORY "${sendspin_cpp_SOURCE_DIR}"
    RESULT_VARIABLE sendspin_sync_result ERROR_VARIABLE sendspin_sync_error)
if(NOT sendspin_sync_result EQUAL 0)
    message(FATAL_ERROR "Cannot apply sendspin-cpp soft sync patch: ${sendspin_sync_error}")
endif()

# IXWebSocket's server closes its listening socket in stop() and on listen()
# errors without forgetting the number, and its destructor stops it again.
# sendspin-cpp stops the server and then destroys it, so the same number was
# closed twice. A file opened on it in between, such as a Java FileInputStream,
# was closed too, and fdsan aborted the app. The patch closes it once.
FetchContent_GetProperties(ixwebsocket)
set(ixwebsocket_fd_patch "${CMAKE_CURRENT_LIST_DIR}/patches/ixwebsocket-server-fd-close-once.patch")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${ixwebsocket_fd_patch}")
execute_process(
    COMMAND git checkout -- ixwebsocket/IXSocketServer.cpp ixwebsocket/IXSocketServer.h
    WORKING_DIRECTORY "${ixwebsocket_SOURCE_DIR}"
    OUTPUT_QUIET ERROR_QUIET)
execute_process(
    COMMAND git apply "${ixwebsocket_fd_patch}"
    WORKING_DIRECTORY "${ixwebsocket_SOURCE_DIR}"
    RESULT_VARIABLE ixwebsocket_fd_result ERROR_VARIABLE ixwebsocket_fd_error)
if(NOT ixwebsocket_fd_result EQUAL 0)
    message(FATAL_ERROR "Cannot apply IXWebSocket server fd patch: ${ixwebsocket_fd_error}")
endif()

add_library(sendspin_jni SHARED sendspin_jni.cpp)

target_compile_features(sendspin_jni PRIVATE cxx_std_20)
target_compile_options(sendspin_jni PRIVATE -Wall -Wextra)

find_library(log-lib log)
target_link_libraries(sendspin_jni PRIVATE sendspin ${log-lib})

# Standalone regression for the Sendspin server closing its listening socket
# twice. Build this target explicitly and run it on Android.
add_executable(sendspin_server_stop_test EXCLUDE_FROM_ALL
    ../../test/cpp/sendspin_server_stop_test.cpp)
target_compile_features(sendspin_server_stop_test PRIVATE cxx_std_17)
target_link_libraries(sendspin_server_stop_test PRIVATE ixwebsocket)

add_library(kiosk_wake_fft SHARED
    wake_fft.cpp micro_fft.cpp log_mel.cpp micro_frontend.cpp)
target_compile_features(kiosk_wake_fft PRIVATE cxx_std_17)
target_compile_options(kiosk_wake_fft PRIVATE
    -Wall -Wextra -fno-fast-math -ffp-contract=off)

# QR and 1D/2D barcode reader (BarcodeScanner.kt) backed by zxing-cpp v2.3.0.
# Writers stay available as static objects only for EXCLUDE_FROM_ALL tests.
# --gc-sections strips all unreferenced writer code out of libkiosk_barcode.so.
set(ZXING_READERS ON CACHE BOOL "" FORCE)
set(ZXING_WRITERS "OLD" CACHE STRING "" FORCE)
set(ZXING_USE_BUNDLED_ZINT OFF CACHE BOOL "" FORCE)
set(ZXING_EXAMPLES OFF CACHE BOOL "" FORCE)
set(ZXING_BLACKBOX_TESTS OFF CACHE BOOL "" FORCE)
set(ZXING_UNIT_TESTS OFF CACHE BOOL "" FORCE)
set(ZXING_PYTHON_MODULE OFF CACHE BOOL "" FORCE)
set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)
FetchContent_Declare(
    zxing_cpp
    GIT_REPOSITORY https://github.com/zxing-cpp/zxing-cpp.git
    GIT_TAG        d6068bcebeb8fd9f0d35a99b00d202be86a14dbe
)
FetchContent_MakeAvailable(zxing_cpp)

add_library(kiosk_barcode SHARED barcode_jni.cpp)
target_compile_features(kiosk_barcode PRIVATE cxx_std_20)
target_compile_options(kiosk_barcode PRIVATE -Wall -Wextra)
target_link_libraries(kiosk_barcode PRIVATE ZXing::ZXing ${log-lib})

# Standalone barcode decoder check. Build this target explicitly and run it on Android.
add_executable(kiosk_barcode_test EXCLUDE_FROM_ALL
    ../../test/cpp/barcode_decode_test.cpp)
target_compile_features(kiosk_barcode_test PRIVATE cxx_std_20)
target_link_libraries(kiosk_barcode_test PRIVATE ZXing::ZXing)

# Software echo cancellation for realtime conversations (SoftwareEcho.kt):
# WebRTC's audio processing module and a JNI bridge.
include(webrtc_apm.cmake)

add_library(kiosk_echo SHARED echo_jni.cpp)
target_compile_features(kiosk_echo PRIVATE cxx_std_17)
target_compile_options(kiosk_echo PRIVATE -Wall -Wextra)
target_link_libraries(kiosk_echo PRIVATE webrtc_apm ${log-lib})

option(KIOSK_ECHO_PROTOTYPE "Use the experimental canceller for duplex audio tests" OFF)
option(KIOSK_ECHO_PROTOTYPE_REALTIME "Include realtime voice in experimental acoustic tests" OFF)
if(KIOSK_ECHO_PROTOTYPE_REALTIME AND NOT KIOSK_ECHO_PROTOTYPE)
    message(FATAL_ERROR "Realtime prototype tests require KIOSK_ECHO_PROTOTYPE")
endif()
if(KIOSK_ECHO_PROTOTYPE)
    target_sources(kiosk_echo PRIVATE kiosk_echo_prototype.cpp)
    target_compile_definitions(kiosk_echo PRIVATE KIOSK_ECHO_PROTOTYPE=1)
    if(KIOSK_ECHO_PROTOTYPE_REALTIME)
        target_compile_definitions(kiosk_echo PRIVATE KIOSK_ECHO_PROTOTYPE_REALTIME=1)
    endif()
endif()

# Standalone DSP regression. Build this target explicitly and run it on Android.
add_executable(kiosk_echo_comfort_test EXCLUDE_FROM_ALL
    ../../test/cpp/echo_comfort_noise_test.cpp)
target_compile_features(kiosk_echo_comfort_test PRIVATE cxx_std_17)
target_link_libraries(kiosk_echo_comfort_test PRIVATE webrtc_apm ${log-lib})

# Experimental canceller, kept outside the app until acoustic validation passes.
add_executable(kiosk_echo_prototype_test EXCLUDE_FROM_ALL
    kiosk_echo_prototype.cpp ../../test/cpp/echo_prototype_test.cpp)
target_compile_features(kiosk_echo_prototype_test PRIVATE cxx_std_17)
target_compile_options(kiosk_echo_prototype_test PRIVATE -Wall -Wextra)

# LocalVQE's GTCRN-AEC as the echo canceller (SoftwareEcho.kt), with AEC3 as
# the fallback. Last in this file: its 32-bit ARM compile flag applies to the
# targets created after it.
include(localvqe.cmake)
target_sources(kiosk_echo PRIVATE ${LOCALVQE_API_SOURCE})
target_compile_definitions(kiosk_echo PRIVATE KIOSK_LOCALVQE=1 LOCALVQE_BUILD)
target_link_libraries(kiosk_echo PRIVATE dvqe_graph)
