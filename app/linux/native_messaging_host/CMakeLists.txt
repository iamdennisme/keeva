cmake_minimum_required(VERSION 3.14)
project(KeevaNativeMessagingHost LANGUAGES CXX)

add_executable(KeevaNativeMessagingHost
  "main.cc"
)

if(COMMAND apply_standard_settings)
  apply_standard_settings(KeevaNativeMessagingHost)
else()
  target_compile_features(KeevaNativeMessagingHost PUBLIC cxx_std_17)
  target_compile_options(KeevaNativeMessagingHost PRIVATE -Wall -Wextra -Werror -Wno-unused-parameter)
endif()

if(NOT DEFINED KEEVA_NATIVE_HOST_LIB OR "${KEEVA_NATIVE_HOST_LIB}" STREQUAL "")
  get_filename_component(_KEEVA_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/../../.." ABSOLUTE)
  if("${FLUTTER_TARGET_PLATFORM}" STREQUAL "linux-arm64")
    set(_KEEVA_NH_TARGET "aarch64-unknown-linux-gnu")
  else()
    set(_KEEVA_NH_TARGET "x86_64-unknown-linux-gnu")
  endif()
  set(KEEVA_NATIVE_HOST_LIB "${_KEEVA_ROOT}/target/${_KEEVA_NH_TARGET}/release/libkeeva_native_host.a")
endif()

target_link_libraries(KeevaNativeMessagingHost PRIVATE
  "${KEEVA_NATIVE_HOST_LIB}"
  dl
  pthread
)
