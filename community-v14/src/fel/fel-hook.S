.syntax unified
.cpu cortex-a7
.arm
.text
.global cha_fel_hook
.type cha_fel_hook, %function
#ifndef CHA_FEL_NORMAL_ENTRY
#define CHA_FEL_NORMAL_ENTRY 0x0000017d
#endif
cha_fel_hook:
    push {r0-r3}
#ifdef CHA_FEL_TEST
    ldr r0, =test_rtc_word
#else
    ldr r0, =0x01f00104       /* H3 RTC general-purpose register 1 */
#endif
    ldr r1, [r0]
    ldr r2, =0xb0010fe1
    cmp r1, r2
    bne normal_boot

    mov r1, #0
    str r1, [r0]
    dsb sy
    pop {r0-r3}
#ifdef CHA_FEL_TEST
    ldr ip, =test_fel_entry
#else
    ldr ip, =0xffff0020       /* H3 BootROM FEL entry used by the H3 U-Boot patch */
#endif
    bx ip

normal_boot:
    pop {r0-r3}
#ifdef CHA_FEL_TEST
    ldr ip, =test_normal_entry
#else
    ldr ip, =CHA_FEL_NORMAL_ENTRY /* Original destination in Thumb state */
#endif
    bx ip
.ltorg
.size cha_fel_hook, .-cha_fel_hook
#ifdef CHA_FEL_TEST
.global _start
_start:
    bl test
    mov r7, #1
    svc #0
#endif
.section .note.GNU-stack,"",%progbits
