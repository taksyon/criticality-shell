# plugin/CMakeLists.txt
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
#   Retouch       marks drawn on a screenshot: pen, arrows, shapes, text, blur, crop
#   RetouchLens   its picture's pixels under the pointer, magnified (the picker's)
#   AudioMeter    VU levels, spectrum and tone of what's playing (PipeWire)
#   Logger        the shell's log file: Qt messages, heartbeat, watchdog
#   LastCall      the shell is about to go: what waits is written now, on a signal too
#   ProcessMonitor  the busiest processes, for the fuel channels
#   NetSockets    every TCP and UDP socket (sock_diag) and /proc/net/dev, for
#                 the effluent monitor, read off the GUI thread
#   PowerMeter    watts drawn, from the battery or RAPL
#   InputMethod   the on-screen keyboard's input method and virtual keyboard
#   SoundBoard    the panel sounds: WAV files mixed into one PipeWire stream
#   KeyInfo       names for keysyms and Qt keys, for the key trace
#   WebLink       a web address made safe to hand to a browser (services/Links.qml)
#   Terminal      a shell on a pty, drawn from libvterm's screen (the dashboard's tray)
#   CodeFiles     the text editor's file probe, language detection and project roots
#   CodeDocument  one editor buffer: file IO, editing helpers, find, recovery copies
#   CodeHighlighter  KSyntaxHighlighting coloured from the scheme (internal to
#                 CodeDocument)
#   CodeGutter    the editor's line numbers, fault lamps and current line
#   CodeMarks     the editor's find matches and fault squiggles, under the text
#   LanguageClient  one language server process and the JSON-RPC to it
#   LanguagePool  the editor's server and formatter tables, one server per project
#   CodeAssist    one buffer's link to its server: sync, faults, completion,
#                 hover, definition, formatting
#   CodeHover     its question what a word is, put to the server when it can
#                 answer, and to the shell's own docs (internal to CodeAssist;
#                 worddocs: the tables of assets/docs, pythondocs: python's
#                 own, hovertidy: the answers made one)
#   CodeWithin    the same question of a word on the card that answered it
#                 (internal to CodeAssist)
#   Formatter     runs an external formatter over a buffer's text
#   DirModel      one directory for the file manager: read, sorted and watched
#                 off the GUI thread
#   FileOps       the file manager's jobs: copy, move, trash, delete, with
#                 progress, cancel, name-clash questions and undo
#   MarkdownInk   colours by Markdown element for a MarkdownText TextEdit
#   MarkdownHtml  the document reader's inline HTML (internal to MarkdownInk)
#   PictureBudget the pictures one page of the document reader may draw
#   MarkdownBlocks  Markdown cut into paragraphs and blocks of code, changed
#                 only where the text changed (components/Markdown.qml)
#   MarkdownTasks the boxes of a text's task lists, and the text with one ticked
#   LyricSheet    a track's lyrics read into lines: plain text, LRC, applesauce's
#                 JSON (services/Lyrics.qml)
#   LeadInk       the slash command at the head of a message being typed, in its
#                 colour (modules/assistant/MessageBox.qml)
#   PathLinks     paths in a reply's words made links once they are there,
#                 asked off the GUI thread and kept (MarkdownInk, PathLink)
#   Transcript    an assistant conversation's rows (services/Assistant.qml)
#   JournalModel  the journal viewer's lines: a bounded buffer, filtered
#   NotifHistory  the event log's record: notifications newest first, bounded,
#                 with the unread and popup counts
#   ZoneClock     time zones for the converter, from Qt's zone data
#   FileFacts     what a path is, asked without opening it
#   ShotStore     the pictures of the shift log's orders: stored as WebP, moved
#                 into the machines' shared folder, thrown away, off the GUI thread
#   DiffModel     two files, or a file and a git revision, compared as
#                 side-by-side rows with word marks, off the GUI thread
#   WorkOrderRows the shift log's work orders as its list's rows: searched,
#                 sorted, grouped and cut into rows of cards
#   AppCatalogue  the launcher's search over the desktop entries: ranked in C++
#   LauncherModel the launcher's rows, changed in place a keystroke at a time
#   SystemMonitor the parameter display's readings of /proc and /sys, a job at
#                 a time on a worker thread (sysreader: what reads them, a
#                 file a kind of hardware), and their histories
#   TraceChart    those histories drawn, from where they are kept
#   FileChooserPortal  other applications' file dialogs, asked for over D-Bus
#                 (xdg-desktop-portal's backend) and answered by the picker
#   AppLine       what ties an app process to the core that started it: the pipe
#                 it ends by, and the core's wait for one left from a crash
#   CellSheet     a spreadsheet: cells, formulas, undo and its CSV file
#                 (cellformula: the formulas; cellfile, excelfile: the files)
#   CellGrid      its cells in view, drawn as one picture
#   MapView       a slippy map: its tiles drawn, and the projection's sums
#                 (maptiles: the tiles, from the server and kept on disk)
#   LaptopPorts   the machine's sockets: where each is on the case and what is
#                 in it (portscan: what the kernel says; portlayout: the layout
#                 files; portresolve: the two made into sockets; portdesk: a
#                 desktop's, by its parts; portleaders: its labels; jackwatch:
#                 the sound cards' jacks)
#   PortCalibration  the steps of placing those sockets by plugging things in
#   DeskCalibration  and a desktop's, which unplugs nothing it needs
#   VideoFacts    what a video file is, as ffprobe reads it (TRIM VIDEO)
#   VideoExport   an edit of TRIM VIDEO made into a file by ffmpeg: progress,
#                 cancel, a name nothing has (videoplan: the edit made into
#                 ffmpeg's arguments, with nothing run)
#   ItemNamer     what an item on the screen is called in the code (its type,
#                 file, line and id), and the pointer kept from what is under
#                 it meanwhile: the pick mode
#   (fileutil: file names as bytes, and the trash, which those two share)
#   FolderTrust   the folders the user trusted the editor's servers and formatters in
#   (plainfile: reading only regular files, capped, never blocking on a pipe)
#   (crashinfo: Quickshell's record for starting the shell again after a
#   crash, made safe for the two processes that read it at once, and a stack
#   its crash handler fits on)
#   (childprocess: the scrubbed environment and death signal they share)
#   (serversetup: what a server needs in a project beyond its command:
#   clangd's compile database and include folders, qmlls's import paths)

qt_add_qml_module(criticality
    URI Criticality
    VERSION 1.0
    # the plugin is the backing library: one .so to install
    PLUGIN_TARGET criticality
    # its plugin class is written out (src/compiledqml.h)
    CLASS_NAME CriticalityPlugin
    NO_GENERATE_PLUGIN_SOURCE
    OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/qml/Criticality"
    SOURCES
        src/compiledqml.h src/compiledqml.cpp
        src/glow.h src/glow.cpp
        src/lazypainted.h
        src/plantmonitor.h src/plantmonitor.cpp
        src/lockkeys.h src/lockkeys.cpp
        src/sevensegment.h src/sevensegment.cpp
        src/hexcell.h src/hexcell.cpp
        src/arcgauge.h src/arcgauge.cpp
        src/stripchart.h src/stripchart.cpp
        src/logindsession.h src/logindsession.cpp
        src/telemetry.h src/telemetry.cpp
        src/snapshot.h src/snapshot.cpp
        src/retouch.h src/retouch.cpp
        src/retouchlens.h src/retouchlens.cpp
        src/textbox.h src/textbox.cpp
        src/audiometer.h src/audiometer.cpp
        src/logger.h src/logger.cpp
        src/lastcall.h src/lastcall.cpp
        src/crashinfo.h src/crashinfo.cpp
        src/procmonitor.h src/procmonitor.cpp
        src/driveholders.h src/driveholders.cpp
        src/netsockets.h src/netsockets.cpp
        src/powermeter.h src/powermeter.cpp
        src/inputmethod.h src/inputmethod.cpp
        src/soundboard.h src/soundboard.cpp
        src/keyinfo.h src/keyinfo.cpp
        src/weblink.h src/weblink.cpp
        src/terminal.h src/terminal.cpp
        src/codefiles.h src/codefiles.cpp
        src/codefunctions.h src/codefunctions.cpp
        src/codehighlighter.h src/codehighlighter.cpp
        src/codedocument.h src/codedocument.cpp
        src/codegutter.h src/codegutter.cpp
        src/codemarks.h src/codemarks.cpp
        src/childprocess.h src/childprocess.cpp
        src/serversetup.h src/serversetup.cpp
        src/languageclient.h src/languageclient.cpp
        src/languagepool.h src/languagepool.cpp
        src/formatter.h src/formatter.cpp
        src/codeassist.h src/codeassist.cpp
        src/codehover.h src/codehover.cpp
        src/codewithin.h src/codewithin.cpp src/codeplaces.h
        src/worddocs.h src/worddocs.cpp src/wordtable.h src/wordtext.h
        src/hovertidy.h src/hovertidy.cpp
        src/pythondocs.h src/pythondocs.cpp
        src/fileutil.h src/fileutil.cpp
        src/plainfile.h src/plainfile.cpp
        src/foldertrust.h src/foldertrust.cpp
        src/dirmodel.h src/dirmodel.cpp
        src/fileops.h src/fileops.cpp
        src/markdownink.h src/markdownink.cpp
        src/markdownhtml.h src/markdownhtml.cpp
        src/picturebudget.h src/picturebudget.cpp
        src/markdownblocks.h src/markdownblocks.cpp
        src/markdowntasks.h src/markdowntasks.cpp
        src/lyricsheet.h src/lyricsheet.cpp
        src/leadink.h src/leadink.cpp
        src/pathlinks.h src/pathlinks.cpp
        src/transcript.h src/transcript.cpp
        src/journalmodel.h src/journalmodel.cpp
        src/notifhistory.h src/notifhistory.cpp
        src/zoneclock.h src/zoneclock.cpp
        src/filefacts.h src/filefacts.cpp
        src/shotstore.h src/shotstore.cpp
        src/diffmodel.h src/diffmodel.cpp
        src/workorderrows.h src/workorderrows.cpp
        src/appcatalogue.h src/appcatalogue.cpp
        src/launchermodel.h src/launchermodel.cpp
        src/sysreader.h src/sysreader.cpp src/sysreadcpu.cpp src/sysreadio.cpp src/sysreadpower.cpp
        src/systemmonitor.h src/systemmonitor.cpp
        src/tracechart.h src/tracechart.cpp
        src/filechooserportal.h src/filechooserportal.cpp
        src/appline.h src/appline.cpp
        src/cellformula.h src/cellformula.cpp
        src/cellfile.h src/cellfile.cpp
        src/excelfile.h src/excelfile.cpp src/excelpart.h src/excelwrite.cpp
        src/cellsheet.h src/cellsheet.cpp
        src/cellgrid.h src/cellgrid.cpp
        src/maptiles.h src/maptiles.cpp
        src/mapview.h src/mapview.cpp
        src/portscan.h src/portscan.cpp
        src/portlayout.h src/portlayout.cpp
        src/portresolve.h src/portresolve.cpp
        src/portdesk.h src/portdesk.cpp
        src/portleaders.h src/portleaders.cpp
        src/jackwatch.h src/jackwatch.cpp
        src/laptopports.h src/laptopports.cpp
        src/portcalibration.h src/portcalibration.cpp
        src/deskcalibration.h src/deskcalibration.cpp
        src/videoplan.h src/videoplan.cpp
        src/videofacts.h src/videofacts.cpp
        src/videoexport.h src/videoexport.cpp
        src/itemnamer.h src/itemnamer.cpp
)

find_package(PkgConfig REQUIRED)
pkg_check_modules(PIPEWIRE REQUIRED IMPORTED_TARGET libpipewire-0.3)
pkg_check_modules(XKBCOMMON REQUIRED IMPORTED_TARGET xkbcommon)
pkg_check_modules(WAYLAND_CLIENT REQUIRED IMPORTED_TARGET wayland-client)
pkg_check_modules(VTERM REQUIRED IMPORTED_TARGET vterm)
# an Excel file is a zip of XML (the spreadsheet)
pkg_check_modules(ZIP REQUIRED IMPORTED_TARGET libzip)
# the port map: the sound cards' jacks, and what is plugged in and out
pkg_check_modules(ALSA REQUIRED IMPORTED_TARGET alsa)
pkg_check_modules(UDEV REQUIRED IMPORTED_TARGET libudev)
# the text editor's syntax definitions and highlighter
find_package(KF6SyntaxHighlighting 6.0 REQUIRED)

# The on-screen keyboard's protocols (from wlroots; vendored, as no package
# ships them)
find_package(Qt6 REQUIRED COMPONENTS WaylandClient)
qt6_generate_wayland_protocol_client_sources(criticality
    PRIVATE_CODE
    FILES
        "${CMAKE_CURRENT_SOURCE_DIR}/protocols/input-method-unstable-v2.xml"
        "${CMAKE_CURRENT_SOURCE_DIR}/protocols/virtual-keyboard-unstable-v1.xml"
)

# The package is compiled with several sources to a compiler run
# (CMAKE_UNITY_BUILD, from nix/package.nix): about half the time, most of
# which goes on reading Qt's headers. These have helpers of their own by a name
# another source uses too, and are compiled by themselves. A new source whose
# helper's name is taken fails the package's build ("redefinition of", or
# "ambiguous"): give it another name, or add the source here. (lyricsheet,
# markdowntasks, shotstore and weblink have none: one more source in a run moves the rest
# along, and procmonitor and systemmonitor, both with a Row, came to be in
# the same one.)
set_source_files_properties(
    src/codeassist.cpp src/codedocument.cpp src/codewithin.cpp
    src/deskcalibration.cpp src/laptopports.cpp src/lyricsheet.cpp
    src/markdownhtml.cpp src/markdowntasks.cpp src/portcalibration.cpp
    src/powermeter.cpp src/shotstore.cpp src/sysreadcpu.cpp src/sysreadio.cpp
    src/sysreadpower.cpp src/textbox.cpp src/weblink.cpp
    PROPERTIES SKIP_UNITY_BUILD_INCLUSION ON)

# The pick mode reads two private parts of Qt: the line an object is written
# at (QQmlData, where Qt's debugger keeps it) and the outline of a Shape's
# paths (QQuickPath). Where the private headers are not installed it is built
# without: a file is named with no line, and a shape counts for its whole
# box. (Compiled by itself: a private header is not for every source of a
# run.)
find_package(Qt6 QUIET COMPONENTS QmlPrivate QuickPrivate)
set_source_files_properties(src/itemnamer.cpp PROPERTIES SKIP_UNITY_BUILD_INCLUSION ON)
set(ITEMNAMER_PRIVATE "")
if(TARGET Qt6::QmlPrivate)
    list(APPEND ITEMNAMER_PRIVATE CRITICALITY_QML_PRIVATE)
    target_link_libraries(criticality PRIVATE Qt6::QmlPrivate)
else()
    message(STATUS "Qt6::QmlPrivate not found: the pick mode names files without lines")
endif()
if(TARGET Qt6::QuickPrivate)
    list(APPEND ITEMNAMER_PRIVATE CRITICALITY_QUICK_PRIVATE)
    target_link_libraries(criticality PRIVATE Qt6::QuickPrivate)
else()
    message(STATUS "Qt6::QuickPrivate not found: the pick mode takes a shape for its whole box")
endif()
if(ITEMNAMER_PRIVATE)
    set_source_files_properties(src/itemnamer.cpp PROPERTIES COMPILE_DEFINITIONS "${ITEMNAMER_PRIVATE}")
endif()

target_compile_features(criticality PRIVATE cxx_std_20)
target_include_directories(criticality PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/src" "${CMAKE_CURRENT_BINARY_DIR}")
target_compile_definitions(criticality PRIVATE CRITICALITY_VERSION="${PROJECT_VERSION}")
target_link_libraries(criticality PRIVATE Qt6::Quick Qt6::Network Qt6::DBus Qt6::WaylandClient
    PkgConfig::PIPEWIRE PkgConfig::XKBCOMMON PkgConfig::WAYLAND_CLIENT PkgConfig::VTERM PkgConfig::ZIP
    PkgConfig::ALSA PkgConfig::UDEV
    KF6::SyntaxHighlighting)
if(CMAKE_CXX_COMPILER_ID MATCHES "GNU|Clang")
    target_compile_options(criticality PRIVATE -Wall -Wextra -Wpedantic)
endif()

install(TARGETS criticality
    LIBRARY DESTINATION "${INSTALL_QMLDIR}/Criticality")
install(FILES
    "${CMAKE_BINARY_DIR}/qml/Criticality/qmldir"
    "${CMAKE_BINARY_DIR}/qml/Criticality/criticality.qmltypes"
    DESTINATION "${INSTALL_QMLDIR}/Criticality")
