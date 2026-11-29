.syntax unified
.arm
.symver cha_libc_start_main,__libc_start_main@GLIBC_2.4
.global __wrap___libc_start_main
.type __wrap___libc_start_main,%function
__wrap___libc_start_main:
  b cha_libc_start_main
.section .note.GNU-stack,"",%progbits
