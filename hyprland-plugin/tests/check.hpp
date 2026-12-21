// hyprland-plugin/tests/check.hpp
// A minimal test harness (TEST, EXPECT, EXPECT_NEAR). Failures are counted
// and printed; the binary exits 1 if any failed. Never abort(), never assert().
#pragma once
#include <cmath>
#include <cstdio>
#include <functional>
#include <vector>

namespace check {
    struct STest {
        const char*           name;
        std::function<void()> fn;
    };
    inline std::vector<STest>& tests() {
        static std::vector<STest> t;
        return t;
    }
    inline int failures = 0;
    struct SReg {
        SReg(const char* n, std::function<void()> f) { tests().push_back({n, std::move(f)}); }
    };
    inline void fail(const char* file, int line, const char* expr) {
        std::fprintf(stderr, "%s:%d: FAILED: %s\n", file, line, expr);
        ++failures;
    }
}

#define TEST(name)                                                                                                                                                                 \
    static void         test_##name();                                                                                                                                             \
    static check::SReg  reg_##name{#name, test_##name};                                                                                                                            \
    static void         test_##name()
#define EXPECT(e)                                                                                                                                                                  \
    do {                                                                                                                                                                           \
        if (!(e))                                                                                                                                                                  \
            check::fail(__FILE__, __LINE__, #e);                                                                                                                                   \
    } while (0)
#define EXPECT_NEAR(a, b, eps) EXPECT(std::fabs((a) - (b)) <= (eps))
