// hyprland-plugin/tests/check_main.cpp
#include "check.hpp"
int main() {
    for (auto& t : check::tests()) {
        const int before = check::failures;
        t.fn();
        std::fprintf(stderr, "%s %s\n", check::failures == before ? "ok  " : "FAIL", t.name);
    }
    std::fprintf(stderr, "%zu tests, %d failed expectations\n", check::tests().size(), check::failures);
    return check::failures ? 1 : 0;
}
