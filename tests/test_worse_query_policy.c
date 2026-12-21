#include "../FFWorseQueryPolicy.h"
#include "../FFHotd0gPolicy.h"
#include <stdio.h>

/* Boundary cases for the generated gates.
 * wq        = worse_query verified coverage
 * wq_exp    = worse_query opt-in coverage
 * hot       = hotd0g verified coverage
 * hot_exp   = hotd0g opt-in coverage
 */
int main(void) {
    const struct {
        long major, minor, patch;
        const char *build;
        bool wq;
        bool wq_exp;
        bool hot;
        bool hot_exp;
    } cases[] = {
        /* worse_query: 26.0-26.7.2 and 27.0-27.3 beta 1 */
        {26, 0, 0, "", true, false, false, false},
        {26, 6, 1, "", true, false, false, false},
        {26, 6, 2, "", true, false, false, false},
        {26, 7, 2, "", true, false, false, false},
        {26, 7, 3, "", false, false, false, false},
        {26, 8, 0, "", false, false, false, false},
        {27, 0, 0, "24A437", true, false, false, false},
        {27, 2, 1, "24B156", true, false, false, false},
        {27, 2, 2, "24B200", false, false, false, true},
        {27, 3, 0, "24C5037i", true, false, true, false},
        {27, 3, 0, "24C5049d", false, false, true, false},
        {27, 3, 0, "24C69", false, false, true, false},
        {27, 3, 0, "24C100", false, false, false, false},
        {27, 4, 0, "24D5036h", false, false, false, true},
        {28, 3, 0, "24C5037i", false, false, false, false},
        {25, 0, 0, "", false, false, false, false},

        /* hotd0g: 15.0 - 18.x, plus the known 27.3 builds */
        {15, 0, 0, "19A346", false, false, true, false},
        {16, 7, 5, "20G75", false, false, true, false},
        {17, 0, 0, "21A329", false, false, true, false},
        {18, 0, 0, "22A3354", false, false, true, false},
        {18, 7, 1, "22H373", false, false, true, false},
        {18, 7, 2, "22H374", false, false, true, false},
        {18, 8, 0, "22H400", false, false, true, false},

        /* build-gated edge cases */
        {27, 3, 0, "24C5037j", false, false, false, false},
        {27, 3, 0, "24C5037i-extra", false, false, false, false},
        {27, 3, 0, NULL, false, false, false, false},
        {27, 3, 0, "", false, false, false, false},
        {27, 3, 1, "24C5037i", false, false, false, false},

        /* malformed input */
        {26, -1, 0, "", false, false, false, false},
        {26, 0, -1, "", false, false, false, false},
        {27, -1, 0, "", false, false, false, false},
    };

    for (unsigned i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
        long major = cases[i].major, minor = cases[i].minor, patch = cases[i].patch;
        const char *build = cases[i].build;

        bool wq = FFWorseQueryVersionSupported(major, minor, patch, build);
        bool wq_exp = FFWorseQueryVersionSupportedExperimental(major, minor, patch, build);
        bool hot = FFHotd0gVersionSupported(major, minor, patch, build);
        bool hot_exp = FFHotd0gVersionSupportedExperimental(major, minor, patch, build);

        if (wq != cases[i].wq || wq_exp != cases[i].wq_exp
            || hot != cases[i].hot || hot_exp != cases[i].hot_exp) {
            fprintf(stderr,
                    "case %u (%ld.%ld.%ld %s): got wq=%d wq_exp=%d hot=%d hot_exp=%d, "
                    "expected wq=%d wq_exp=%d hot=%d hot_exp=%d\n",
                    i, major, minor, patch, build ? build : "(null)",
                    wq, wq_exp, hot, hot_exp,
                    cases[i].wq, cases[i].wq_exp, cases[i].hot, cases[i].hot_exp);
            return 1;
        }
    }

    /* the policy-aware entry point only widens the gate when asked to */
    if (FFHotd0gVersionSupportedWithPolicy(27, 4, 0, "24D5036h", 0)) {
        fprintf(stderr, "experimental build accepted without opt-in\n");
        return 1;
    }
    if (!FFHotd0gVersionSupportedWithPolicy(27, 4, 0, "24D5036h", 1)) {
        fprintf(stderr, "hotd0g experimental build rejected with opt-in\n");
        return 1;
    }
    /* worse_query has no experimental coverage left: Apple patched it in
     * 27.3 beta 2 and hotd0g took over from there. */
    if (FFWorseQueryVersionSupportedWithPolicy(27, 4, 0, "24D5036h", 1)) {
        fprintf(stderr, "worse_query must not claim experimental coverage\n");
        return 1;
    }

    /* the carrier requirement is derived from the matrix */
    if (!FFHotd0gRequiresCarrier(18, 0, 0)) {
        fprintf(stderr, "hotd0g should require a carrier on iOS 18\n");
        return 1;
    }
    if (!FFHotd0gRequiresCarrier(27, 4, 0)) {
        fprintf(stderr, "hotd0g should require a carrier on iOS 27\n");
        return 1;
    }
    if (FFHotd0gRequiresCarrier(17, 0, 0)) {
        fprintf(stderr, "hotd0g should not require a carrier on iOS 17\n");
        return 1;
    }
    if (FFHotd0gRequiresCarrier(27, 0, 0)) {
        fprintf(stderr, "hotd0g should not require a carrier on iOS 27.0\n");
        return 1;
    }

    puts("PASS: 38 version/build boundary cases across both gates");
    return 0;
}
