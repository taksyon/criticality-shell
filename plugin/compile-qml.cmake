# plugin/compile-qml.cmake
# Compiles one of the shell's QML or JS files to Qt's bytecode, for
# plugin/src/compiledqml.h to find: run by the build (the root
# CMakeLists.txt), once for each file.
#
#   cmake -DQMLCACHEGEN=... -DSOURCE=... -DOUT=... -DSTAMP=... -P compile-qml.cmake
#
# The unit is OUT/<SHA-256 of the text>.qmlc. The name is the whole of
# what keeps old code from running, so it is taken from the very copy that is
# compiled: SOURCE may be saved while the build runs.
#
# A QML file with `//@ if` lines is more than one text: Quickshell takes out
# what its conditions say as it loads the shell, and gives Qt the rest
# (Quickshell 0.3.2, QmlScanner::scanQmlFile in src/core/scan.cpp). Each of
# those texts is made here to the byte and compiled, a unit each: every
# condition of the file both true and false, whatever it asks. One made here
# otherwise than Quickshell makes it is never asked for, and that file is
# loaded as source: tools/rig/checks/check_compiled.py says so.
cmake_minimum_required(VERSION 3.21)

set(work "${STAMP}.work")
file(REMOVE_RECURSE "${work}")
file(MAKE_DIRECTORY "${work}" "${OUT}")
get_filename_component(name "${SOURCE}" NAME)
# the source as it is, and a directory for each text it is made into
file(COPY_FILE "${SOURCE}" "${work}/source")

# compile the text in ${work}/${dir}/${name}; ARGN: which one it is, to say
function(compile dir)
    set(text "${work}/${dir}/${name}")
    file(SHA256 "${text}" hash)
    # (its warnings about types are qmllint's business: tools/rig/run static)
    execute_process(
        COMMAND "${QMLCACHEGEN}" --only-bytecode -o "${work}/${dir}/unit" "${text}"
        RESULT_VARIABLE status OUTPUT_VARIABLE said ERROR_VARIABLE said)
    if(status EQUAL 0)
        file(RENAME "${work}/${dir}/unit" "${OUT}/${hash}.qmlc")
    else()
        # not the build's to judge: the shell loads it as source, and says
        # there what is wrong with it
        message(WARNING "${SOURCE}${ARGN}: not compiled, left to be loaded as source\n${said}")
    endif()
endfunction()

# The next line of `rest`, into `line`, and out of `rest`. (By hand: a list
# of lines would be cut at every semicolon too.)
macro(next_line)
    string(FIND "${rest}" "\n" end)
    if(end EQUAL -1)
        set(line "${rest}")
        set(rest "")
    else()
        string(SUBSTRING "${rest}" 0 ${end} line)
        math(EXPR end "${end} + 1")
        string(SUBSTRING "${rest}" ${end} -1 rest)
    endif()
    string(STRIP "${line}" trimmed)
endmacro()

# the conditions, each once: condition_0, condition_1, ...
set(conditions 0)
set(depth 0)
set(whole TRUE)
if(name MATCHES "\\.qml$")
    file(READ "${work}/source" text)
    set(rest "${text}")
    if(NOT text MATCHES "//@ if ")
        set(rest "")
    endif()
    while(NOT rest STREQUAL "")
        next_line()
        if(trimmed MATCHES "^//@ if (.*)$")
            set(condition "${CMAKE_MATCH_1}")
            math(EXPR depth "${depth} + 1")
            set(known FALSE)
            set(i 0)
            while(i LESS conditions)
                if("${condition_${i}}" STREQUAL "${condition}")
                    set(known TRUE)
                endif()
                math(EXPR i "${i} + 1")
            endwhile()
            if(NOT known)
                set(condition_${conditions} "${condition}")
                math(EXPR conditions "${conditions} + 1")
            endif()
        elseif(trimmed MATCHES "^//@ endif")
            math(EXPR depth "${depth} - 1")
            if(depth LESS 0)
                set(whole FALSE)
            endif()
        endif()
    endwhile()
endif()

if(NOT depth EQUAL 0 OR NOT whole)
    message(WARNING "${SOURCE}: its //@ if and //@ endif lines do not pair up, left to be loaded as source")
elseif(conditions GREATER 4)
    # (twice the texts for each: sixteen is enough for one file)
    message(WARNING "${SOURCE}: more than four conditions in its //@ if lines, left to be loaded as source")
else()
    # A bit for each condition, set where it is false. With none false the
    # file is given to Qt as it is.
    math(EXPR last "(1 << ${conditions}) - 1")
    foreach(off RANGE ${last})
        file(MAKE_DIRECTORY "${work}/${off}")
        if("${off}" EQUAL 0)
            file(COPY_FILE "${work}/source" "${work}/0/${name}")
            compile(0)
            continue()
        endif()
        set(rest "${text}")
        set(made "")
        # the `//@ if`s this line is in, and the outermost of them that is
        # false (0: none, and the line stays)
        set(depth 0)
        set(masked 0)
        while(NOT rest STREQUAL "")
            next_line()
            set(mask "${masked}")
            if(trimmed MATCHES "^//@ if (.*)$")
                set(condition "${CMAKE_MATCH_1}")
                math(EXPR depth "${depth} + 1")
                set(i 0)
                while(i LESS conditions)
                    math(EXPR is_false "(${off} >> ${i}) & 1")
                    if("${condition_${i}}" STREQUAL "${condition}" AND is_false AND masked EQUAL 0)
                        # (this line itself stays)
                        set(masked "${depth}")
                    endif()
                    math(EXPR i "${i} + 1")
                endwhile()
            elseif(trimmed MATCHES "^//@ endif")
                # (the one that ends it stays too)
                if(depth EQUAL masked)
                    set(masked 0)
                    set(mask 0)
                endif()
                math(EXPR depth "${depth} - 1")
            endif()
            if(mask EQUAL 0)
                string(APPEND made "${line}\n")
            else()
                string(APPEND made "// MASKED: ${line}\n")
            endif()
        endwhile()
        file(WRITE "${work}/${off}/${name}" "${made}")
        compile(${off} ", as one text of its //@ if lines")
    endforeach()
endif()

file(REMOVE_RECURSE "${work}")
file(TOUCH "${STAMP}")
