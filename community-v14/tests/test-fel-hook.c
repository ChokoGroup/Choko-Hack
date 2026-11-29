#include <stdint.h>

volatile uint32_t test_rtc_word;
static unsigned normal_calls, fel_calls;
static int unexpected;

extern void cha_fel_hook(uint32_t, uint32_t, uint32_t, uint32_t);

void test_normal_entry(uint32_t a, uint32_t b, uint32_t c, uint32_t d)
{
    ++normal_calls;
    if (a != 1 || b != 2 || c != 3 || d != 4) unexpected = 1;
}

void test_fel_entry(uint32_t a, uint32_t b, uint32_t c, uint32_t d)
{
    ++fel_calls;
    if (test_rtc_word || a != 1 || b != 2 || c != 3 || d != 4) unexpected = 1;
}

int test(void)
{
    test_rtc_word = 0x12345678;
    cha_fel_hook(1, 2, 3, 4);
    if (test_rtc_word != 0x12345678 || normal_calls != 1 || fel_calls) return 1;
    test_rtc_word = 0xb0010fe1;
    cha_fel_hook(1, 2, 3, 4);
    if (test_rtc_word || normal_calls != 1 || fel_calls != 1) return 2;
    cha_fel_hook(1, 2, 3, 4);
    return unexpected || normal_calls != 2 || fel_calls != 1 ? 3 : 0;
}
