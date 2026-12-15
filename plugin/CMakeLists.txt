# Criticality QML module: native pieces of the shell.
#   PlantMonitor  CPU / memory / temperature / load, read from /proc and /sys
#   LockKeys      Caps Lock / Num Lock from the keyboard LEDs (any compositor)
#   SevenSegment  slanted 7-segment LED display with a blurred glow
#   HexCell       one hexagonal fuel assembly (workspace cell) with glow
#   ArcGauge      270 degree analogue dial
#   StripChart    scrolling chart recorder
#   LogindSession logind's Lock / Unlock / PrepareForSleep, for the lock screen
#   Telemetry     network throughput, filesystems and GPUs, for the dashboard
#   Snapshot      crops and saves a grab of the frozen screen (screenshots)
#   AudioMeter    VU levels, spectrum and tone of what's playing (PipeWire)
#   Logger        the shell's log file: Qt messages, heartbeat, watchdog
#   ProcessMonitor  the busiest processes, for the fuel channels
#   PowerMeter    watts drawn, from the battery or RAPL

qt_add_qml_module(criticality
    URI Criticality
    VERSION 1.0
    # the plugin is the backing library: one .so to install
    PLUGIN_TARGET criticality
    OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/qml/Criticality"
    SOURCES
        src/glow.h src/glow.cpp
        src/plantmonitor.h src/plantmonitor.cpp
        src/lockkeys.h src/lockkeys.cpp
        src/sevensegment.h src/sevensegment.cpp
        src/hexcell.h src/hexcell.cpp
        src/arcgauge.h src/arcgauge.cpp
        src/stripchart.h src/stripchart.cpp
        src/logindsession.h src/logindsession.cpp
        src/telemetry.h src/telemetry.cpp
        src/snapshot.h src/snapshot.cpp
        src/audiometer.h src/audiometer.cpp
        src/logger.h src/logger.cpp
        src/procmonitor.h src/procmonitor.cpp
        src/powermeter.h src/powermeter.cpp
)

find_package(PkgConfig REQUIRED)
pkg_check_modules(PIPEWIRE REQUIRED IMPORTED_TARGET libpipewire-0.3)

target_compile_features(criticality PRIVATE cxx_std_20)
target_include_directories(criticality PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/src")
target_compile_definitions(criticality PRIVATE CRITICALITY_VERSION="${PROJECT_VERSION}")
target_link_libraries(criticality PRIVATE Qt6::Quick Qt6::DBus PkgConfig::PIPEWIRE)
if(CMAKE_CXX_COMPILER_ID MATCHES "GNU|Clang")
    target_compile_options(criticality PRIVATE -Wall -Wextra -Wpedantic)
endif()

install(TARGETS criticality
    LIBRARY DESTINATION "${INSTALL_QMLDIR}/Criticality")
install(FILES
    "${CMAKE_BINARY_DIR}/qml/Criticality/qmldir"
    "${CMAKE_BINARY_DIR}/qml/Criticality/criticality.qmltypes"
    DESTINATION "${INSTALL_QMLDIR}/Criticality")
