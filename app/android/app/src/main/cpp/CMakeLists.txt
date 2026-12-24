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

# Sendspin 1.0 (Noise KKpsk2, zero-alloc protocol task, outbound-only mode)
FetchContent_Declare(
    sendspin_cpp
    GIT_REPOSITORY https://github.com/Sendspin/sendspin-cpp.git
    GIT_TAG        58c36622912498c62dd6a4a7f1ee5f091f8d7a14
)

# Player, controller, metadata and artwork are the roles the app uses. The
# artwork role carries the cover as bytes for a kiosk that cannot reach the
# metadata's artwork_url. The spectrum tap runs on decoded PCM in the shell, so
# the color, visualizer and source roles stay out of the binary.
set(SENDSPIN_ENABLE_ARTWORK ON CACHE BOOL "" FORCE)
set(SENDSPIN_ENABLE_COLOR OFF CACHE BOOL "" FORCE)
set(SENDSPIN_ENABLE_VISUALIZER OFF CACHE BOOL "" FORCE)
set(SENDSPIN_ENABLE_SOURCE OFF CACHE BOOL "" FORCE)
# Use stack alloca in Opus instead of _Thread_local pseudostack, avoiding
# emulated TLS (__emutls_get_address) calls on every CELT/SILK macro on ARMv7.
set(OPUS_ALLOCATION_MODE "USE_ALLOCA" CACHE STRING "" FORCE)

# Drop any working-tree patch from a prior pinned commit before FetchContent's
# git update runs, so bumping GIT_TAG never conflicts on git stash pop.
foreach(dep_dir IN ITEMS "${FETCHCONTENT_BASE_DIR}/sendspin_cpp-src"
                         "${FETCHCONTENT_BASE_DIR}/ixwebsocket-src"
                         "${FETCHCONTENT_BASE_DIR}/noise_c-src")
    if(EXISTS "${dep_dir}/.git")
        execute_process(
            COMMAND git reset --hard -q
            WORKING_DIRECTORY "${dep_dir}"
            OUTPUT_QUIET ERROR_QUIET)
    endif()
endforeach()

FetchContent_MakeAvailable(sendspin_cpp)

# noise-c's noise_pattern_expand calls memchr(base_pattern + 2, NOISE_TOKEN_END,
# 62) on static pattern arrays shorter than 64 bytes. Under Clang -O2 inlining,
# Android Bionic's FORTIFY __memchr_chk sees the 10-byte object size of
# noise_pattern_KK + 2 and aborts before scanning for NOISE_TOKEN_END.
FetchContent_GetProperties(noise_c)
set(noise_c_fortify_patch "${CMAKE_CURRENT_LIST_DIR}/patches/noise-c-fortify-memchr.patch")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${noise_c_fortify_patch}")
execute_process(
    COMMAND git checkout -- src/protocol/patterns.c
    WORKING_DIRECTORY "${noise_c_SOURCE_DIR}"
    OUTPUT_QUIET ERROR_QUIET)
execute_process(
    COMMAND git apply "${noise_c_fortify_patch}"
    WORKING_DIRECTORY "${noise_c_SOURCE_DIR}"
    RESULT_VARIABLE noise_c_patch_result ERROR_VARIABLE noise_c_patch_error)
if(NOT noise_c_patch_result EQUAL 0)
    message(FATAL_ERROR "Cannot apply noise-c FORTIFY patch: ${noise_c_patch_error}")
endif()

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

add_library(sendspin_jni SHARED sendspin_jni.cpp)

target_compile_features(sendspin_jni PRIVATE cxx_std_20)
target_compile_options(sendspin_jni PRIVATE -Wall -Wextra $<$<NOT:$<CONFIG:Debug>>:-O3>)

find_library(log-lib log)
target_link_libraries(sendspin_jni PRIVATE sendspin ${log-lib})

# Enable ARM NEON fixed-point intrinsics in micro_opus and override the -O2
# flags appended by micro_flac/micro_opus/RelWithDebInfo with -O3 for release
# and profile builds.
if(TARGET micro_opus AND (ANDROID_ABI STREQUAL "arm64-v8a" OR ANDROID_ABI STREQUAL "armeabi-v7a"))
    FetchContent_GetProperties(micro_opus)
    set(opus_staged "${micro_opus_BINARY_DIR}/opus-staged")
    if(EXISTS "${opus_staged}/celt/arm/celt_neon_intr.c")
        get_target_property(opus_defs micro_opus COMPILE_DEFINITIONS)
        if(opus_defs)
            list(REMOVE_ITEM opus_defs "OPUS_HAVE_RTCD=0" "OPUS_HAVE_RTCD")
            set_target_properties(micro_opus PROPERTIES COMPILE_DEFINITIONS "${opus_defs}")
        endif()
        target_compile_definitions(micro_opus PRIVATE
            OPUS_ARM_MAY_HAVE_NEON_INTR
            OPUS_ARM_PRESUME_NEON_INTR)
        target_sources(micro_opus PRIVATE
            "${opus_staged}/celt/arm/celt_neon_intr.c"
            "${opus_staged}/celt/arm/pitch_neon_intr.c"
            "${opus_staged}/silk/arm/biquad_alt_neon_intr.c"
            "${opus_staged}/silk/arm/LPC_inv_pred_gain_neon_intr.c"
            "${opus_staged}/silk/arm/NSQ_del_dec_neon_intr.c"
            "${opus_staged}/silk/arm/NSQ_neon.c"
            "${opus_staged}/silk/fixed/arm/warped_autocorrelation_FIX_neon_intr.c")
        if(ANDROID_ABI STREQUAL "armeabi-v7a")
            target_compile_options(micro_opus PRIVATE -mfpu=neon)
        endif()
    endif()
endif()

foreach(perf_target IN ITEMS sendspin micro_flac micro_opus micro_ogg_demuxer noise_c)
    if(TARGET ${perf_target})
        target_compile_options(${perf_target} PRIVATE $<$<NOT:$<CONFIG:Debug>>:-O3>)
    endif()
endforeach()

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
    -O3 -Wall -Wextra -fno-fast-math -ffp-contract=off)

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
target_compile_options(kiosk_echo PRIVATE -Wall -Wextra $<$<NOT:$<CONFIG:Debug>>:-O3>)
if(ANDROID_ABI STREQUAL "armeabi-v7a")
    target_compile_options(kiosk_echo PRIVATE -mfpu=neon)
endif()
if(TARGET webrtc_apm)
    target_compile_options(webrtc_apm PRIVATE $<$<NOT:$<CONFIG:Debug>>:-O3>)
endif()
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
foreach(vqe_target IN ITEMS dvqe_graph ggml ggml-cpu ggml-base)
    if(TARGET ${vqe_target})
        target_compile_options(${vqe_target} PRIVATE $<$<NOT:$<CONFIG:Debug>>:-O3>)
    endif()
endforeach()
