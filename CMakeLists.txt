# CMakeLists.txt
cmake_minimum_required(VERSION 3.21)
# C for the wayland-scanner code of the on-screen keyboard's protocols
project(criticality-shell VERSION 0.10.0 LANGUAGES C CXX)

find_package(Qt6 6.5 REQUIRED COMPONENTS Quick DBus)
qt_standard_project_setup(REQUIRES 6.5)

include(GNUInstallDirs)

# Where things go on `cmake --install`. The defaults suit a system install
# (`-DCMAKE_INSTALL_PREFIX=/usr`); override them to install per user.
set(INSTALL_QMLDIR "${CMAKE_INSTALL_LIBDIR}/qt6/qml"
    CACHE STRING "QML import directory for the Criticality module")
set(INSTALL_QSCONFDIR "${CMAKE_INSTALL_SYSCONFDIR}/xdg/quickshell/criticality"
    CACHE STRING "Quickshell config directory for the shell's QML")
option(INSTALL_SHELL "Install the QML shell as well as the plugin" ON)

add_subdirectory(plugin)

# The performance page's privileged view of an Intel GPU: installed plain,
# and given CAP_PERFMON by the NixOS module (nix/nixos-module.nix) or by
# hand (`setcap cap_perfmon+ep`). The shell runs it only if it can.
add_executable(crit-gpu-sampler helper/crit-gpu-sampler.c)
install(TARGETS crit-gpu-sampler RUNTIME DESTINATION "${CMAKE_INSTALL_LIBEXECDIR}")

if(INSTALL_SHELL)
    # The shell's QML, compiled to bytecode: parsing it all took 0.8 s of a
    # 2 s start. plugin/src/compiledqml.h says how the units are found, and
    # why one can never stand in for a source that has changed; the
    # source is installed and needed all the same. The directory is named
    # after Qt's version, which the bytecode is private to. (Not shell.qml:
    # it is read before the plugin is there.)
    set(units "${CMAKE_BINARY_DIR}/qml/Criticality/compiled")
    file(GLOB_RECURSE sources CONFIGURE_DEPENDS RELATIVE "${CMAKE_SOURCE_DIR}"
        components/*.qml components/*.js config/*.qml config/*.js
        modules/*.qml modules/*.js services/*.qml services/*.js)
    set(stamps "")
    foreach(source IN LISTS sources)
        set(stamp "${CMAKE_BINARY_DIR}/compiled-stamps/${source}.stamp")
        add_custom_command(OUTPUT "${stamp}"
            COMMAND "${CMAKE_COMMAND}" "-DQMLCACHEGEN=$<TARGET_FILE:Qt6::qmlcachegen>"
                "-DSOURCE=${CMAKE_SOURCE_DIR}/${source}" "-DOUT=${units}/${Qt6_VERSION}" "-DSTAMP=${stamp}"
                -P "${CMAKE_SOURCE_DIR}/plugin/compile-qml.cmake"
            DEPENDS "${source}" plugin/compile-qml.cmake
            COMMENT "Compiling ${source}"
            VERBATIM)
        list(APPEND stamps "${stamp}")
    endforeach()
    add_custom_target(compiled-qml ALL DEPENDS ${stamps})
    install(DIRECTORY "${units}" DESTINATION "${INSTALL_QMLDIR}/Criticality")

    install(FILES shell.qml DESTINATION "${INSTALL_QSCONFDIR}")
    install(DIRECTORY assets components config hypr modules services
        DESTINATION "${INSTALL_QSCONFDIR}")
    # the scheme drawn from the wallpaper (services/Colours.qml runs it)
    install(PROGRAMS tools/gen-schemes.py DESTINATION "${INSTALL_QSCONFDIR}/tools")
    # the document reader as an application, for text/markdown: its Exec
    # runs `crit-shell read`, from PATH (nix/package.nix makes it the
    # package's own)
    install(FILES packaging/criticality-reader.desktop DESTINATION "${CMAKE_INSTALL_DATADIR}/applications")
endif()
