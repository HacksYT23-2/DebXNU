/* SPDX-License-Identifier: GPL-2.0-or-later

 * QEMU-only UEFI test for leaving IA-32e long mode and reaching the legacy
 * 32-bit protected-mode environment documented by the pinned XNU pstart.
 * It enters a dummy assembly probe, never the XNU kernel.
 */
#include <efi.h>
#include <efilib.h>
#include <stdint.h>
#include <stddef.h>

#define DEBXNU_PAGE_SIZE 4096ULL
#define DEBXNU_MAX_PHYS  0xffffffffULL
#define DEBXNU_2M        0x200000ULL
#define DEBXNU_4G        0x100000000ULL
#define DEBXNU_CR4_PAE   (1ULL << 5)
#define DEBXNU_CR4_LA57  (1ULL << 12)

extern UINT8 xnu_transition_blob_start[];
extern UINT8 xnu_transition_blob_end[];
extern void xnu_transition_probe_entry(UINT32, UINT64, UINT32) __attribute__((noreturn));

static UINT64
read_cr4(void)
{
    UINT64 value;
    __asm__ volatile("mov %%cr4, %0" : "=r"(value));
    return value;
}

static UINT64
read_cr0(void)
{
    UINT64 value;
    __asm__ volatile("mov %%cr0, %0" : "=r"(value));
    return value;
}

static UINT64
read_msr(UINT32 msr)
{
    UINT32 low, high;
    __asm__ volatile("rdmsr" : "=a"(low), "=d"(high) : "c"(msr));
    return ((UINT64)high << 32) | low;
}

static EFI_STATUS
allocate_low_pages(EFI_BOOT_SERVICES *bs, UINTN pages, EFI_PHYSICAL_ADDRESS *address)
{
    EFI_PHYSICAL_ADDRESS maximum = DEBXNU_MAX_PHYS;
    EFI_STATUS status = uefi_call_wrapper(bs->AllocatePages, 4,
        AllocateMaxAddress, EfiLoaderData, pages, &maximum);
    if (EFI_ERROR(status))
        return status;
    if (maximum == 0 || maximum > DEBXNU_MAX_PHYS ||
        (UINT64)pages > (DEBXNU_4G - maximum) / DEBXNU_PAGE_SIZE) {
        (void)uefi_call_wrapper(bs->FreePages, 2, maximum, pages);
        return EFI_OUT_OF_RESOURCES;
    }
    *address = maximum;
    return EFI_SUCCESS;
}

static EFI_STATUS
prepare_identity_page_tables(EFI_BOOT_SERVICES *bs, EFI_PHYSICAL_ADDRESS *root_out)
{
    EFI_STATUS status;
    EFI_PHYSICAL_ADDRESS base = 0;
    UINT64 *pml4;
    UINT64 *pdpt;
    UINTN pd_index;
    UINTN entry_index;

    /* One PML4, one PDPT, and four page directories (6 contiguous pages). */
    status = allocate_low_pages(bs, 6, &base);
    if (EFI_ERROR(status))
        return status;
    SetMem((VOID *)(UINTN)base, 6 * DEBXNU_PAGE_SIZE, 0);

    pml4 = (UINT64 *)(UINTN)base;
    pdpt = (UINT64 *)(UINTN)(base + DEBXNU_PAGE_SIZE);
    pml4[0] = (base + DEBXNU_PAGE_SIZE) | 0x003ULL;

    for (pd_index = 0; pd_index < 4; pd_index++) {
        EFI_PHYSICAL_ADDRESS pd_address = base + (2 + pd_index) * DEBXNU_PAGE_SIZE;
        UINT64 *pd = (UINT64 *)(UINTN)pd_address;
        pdpt[pd_index] = pd_address | 0x003ULL;
        for (entry_index = 0; entry_index < 512; entry_index++) {
            UINT64 physical = ((UINT64)pd_index * 512 + entry_index) * DEBXNU_2M;
            pd[entry_index] = physical | 0x083ULL; /* present | writable | 2-MiB page */
        }
    }

    *root_out = base;
    return EFI_SUCCESS;
}

static EFI_STATUS
prepare_low_buffers(EFI_BOOT_SERVICES *bs,
    EFI_PHYSICAL_ADDRESS *stack_address,
    EFI_PHYSICAL_ADDRESS *boot_args_address)
{
    EFI_STATUS status;
    UINT64 blob_start = (UINT64)(UINTN)xnu_transition_blob_start;
    UINT64 blob_end = (UINT64)(UINTN)xnu_transition_blob_end;
    UINT64 blob_size = blob_end - blob_start;
    UINTN args_index;

    if (blob_size == 0 || blob_size > 64 * 1024 ||
        blob_start >= DEBXNU_4G || blob_end < blob_start || blob_end > DEBXNU_4G)
        return EFI_UNSUPPORTED;

    /* The transition blob remains in the loaded EFI application's executable
     * image. Requiring its full address range below 4 GiB means our new
     * identity map preserves its current linear/physical location.
     */
    status = allocate_low_pages(bs, 4, stack_address);
    if (EFI_ERROR(status))
        return status;
    status = allocate_low_pages(bs, 1, boot_args_address);
    if (EFI_ERROR(status))
        return status;

    SetMem((VOID *)(UINTN)*stack_address, 4 * DEBXNU_PAGE_SIZE, 0);
    SetMem((VOID *)(UINTN)*boot_args_address, DEBXNU_PAGE_SIZE, 0);

    /* ABI sentinel only: Revision=0, Version=2, rest zeroed. */
    args_index = (UINTN)*boot_args_address;
    ((UINT16 *)(UINTN)args_index)[0] = 0;
    ((UINT16 *)(UINTN)args_index)[1] = 2;
    return EFI_SUCCESS;
}

EFI_STATUS
efi_main(EFI_HANDLE image_handle, EFI_SYSTEM_TABLE *system_table)
{
    EFI_STATUS status;
    EFI_BOOT_SERVICES *bs;
    EFI_PHYSICAL_ADDRESS page_table_root = 0;
    EFI_PHYSICAL_ADDRESS stack_address = 0;
    EFI_PHYSICAL_ADDRESS boot_args_address = 0;
    EFI_PHYSICAL_ADDRESS transition_address = (EFI_PHYSICAL_ADDRESS)(UINTN)xnu_transition_blob_start;
    EFI_MEMORY_DESCRIPTOR *memory_map = NULL;
    UINTN memory_map_size = 0;
    UINTN memory_map_capacity = 0;
    UINTN map_key = 0;
    UINTN descriptor_size = 0;
    UINT32 descriptor_version = 0;
    UINT64 cr0, cr4, efer;
    UINTN retry;
    UINT32 stack_top;

    InitializeLib(image_handle, system_table);
    bs = system_table->BootServices;

    Print(L"DebXNU UEFI long-mode exit test\r\n");
    Print(L"This exits Boot Services and calls a dummy 32-bit entry; it does not load XNU.\r\n");

    cr0 = read_cr0();
    cr4 = read_cr4();
    efer = read_msr(0xc0000080U);
    if ((cr0 & 0x80000001ULL) != 0x80000001ULL ||
        (efer & ((1ULL << 10) | (1ULL << 8))) != ((1ULL << 10) | (1ULL << 8))) {
        Print(L"Unexpected UEFI CPU mode: CR0=0x%lx EFER=0x%lx\r\n", cr0, efer);
        return EFI_UNSUPPORTED;
    }
    if ((cr4 & DEBXNU_CR4_PAE) == 0 || (cr4 & DEBXNU_CR4_LA57) != 0) {
        Print(L"Unsupported CR4 layout for this 4-level test: CR4=0x%lx\r\n", cr4);
        return EFI_UNSUPPORTED;
    }

    status = prepare_identity_page_tables(bs, &page_table_root);
    if (EFI_ERROR(status)) {
        Print(L"Could not allocate low identity page tables: 0x%lx\r\n", status);
        return status;
    }
    status = prepare_low_buffers(bs, &stack_address, &boot_args_address);
    if (EFI_ERROR(status)) {
        Print(L"Could not prepare low transition buffers: 0x%lx\r\n", status);
        return status;
    }

    if (page_table_root > DEBXNU_MAX_PHYS || transition_address > DEBXNU_MAX_PHYS ||
        stack_address > DEBXNU_MAX_PHYS || boot_args_address > DEBXNU_MAX_PHYS ||
        stack_address + 4 * DEBXNU_PAGE_SIZE > DEBXNU_4G ||
        boot_args_address + DEBXNU_PAGE_SIZE > DEBXNU_4G) {
        Print(L"A transition buffer was allocated above 4 GiB.\r\n");
        return EFI_OUT_OF_RESOURCES;
    }

    stack_top = (UINT32)(stack_address + 4 * DEBXNU_PAGE_SIZE - 16);
    Print(L"Low identity page tables: 0x%lx; transition blob: 0x%lx; boot_args sentinel: 0x%lx\r\n",
        page_table_root, transition_address, boot_args_address);

    /* Allocate a generously sized final memory map buffer before the last map query. */
    status = uefi_call_wrapper(bs->GetMemoryMap, 5, &memory_map_size,
        NULL, &map_key, &descriptor_size, &descriptor_version);
    if (status != EFI_BUFFER_TOO_SMALL || descriptor_size == 0) {
        Print(L"Could not size the final UEFI memory map: 0x%lx\r\n", status);
        return EFI_DEVICE_ERROR;
    }
    if (descriptor_size > ((UINTN)-1 - memory_map_size) / 32) {
        Print(L"Final memory map size arithmetic overflowed.\r\n");
        return EFI_OUT_OF_RESOURCES;
    }
    memory_map_capacity = memory_map_size + descriptor_size * 32;
    status = uefi_call_wrapper(bs->AllocatePool, 3, EfiLoaderData,
        memory_map_capacity, (VOID **)&memory_map);
    if (EFI_ERROR(status)) {
        Print(L"Could not allocate final memory map buffer: 0x%lx\r\n", status);
        return status;
    }

    /* No allocation or other boot-service operation may occur between the
     * successful GetMemoryMap and ExitBootServices calls. Retry a stale key.
     */
    for (retry = 0; retry < 2; retry++) {
        memory_map_size = memory_map_capacity;
        status = uefi_call_wrapper(bs->GetMemoryMap, 5, &memory_map_size,
            memory_map, &map_key, &descriptor_size, &descriptor_version);
        if (EFI_ERROR(status)) {
            Print(L"Final GetMemoryMap failed: 0x%lx\r\n", status);
            return status;
        }
        status = uefi_call_wrapper(bs->ExitBootServices, 2, image_handle, map_key);
        if (!EFI_ERROR(status))
            break;
        if (status != EFI_INVALID_PARAMETER) {
            Print(L"ExitBootServices failed: 0x%lx\r\n", status);
            return status;
        }
    }
    if (EFI_ERROR(status)) {
        /* Firmware services may be partially shut down after repeated failure. */
        return EFI_ABORTED;
    }

    /* The in-image transition blob and its GDT were checked to be below 4 GiB
     * and are identity-mapped by the new page tables. From here onward there
     * are no firmware calls and no return to this EFI application.
     */
    xnu_transition_probe_entry((UINT32)boot_args_address, page_table_root, stack_top);
    __builtin_unreachable();
}
