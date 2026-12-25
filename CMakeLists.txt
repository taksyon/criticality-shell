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
