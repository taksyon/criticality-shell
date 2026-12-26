// plugin/src/crashinfo.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "crashinfo.h"

#include <QCoreApplication>

#include <cstdlib>
#include <cstring>
#include <dirent.h>
#include <sys/stat.h>
#include <unistd.h>

namespace criticality {

namespace {

// what one read of Quickshell's takes: QIODevice's buffer
constexpr size_t Block = 16384;
// one for each of the two readers, and two to spare
constexpr size_t Blocks = 4;

void repeatIn(int fd)
{
    struct stat st{};
    // empty, repeated already, or more than one read takes: left as it is
    if (fstat(fd, &st) != 0 || st.st_size <= 0 || size_t(st.st_size) > Block)
        return;
    const size_t size = size_t(st.st_size);
    static char blocks[Block * Blocks];
    // (pread and pwrite: the offset is not ours to move)
    if (pread(fd, blocks, size, 0) != ssize_t(size))
        return;
    for (size_t i = 1; i < Blocks; ++i)
        std::memcpy(blocks + i * Block, blocks, size);
    // from the end of the first copy on, so that one is whole throughout
    [[maybe_unused]] const ssize_t written = pwrite(fd, blocks + size, sizeof(blocks) - size, off_t(size));
}

} // namespace

void repeatCrashInfo()
{
    DIR *dir = opendir("/proc/self/fd");
    if (!dir)
        return;
    const char name[] = "/memfd:quickshell:instance_info";
    while (const dirent *entry = readdir(dir)) {
        char target[128];
        const ssize_t n = readlinkat(dirfd(dir), entry->d_name, target, sizeof(target));
        if (n >= ssize_t(sizeof(name) - 1) && std::memcmp(target, name, sizeof(name) - 1) == 0)
            repeatIn(std::atoi(entry->d_name));
    }
    closedir(dir);
}

} // namespace criticality

// as the plugin loads: long before the shell is 10 s old, and a younger one
// is not started again
using criticality::repeatCrashInfo;
Q_COREAPP_STARTUP_FUNCTION(repeatCrashInfo)
