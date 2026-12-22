// hyprland-plugin/tests/tools/fuzz/sanitizer_selftest.cpp
// Are the sanitizers awake in this toolchain? "No report" from a fuzz run
// means something only for the kinds of fault that would have been
// reported, so fuzz.sh builds this with the flags of the harness and runs
// each fault below once: a report has to come.
//   sanitizer_selftest address|float-cast|float-divide|signed-overflow
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <limits>

int main(int argc, char** argv) {
    if (argc < 2)
        return 2;
    volatile int one = 1;
    if (!std::strcmp(argv[1], "address")) {
        int* p = new int[4]{};
        std::printf("%d\n", p[4 * one]); // one past the end
        delete[] p;
    } else if (!std::strcmp(argv[1], "float-cast")) {
        volatile double d = 1e300;
        std::printf("%d\n", static_cast<int>(d * one));
    } else if (!std::strcmp(argv[1], "float-divide")) {
        volatile double zero = 0.0;
        std::printf("%g\n", one / zero);
    } else if (!std::strcmp(argv[1], "signed-overflow")) {
        volatile int64_t a = std::numeric_limits<int64_t>::min() + 3, b = std::numeric_limits<int64_t>::max() - 4;
        const int64_t    c = a - b + one;
        std::printf("%lld\n", static_cast<long long>(c));
    } else
        return 2;
    return 0;
}
