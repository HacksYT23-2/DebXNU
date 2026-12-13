/* SPDX-License-Identifier: GPL-2.0-or-later
 * QEMU-only probe for the entry environment documented by the pinned
 * Apple XNU osfmk/x86_64/start.s. This is NOT an XNU kernel or an EFI
 * transition trampoline. QEMU's Multiboot loader supplies the initial
 * 32-bit environment; the probe validates it, then jumps to a dummy entry
 * with EAX pointing at a low-memory boot_args ABI sentinel.
 */
.section .multiboot,"a",@progbits
.balign 4
.long 0x1badb002
.long 0x00000003
.long -(0x1badb002 + 0x00000003)

.section .text,"ax",@progbits
.code32
.globl _start
.type _start,@function
_start:
        /* The Multiboot entry stack is unspecified. MOV preserves EFLAGS. */
        movl    $probe_stack_top, %esp
        movl    %eax, observed_multiboot_magic
        movl    %ebx, observed_multiboot_info

        cmpl    $0x2badb002, observed_multiboot_magic
        jne     fail_multiboot_magic
        cmpl    $0, observed_multiboot_info
        je      fail_multiboot_info

        /* XNU's x86 pstart requires protected mode with paging disabled. */
        movl    %cr0, %eax
        testl   $0x00000001, %eax
        jz      fail_protected_mode
        testl   $0x80000000, %eax
        jnz     fail_paging

        /* Long mode must not already be active at the 32-bit entry. */
        movl    $0xc0000080, %ecx
        rdmsr
        testl   $0x00000400, %eax
        jnz     fail_long_mode

        /* The Multiboot entry contract requires interrupts disabled. */
        pushfl
        popl    %eax
        testl   $0x00000200, %eax
        jnz     fail_interrupts

        /* Confirm flat, 4-GiB, 32-bit GDT descriptors without reloading. */
        sgdt    probe_gdtr
        movw    %cs, %ax
        movl    $1, %ebx
        call    verify_flat_segment
        testl   %eax, %eax
        jnz     fail_segments

        movw    %ds, %ax
        xorl    %ebx, %ebx
        call    verify_flat_segment
        testl   %eax, %eax
        jnz     fail_segments

        movw    %es, %ax
        xorl    %ebx, %ebx
        call    verify_flat_segment
        testl   %eax, %eax
        jnz     fail_segments

        movw    %ss, %ax
        xorl    %ebx, %ebx
        call    verify_flat_segment
        testl   %eax, %eax
        jnz     fail_segments

        movw    %fs, %ax
        xorl    %ebx, %ebx
        call    verify_flat_segment
        testl   %eax, %eax
        jnz     fail_segments

        movw    %gs, %ax
        xorl    %ebx, %ebx
        call    verify_flat_segment
        testl   %eax, %eax
        jnz     fail_segments

        /* Emulate the XNU booter's register contract: EAX = physical
         * address of boot_args. The sentinel is not a complete boot_args.
         */
        movl    $boot_args_probe, %eax
        jmp     debxnu_xnu_entry_contract_probe
.size _start, .-_start

/* EAX = selector, EBX = 1 for code or 0 for data.
 * Returns EAX=0 only for a present ring-0 GDT descriptor with base=0,
 * limit=4 GiB, granularity=1, D/B=1 and L=0.
 */
.type verify_flat_segment,@function
verify_flat_segment:
        pushl   %ebx
        pushl   %ecx
        pushl   %edx
        pushl   %esi
        pushl   %edi

        movzwl  %ax, %esi
        testl   $0x00000007, %esi
        jnz     .Lsegment_bad
        testl   $0xfffffff8, %esi
        jz      .Lsegment_bad

        movl    %esi, %edx
        andl    $0xfffffff8, %edx
        addl    $7, %edx
        movzwl  probe_gdtr, %ecx
        cmpl    %ecx, %edx
        ja      .Lsegment_bad

        movl    probe_gdtr+2, %edi
        addl    %esi, %edi

        /* Present, application descriptor, DPL 0, expected code/data. */
        movzbl  5(%edi), %edx
        testl   $0x80, %edx
        jz      .Lsegment_bad
        testl   $0x10, %edx
        jz      .Lsegment_bad
        testl   $0x60, %edx
        jnz     .Lsegment_bad
        andl    $0x08, %edx
        shrl    $3, %edx
        cmpl    %ebx, %edx
        jne     .Lsegment_bad

        /* G=1, D/B=1, L=0, and full 20-bit limit is 0xfffff. */
        movzbl  6(%edi), %edx
        movl    %edx, %ecx
        andl    $0x000000e0, %ecx
        cmpl    $0x000000c0, %ecx
        jne     .Lsegment_bad
        cmpw    $0xffff, 0(%edi)
        jne     .Lsegment_bad
        andl    $0x0000000f, %edx
        cmpl    $0x0000000f, %edx
        jne     .Lsegment_bad

        /* 32-bit base must be zero. */
        movzwl  2(%edi), %edx
        movzbl  4(%edi), %ecx
        shll    $16, %ecx
        orl     %ecx, %edx
        movzbl  7(%edi), %ecx
        shll    $24, %ecx
        orl     %ecx, %edx
        testl   %edx, %edx
        jnz     .Lsegment_bad

        xorl    %eax, %eax
        jmp     .Lsegment_done
.Lsegment_bad:
        movl    $1, %eax
.Lsegment_done:
        popl    %edi
        popl    %esi
        popl    %edx
        popl    %ecx
        popl    %ebx
        ret
.size verify_flat_segment, .-verify_flat_segment

/* Dummy stand-in for the XNU entry contract. EAX must hold the low
 * physical address of boot_args at this label.
 */
.globl debxnu_xnu_entry_contract_probe
.type debxnu_xnu_entry_contract_probe,@function
debxnu_xnu_entry_contract_probe:
        testl   %eax, %eax
        jz      fail_boot_args_pointer
        testl   $0x00000003, %eax
        jnz     fail_boot_args_alignment
        cmpl    $0x00020000, (%eax)
        jne     fail_boot_args_abi

        movl    $msg_pass, %esi
        call    debug_write
        movl    $0x10, %eax
        outl    %eax, $0xf4
.Lhalt:
        hlt
        jmp     .Lhalt
.size debxnu_xnu_entry_contract_probe, .-debxnu_xnu_entry_contract_probe

debug_write:
        movb    (%esi), %al
        testb   %al, %al
        jz      .Ldebug_done
        outb    %al, $0xe9
        incl    %esi
        jmp     debug_write
.Ldebug_done:
        ret

fail_multiboot_magic:
        movl    $msg_bad_magic, %esi
        movl    $0x21, %ebx
        jmp     debug_failure
fail_multiboot_info:
        movl    $msg_bad_info, %esi
        movl    $0x22, %ebx
        jmp     debug_failure
fail_protected_mode:
        movl    $msg_bad_pe, %esi
        movl    $0x23, %ebx
        jmp     debug_failure
fail_paging:
        movl    $msg_bad_pg, %esi
        movl    $0x24, %ebx
        jmp     debug_failure
fail_long_mode:
        movl    $msg_bad_lma, %esi
        movl    $0x25, %ebx
        jmp     debug_failure
fail_interrupts:
        movl    $msg_bad_if, %esi
        movl    $0x26, %ebx
        jmp     debug_failure
fail_segments:
        movl    $msg_bad_segments, %esi
        movl    $0x27, %ebx
        jmp     debug_failure
fail_boot_args_pointer:
        movl    $msg_bad_boot_args_pointer, %esi
        movl    $0x28, %ebx
        jmp     debug_failure
fail_boot_args_alignment:
        movl    $msg_bad_boot_args_alignment, %esi
        movl    $0x29, %ebx
        jmp     debug_failure
fail_boot_args_abi:
        movl    $msg_bad_boot_args_abi, %esi
        movl    $0x2a, %ebx
        jmp     debug_failure

debug_failure:
        call    debug_write
        movl    %ebx, %eax
        outl    %eax, $0xf4
        jmp     .Lhalt

.section .rodata,"a",@progbits
msg_pass:
        .asciz  "DEBXNU_XNU_ENTRY_CONTRACT_PASS: PE=1 PG=0 LMA=0 IF=0; flat 32-bit CS/DS/ES/FS/GS/SS; EAX boot_args Revision=0 Version=2\n"
msg_bad_magic:
        .asciz  "FAIL: unexpected Multiboot entry magic\n"
msg_bad_info:
        .asciz  "FAIL: Multiboot information pointer is null\n"
msg_bad_pe:
        .asciz  "FAIL: CR0.PE is clear\n"
msg_bad_pg:
        .asciz  "FAIL: CR0.PG is set\n"
msg_bad_lma:
        .asciz  "FAIL: EFER.LMA is set\n"
msg_bad_if:
        .asciz  "FAIL: EFLAGS.IF is set\n"
msg_bad_segments:
        .asciz  "FAIL: GDT selectors are not flat 32-bit ring-0 segments\n"
msg_bad_boot_args_pointer:
        .asciz  "FAIL: EAX boot_args pointer is null\n"
msg_bad_boot_args_alignment:
        .asciz  "FAIL: EAX boot_args pointer is not 4-byte aligned\n"
msg_bad_boot_args_abi:
        .asciz  "FAIL: boot_args Revision/Version sentinel mismatch\n"

.section .data,"aw",@progbits
.balign 4
probe_gdtr:
        .word   0
        .long   0

.section .bootargs,"aw",@progbits
.balign 16
.globl boot_args_probe
boot_args_probe:
        .short   0
        .short   2
        .space   4092, 0

.section .bss,"aw",@nobits
.balign 4
observed_multiboot_magic:
        .skip   4
observed_multiboot_info:
        .skip   4
.balign 16
probe_stack_bottom:
        .skip   16384
probe_stack_top:

.section .note.GNU-stack,"",@progbits
