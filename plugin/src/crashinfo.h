// plugin/src/crashinfo.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

namespace criticality {

// Makes sure Quickshell can start the shell again after a crash. Its crash
// handler (0.3.2, src/crash/handler.cpp) leaves what the new shell needs,
// the config's path among it, in a memfd, and hands that one open file to
// two processes at once: the crash reporter and the new shell. They share
// its offset. Each goes to the start and reads, and when both have gone to
// the start before either reads, the second finds the end of the file: a
// new shell with no config path ("Launching config: """), which gives up,
// or a crash report with nothing in it.
//
// Each of them reads one block (16 KiB, QIODevice's buffer), so this writes
// the same record again at the start of the blocks after the first: the
// second reader gets a whole copy, whoever comes first. Quickshell still
// starts the one new shell itself, in the old one's process, and still
// refuses to within 10 s of a start. A Quickshell that reads the record
// some other way finds it at the start of the file as before.
void repeatCrashInfo();

} // namespace criticality
