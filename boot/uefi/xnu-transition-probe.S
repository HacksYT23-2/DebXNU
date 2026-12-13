/* SPDX-License-Identifier: GPL-2.0-or-later
 *
 * Position-independent x86-64 -> legacy 32-bit protected-mode transition
 * probe. This code executes in place inside the EFI image, which the C
 * wrapper verifies is below 4 GiB before switching to the low identity map.
 * It is NOT a kernel loader and never jumps to XNU.
 */
.section .text,"ax",@progbits
.balign 16
.code64
.globl xnu_transition_blob_start
xnu_transition_blob_start:
.globl xnu_transition_probe_entry
xnu_transition_probe_entry:
.type xnu_transition_probe_entry,@function
        cli
        /* SysV arguments: EDI=boot_args, RSI=identity PML4, RDX=low stack top. */
        movl    %edi, %ebx
        movl    %edx, %esp
        andq    $-16, %rsp

        /* Switch to a page table that identity maps 0..4 GiB in 2-MiB pages.
         * The currently executing blob and stack are both below 4 GiB. Clear
         * PGE first so global entries from firmware cannot survive the CR3
         * switch with stale translations.
         */
        movq    %cr4, %rax
        andq    $-129, %rax             /* clear CR4.PGE (bit 7) */
        movq    %rax, %cr4
        movq    %rsi, %cr3

        /* Build the 10-byte GDTR descriptor on our low writable stack. This
         * leaves the in-place EFI image untouched even if its code pages are
         * read-only/executable under firmware page protections.
         */
        subq    $16, %rsp
        movw    $(xnu_transition_gdt_end - xnu_transition_gdt - 1), (%rsp)
        leaq    xnu_transition_gdt(%rip), %rax
        movq    %rax, 2(%rsp)
        lgdt    (%rsp)
        addq    $16, %rsp

        /* Enter a 32-bit compatibility code segment while IA-32e is active. */
        leaq    .Lcompat_entry(%rip), %rax
        pushq   $0x08
        pushq   %rax
        lretq

.code32
.Lcompat_entry:
        /* In compatibility mode, turn paging off. This clears EFER.LMA. */
        movl    %cr0, %eax
        andl    $0x7fffffff, %eax
        movl    %eax, %cr0

        /* With paging now disabled, clear EFER.LME to return to legacy mode. */
        movl    $0xc0000080, %ecx
        rdmsr
        andl    $0xfffffeff, %eax
        wrmsr

        /* Reload flat 32-bit data selectors; retain CS=0x08. */
        movw    $0x10, %ax
        movw    %ax, %ds
        movw    %ax, %es
        movw    %ax, %ss
        xorw    %ax, %ax
        movw    %ax, %fs
        movw    %ax, %gs

        /* XNU pstart's register contract: EAX = physical boot_args pointer. */
        movl    %ebx, %eax
        jmp     .Ldummy_entry

.Ldummy_entry:
        /* Derive the in-image blob base from EIP for position-independent strings. */
        call    .Lget_eip
.Lget_eip:
        popl    %ebp
        subl    $(.Lget_eip - xnu_transition_blob_start), %ebp

        /* Check protected mode on, paging off. */
        movl    %cr0, %edx
        testl   $0x00000001, %edx
        jz      .Lfail_pe
        testl   $0x80000000, %edx
        jnz     .Lfail_pg

        /* Check EFER.LMA and EFER.LME are both clear. */
        movl    $0xc0000080, %ecx
        rdmsr
        testl   $0x00000400, %eax
        jnz     .Lfail_lma
        testl   $0x00000100, %eax
        jnz     .Lfail_lme

        /* Check interrupts remain disabled. */
        pushfl
        popl    %edx
        testl   $0x00000200, %edx
        jnz     .Lfail_if

        /* Check code/data selector values and a valid low boot_args sentinel. */
        movw    %cs, %dx
        cmpw    $0x08, %dx
        jne     .Lfail_cs
        movw    %ds, %dx
        cmpw    $0x10, %dx
        jne     .Lfail_ds
        movw    %es, %dx
        cmpw    $0x10, %dx
        jne     .Lfail_es
        movw    %ss, %dx
        cmpw    $0x10, %dx
        jne     .Lfail_ss
        /* EAX was clobbered by RDMSR; reload the original pointer from EBX. */
        movl    %ebx, %eax
        testl   %eax, %eax
        jz      .Lfail_bootargs
        testl   $0x00000003, %eax
        jnz     .Lfail_alignment
        cmpl    $0x00020000, (%eax) /* Revision=0, Version=2 */
        jne     .Lfail_abi

        leal    (msg_pass - xnu_transition_blob_start)(%ebp), %esi
        call    .Ldebug_write
        movl    $0x10, %eax
        outl    %eax, $0xf4
.Lhalt:
        hlt
        jmp     .Lhalt

.Lfail_pe:
        leal    (msg_bad_pe - xnu_transition_blob_start)(%ebp), %esi
        movl    $0x21, %ebx
        jmp     .Ldebug_failure
.Lfail_pg:
        leal    (msg_bad_pg - xnu_transition_blob_start)(%ebp), %esi
        movl    $0x22, %ebx
        jmp     .Ldebug_failure
.Lfail_lma:
        leal    (msg_bad_lma - xnu_transition_blob_start)(%ebp), %esi
        movl    $0x23, %ebx
        jmp     .Ldebug_failure
.Lfail_lme:
        leal    (msg_bad_lme - xnu_transition_blob_start)(%ebp), %esi
        movl    $0x24, %ebx
        jmp     .Ldebug_failure
.Lfail_if:
        leal    (msg_bad_if - xnu_transition_blob_start)(%ebp), %esi
        movl    $0x25, %ebx
        jmp     .Ldebug_failure
.Lfail_cs:
        leal    (msg_bad_cs - xnu_transition_blob_start)(%ebp), %esi
        movl    $0x26, %ebx
        jmp     .Ldebug_failure
.Lfail_ds:
        leal    (msg_bad_ds - xnu_transition_blob_start)(%ebp), %esi
        movl    $0x27, %ebx
        jmp     .Ldebug_failure
.Lfail_es:
        leal    (msg_bad_es - xnu_transition_blob_start)(%ebp), %esi
        movl    $0x28, %ebx
        jmp     .Ldebug_failure
.Lfail_ss:
        leal    (msg_bad_ss - xnu_transition_blob_start)(%ebp), %esi
        movl    $0x29, %ebx
        jmp     .Ldebug_failure
.Lfail_bootargs:
        leal    (msg_bad_bootargs - xnu_transition_blob_start)(%ebp), %esi
        movl    $0x2a, %ebx
        jmp     .Ldebug_failure
.Lfail_alignment:
        leal    (msg_bad_alignment - xnu_transition_blob_start)(%ebp), %esi
        movl    $0x2b, %ebx
        jmp     .Ldebug_failure
.Lfail_abi:
        leal    (msg_bad_abi - xnu_transition_blob_start)(%ebp), %esi
        movl    $0x2c, %ebx
        jmp     .Ldebug_failure

.Ldebug_failure:
        call    .Ldebug_write
        movl    %ebx, %eax
        outl    %eax, $0xf4
        jmp     .Lhalt

.Ldebug_write:
        movb    (%esi), %al
        testb   %al, %al
        jz      .Ldebug_done
        outb    %al, $0xe9
        incl    %esi
        jmp     .Ldebug_write
.Ldebug_done:
        ret

.balign 8
.globl xnu_transition_gdt
xnu_transition_gdt:
        .quad   0x0000000000000000
        .quad   0x00cf9a000000ffff /* 32-bit ring-0 code, base 0, limit 4 GiB */
        .quad   0x00cf92000000ffff /* 32-bit ring-0 data, base 0, limit 4 GiB */
xnu_transition_gdt_end:

msg_pass:
        .asciz  "DEBXNU_UEFI_LONGMODE_EXIT_PASS: PE=1 PG=0 LMA=0 LME=0 IF=0; flat 32-bit CS/DS/ES/SS; EAX boot_args Revision=0 Version=2\n"
msg_bad_pe:
        .asciz  "FAIL: CR0.PE is clear after transition\n"
msg_bad_pg:
        .asciz  "FAIL: CR0.PG is set after transition\n"
msg_bad_lma:
        .asciz  "FAIL: EFER.LMA is still set after transition\n"
msg_bad_lme:
        .asciz  "FAIL: EFER.LME is still set after transition\n"
msg_bad_if:
        .asciz  "FAIL: interrupts enabled after transition\n"
msg_bad_cs:
        .asciz  "FAIL: CS is not selector 0x08\n"
msg_bad_ds:
        .asciz  "FAIL: DS is not selector 0x10\n"
msg_bad_es:
        .asciz  "FAIL: ES is not selector 0x10\n"
msg_bad_ss:
        .asciz  "FAIL: SS is not selector 0x10\n"
msg_bad_bootargs:
        .asciz  "FAIL: boot_args pointer in EAX is null\n"
msg_bad_alignment:
        .asciz  "FAIL: boot_args pointer is not 4-byte aligned\n"
msg_bad_abi:
        .asciz  "FAIL: boot_args Revision/Version sentinel mismatch\n"

.globl xnu_transition_blob_end
xnu_transition_blob_end:
.size xnu_transition_probe_entry, .-xnu_transition_probe_entry
.section .note.GNU-stack,"",@progbits
