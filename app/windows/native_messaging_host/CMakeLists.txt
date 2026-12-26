cmake_minimum_required(VERSION 3.14)
project(native_messaging_host LANGUAGES CXX RC)

add_executable(KeevaNativeMessagingHost
  "main.cpp"
  "helper.rc"
  "helper.exe.manifest"
)

apply_standard_settings(KeevaNativeMessagingHost)

if(DEFINED FLUTTER_VERSION)
  target_compile_definitions(KeevaNativeMessagingHost PRIVATE "FLUTTER_VERSION=\"${FLUTTER_VERSION}\"")
endif()
if(DEFINED FLUTTER_VERSION_MAJOR)
  target_compile_definitions(KeevaNativeMessagingHost PRIVATE "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}")
endif()
if(DEFINED FLUTTER_VERSION_MINOR)
  target_compile_definitions(KeevaNativeMessagingHost PRIVATE "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}")
endif()
if(DEFINED FLUTTER_VERSION_PATCH)
  target_compile_definitions(KeevaNativeMessagingHost PRIVATE "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}")
endif()
if(DEFINED FLUTTER_VERSION_BUILD)
  target_compile_definitions(KeevaNativeMessagingHost PRIVATE "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}")
endif()

if(NOT DEFINED KEEVA_NATIVE_HOST_LIB OR "${KEEVA_NATIVE_HOST_LIB}" STREQUAL "")
  get_filename_component(_KEEVA_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/../../.." ABSOLUTE)
  if("${FLUTTER_TARGET_PLATFORM}" STREQUAL "windows-arm64")
    set(_KEEVA_NH_TARGET "aarch64-pc-windows-msvc")
  else()
    set(_KEEVA_NH_TARGET "x86_64-pc-windows-msvc")
  endif()
  set(KEEVA_NATIVE_HOST_LIB "${_KEEVA_ROOT}/target/${_KEEVA_NH_TARGET}/release/keeva_native_host.lib")
endif()

target_link_libraries(KeevaNativeMessagingHost PRIVATE
  "${KEEVA_NATIVE_HOST_LIB}"
  "advapi32.lib"
  "bcrypt.lib"
  "crypt32.lib"
  "ntdll.lib"
  "shell32.lib"
  "synchronization.lib"
  "user32.lib"
  "userenv.lib"
  "wintrust.lib"
  "ws2_32.lib"
)

set_target_properties(KeevaNativeMessagingHost PROPERTIES
  RUNTIME_OUTPUT_DIRECTORY_DEBUG "${CMAKE_BINARY_DIR}/runner/Debug"
  RUNTIME_OUTPUT_DIRECTORY_PROFILE "${CMAKE_BINARY_DIR}/runner/Profile"
  RUNTIME_OUTPUT_DIRECTORY_RELEASE "${CMAKE_BINARY_DIR}/runner/Release"
)
