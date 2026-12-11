cmake_minimum_required(VERSION 3.14)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME} WIN32
  "flutter_window.cpp"
  "main.cpp"
  "utils.cpp"
  "win32_window.cpp"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
  "Runner.rc"
  "runner.exe.manifest"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# The Windows data directory and the app's native title share the branch identity.
set(RELEASE_CHANNEL_FILE "${CMAKE_CURRENT_SOURCE_DIR}/../../lib/core/config/release_channel.dart")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${RELEASE_CHANNEL_FILE}")
file(STRINGS "${RELEASE_CHANNEL_FILE}" RELEASE_CHANNEL_DECLARATION
     REGEX "^const releaseChannel = '(dev|tst|prd)';$")
if(NOT RELEASE_CHANNEL_DECLARATION MATCHES "'(dev|tst|prd)'")
  message(FATAL_ERROR "Missing POS release channel")
endif()
set(KALLAH_PRODUCT_NAME "KALLAH POS")
if(NOT CMAKE_MATCH_1 STREQUAL "prd")
  string(TOUPPER "${CMAKE_MATCH_1}" RELEASE_LABEL)
  string(APPEND KALLAH_PRODUCT_NAME " ${RELEASE_LABEL}")
endif()
target_compile_definitions(${BINARY_NAME} PRIVATE "KALLAH_PRODUCT_NAME=\"${KALLAH_PRODUCT_NAME}\"")

# Add preprocessor definitions for the build version.
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION=\"${FLUTTER_VERSION}\"")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}")

# Disable Windows macros that collide with C++ standard library functions.
target_compile_definitions(${BINARY_NAME} PRIVATE "NOMINMAX")

# Add dependency libraries and include directories. Add any application-specific
# dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter flutter_wrapper_app)
target_link_libraries(${BINARY_NAME} PRIVATE "dwmapi.lib")
target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

# Run the Flutter tool portions of the build. This must not be removed.
add_dependencies(${BINARY_NAME} flutter_assemble)
