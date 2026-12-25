cmake_minimum_required(VERSION 3.20)
project(keeva_installer_stub LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

if(NOT DEFINED KEEVA_INSTALLER_LIB)
  message(FATAL_ERROR "Set KEEVA_INSTALLER_LIB to the compiled keeva_installer.lib path.")
endif()

if(NOT DEFINED WEBVIEW2_SDK_DIR)
  message(FATAL_ERROR "Set WEBVIEW2_SDK_DIR to the extracted Microsoft.Web.WebView2 NuGet package directory.")
endif()

if(CMAKE_SYSTEM_PROCESSOR MATCHES "ARM64|arm64|aarch64")
  set(_WV2_ARCH "arm64")
else()
  set(_WV2_ARCH "x64")
endif()

add_executable(keeva_installer_stub WIN32
  "main.cpp"
  "installer.rc"
  "installer.exe.manifest"
)

set_property(TARGET keeva_installer_stub PROPERTY
  MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>"
)

target_compile_definitions(keeva_installer_stub PRIVATE UNICODE _UNICODE NOMINMAX WIN32_LEAN_AND_MEAN)
target_compile_options(keeva_installer_stub PRIVATE /W4 /WX /utf-8 /EHsc)
target_include_directories(keeva_installer_stub PRIVATE "${WEBVIEW2_SDK_DIR}/build/native/include")

target_link_libraries(keeva_installer_stub PRIVATE
  "${KEEVA_INSTALLER_LIB}"
  "${WEBVIEW2_SDK_DIR}/build/native/${_WV2_ARCH}/WebView2LoaderStatic.lib"
  "dwmapi.lib"
  "ole32.lib"
  "shell32.lib"
  "shlwapi.lib"
  "advapi32.lib"
  "user32.lib"
  "ws2_32.lib"
  "userenv.lib"
  "ntdll.lib"
  "bcrypt.lib"
)
