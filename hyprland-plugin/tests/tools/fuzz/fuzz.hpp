// hyprland-plugin/tests/tools/fuzz/fuzz.hpp
// A small harness for fuzzing logic that needs no Hyprland: random and
// hostile inputs, properties that have to hold for all of them, and the
// sanitizers watching meanwhile. fuzz.sh builds and runs a harness file
// (*_fuzz.cpp), which includes the header under test and this one, and
// states its properties:
//
//   FUZZ(name, share) {
//       const double x = fuzz::hostile();
//       if (!(clamped(x) >= 0))
//           fuzz::bad("clamped() below 0", "x %g", x);
//   }
//
// The body is one round; it is run again and again for its share of the
// run's time (the shares of a file are weights, they need not add up to
// anything). share 0: once. Never abort() or assert() in a harness: report
// with bad() and go on.
//   fuzz::rng        the random numbers (a fixed seed unless one is given)
//   fuzz::hostile()  a double that is often a NaN, an infinity, a zero, or
//                    an extreme
//   fuzz::bad()      a property did not hold: counted by its text, the
//                    first few printed with the values given (printf)
//   fuzz::note()     something worth counting that is no fault
// The binary: harness [SECONDS] [SEED]. Exit status 0, or 1 when a
// property did not hold. What the sanitizers find goes to stderr; fuzz.sh
// counts it.
#pragma once

#include <chrono>
#include <cinttypes>
#include <cmath>
#include <cstdarg>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <limits>
#include <map>
#include <random>
#include <string>
#include <vector>

namespace fuzz {
    inline std::mt19937_64 rng(0xC0FFEE);
    inline const double    INF = std::numeric_limits<double>::infinity(), NaN = std::numeric_limits<double>::quiet_NaN();

    inline double hostile() {
        static const double V[] = {0.0,    -0.0,   1.0,          -1.0,         0.5,    1e-300, -1e-300, 1e300, -1e300, 1e18,
                                   -1e18,  8192.0, 4294967296.0, 2147483648.0, 8193.0, 255.0,  1e-9,    std::numeric_limits<double>::denorm_min(),
                                   std::numeric_limits<double>::max(), std::numeric_limits<double>::lowest()};
        switch (rng() % 8) {
            case 0: return NaN;
            case 1: return (rng() & 1) ? INF : -INF;
            case 2: return V[rng() % (sizeof(V) / sizeof(V[0]))];
            case 3: return std::ldexp(static_cast<double>(static_cast<int64_t>(rng())), static_cast<int>(rng() % 200) - 100);
            default: return (static_cast<double>(rng() % 2000001) - 1000000.0) / 1000.0;
        }
    }
    // a time in ms that is often at an end of its type
    inline int64_t hostileTime() {
        switch (rng() % 6) {
            case 0: return std::numeric_limits<int64_t>::max() - static_cast<int64_t>(rng() % 3);
            case 1: return std::numeric_limits<int64_t>::min() + static_cast<int64_t>(rng() % 3);
            case 2: return 0;
            default: return static_cast<int64_t>(rng() % 100000000ULL) - 50000000;
        }
    }

    inline std::map<std::string, uint64_t>& violations() {
        static std::map<std::string, uint64_t> m;
        return m;
    }
    inline std::map<std::string, uint64_t>& notes() {
        static std::map<std::string, uint64_t> m;
        return m;
    }
    [[gnu::format(printf, 2, 3)]] inline void bad(const char* what, const char* fmt, ...) {
        if (violations()[what]++ >= 4)
            return;
        std::printf("VIOLATION %s: ", what);
        va_list ap;
        va_start(ap, fmt);
        std::vprintf(fmt, ap);
        va_end(ap);
        std::printf("\n");
    }
    inline void bad(const char* what) {
        if (violations()[what]++ < 4)
            std::printf("VIOLATION %s\n", what);
    }
    inline void note(const char* what) {
        ++notes()[what];
    }

    struct SProperty {
        const char* name;
        double      share;
        void        (*fn)();
    };
    inline std::vector<SProperty>& properties() {
        static std::vector<SProperty> p;
        return p;
    }
    struct SReg {
        SReg(const char* n, double share, void (*f)()) {
            properties().push_back({n, share, f});
        }
    };
}

#define FUZZ(name, share)                                                                                                                                                          \
    static void       fuzz_##name();                                                                                                                                               \
    static fuzz::SReg fuzzreg_##name{#name, share, fuzz_##name};                                                                                                                   \
    static void       fuzz_##name()

int main(int argc, char** argv) {
    const double   SECONDS = argc > 1 ? std::atof(argv[1]) : 20.0;
    const uint64_t SEED    = argc > 2 ? std::strtoull(argv[2], nullptr, 0) : 0xC0FFEE;
    fuzz::rng.seed(SEED);
    double total = 0;
    for (const auto& p : fuzz::properties())
        total += p.share;
    std::printf("seed %" PRIu64 ", %g s\n", SEED, SECONDS);
    uint64_t rounds = 0;
    for (const auto& p : fuzz::properties()) {
        using clock       = std::chrono::steady_clock;
        const auto END    = clock::now() + std::chrono::duration_cast<clock::duration>(std::chrono::duration<double>(total > 0 ? SECONDS * p.share / total : 0.0));
        uint64_t   n      = 0;
        do {
            p.fn();
            ++n;
        } while (p.share > 0 && ((n & 15) != 0 || clock::now() < END));
        std::printf("%-40s %12" PRIu64 " rounds\n", p.name, n);
        rounds += n;
    }
    for (const auto& [what, n] : fuzz::notes())
        std::printf("noted, no fault: %s: %" PRIu64 " times\n", what.c_str(), n);
    uint64_t bad = 0;
    for (const auto& [what, n] : fuzz::violations()) {
        std::printf("violated: %s: %" PRIu64 " times\n", what.c_str(), n);
        bad += n;
    }
    std::printf("%zu properties, %" PRIu64 " rounds, %" PRIu64 " violations of %zu kinds\n", fuzz::properties().size(), rounds, bad, fuzz::violations().size());
    return bad ? 1 : 0;
}
