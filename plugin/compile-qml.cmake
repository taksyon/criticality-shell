# plugin/compile-qml.cmake
# Compiles one of the shell's QML or JS files to Qt's bytecode, for
# plugin/src/compiledqml.h to find: run by the build (the root
# CMakeLists.txt), once for each file.
#
#   cmake -DQMLCACHEGEN=... -DSOURCE=... -DOUT=... -DSTAMP=... -P compile-qml.cmake
#
# The unit is OUT/<SHA-256 of the source>.qmlc. The name is the whole of
# what keeps old code from running, so it is taken from the very copy that is
# compiled: SOURCE may be saved while the build runs.
cmake_minimum_required(VERSION 3.21)

set(work "${STAMP}.work")
file(REMOVE_RECURSE "${work}")
file(MAKE_DIRECTORY "${work}" "${OUT}")
get_filename_component(name "${SOURCE}" NAME)
file(COPY_FILE "${SOURCE}" "${work}/${name}")
file(SHA256 "${work}/${name}" hash)

# Quickshell rewrites a file with `//@ if` lines before Qt sees it, so what
# such a file says is not known here
file(STRINGS "${work}/${name}" masked REGEX "^[ \t]*//@ (if|endif)" LIMIT_COUNT 1)
if(masked)
    message(STATUS "${SOURCE}: has //@ if lines, left to be loaded as source")
else()
    # (its warnings about types are qmllint's business: tools/rig/run static)
    execute_process(
        COMMAND "${QMLCACHEGEN}" --only-bytecode -o "${work}/unit" "${work}/${name}"
        RESULT_VARIABLE status OUTPUT_VARIABLE said ERROR_VARIABLE said)
    if(status EQUAL 0)
        file(RENAME "${work}/unit" "${OUT}/${hash}.qmlc")
    else()
        # not the build's to judge: the shell loads it as source, and says
        # there what is wrong with it
        message(WARNING "${SOURCE}: not compiled, left to be loaded as source\n${said}")
    endif()
endif()

file(REMOVE_RECURSE "${work}")
file(TOUCH "${STAMP}")
