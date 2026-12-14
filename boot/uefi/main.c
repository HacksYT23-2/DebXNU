#include <efi.h>
#include <stddef.h>
#include <efilib.h>
#include <pexpert/i386/boot.h>

/* Mach-O constants/layout match Apple's pinned loader.h and mach/machine.h. */
#define DEBXNU_MH_MAGIC_64 0xfeedfacfU
#define DEBXNU_CPU_TYPE_X86_64 0x01000007U
#define DEBXNU_MH_EXECUTE 0x2U
#define DEBXNU_LC_SEGMENT_64 0x19U
#define DEBXNU_LC_UNIXTHREAD 0x5U
#define DEBXNU_X86_THREAD_STATE64 4U
#define DEBXNU_X86_THREAD_STATE64_COUNT 42U
#define DEBXNU_X86_THREAD_STATE64_RIP_INDEX 16U

struct debxnu_mach_header_64 {
	UINT32 magic, cputype, cpusubtype, filetype;
	UINT32 ncmds, sizeofcmds, flags, reserved;
};

struct debxnu_load_command {
	UINT32 cmd, cmdsize;
};

struct debxnu_segment_command_64 {
	UINT32 cmd, cmdsize;
	CHAR8 segname[16];
	UINT64 vmaddr, vmsize, fileoff, filesize;
	INT32 maxprot, initprot;
	UINT32 nsects, flags;
};

struct debxnu_section_64 {
	CHAR8 sectname[16], segname[16];
	UINT64 addr, size;
	UINT32 offset, align, reloff, nreloc, flags, reserved1, reserved2, reserved3;
};

#define DEBXNU_UINT64_MAX ((UINT64)~0ULL)

_Static_assert(sizeof(struct debxnu_mach_header_64) == 32, "Mach-O 64 header layout changed");
_Static_assert(sizeof(struct debxnu_segment_command_64) == 72, "Mach-O 64 segment layout changed");
_Static_assert(sizeof(struct debxnu_section_64) == 80, "Mach-O 64 section layout changed");

_Static_assert(sizeof(boot_args) == 4096, "unexpected XNU x86 boot_args ABI size");
_Static_assert(kBootArgsRevision == 0, "unexpected XNU x86 boot_args revision");
_Static_assert(kBootArgsVersion == 2, "unexpected XNU x86 boot_args version");
_Static_assert(sizeof(EfiMemoryRange) == 40, "unexpected XNU EfiMemoryRange ABI size");
_Static_assert(sizeof(Boot_VideoV1) == 24, "unexpected XNU Boot_VideoV1 ABI size");
_Static_assert(sizeof(Boot_Video) == 56, "unexpected XNU Boot_Video ABI size");
_Static_assert(offsetof(boot_args, CommandLine) == 8, "unexpected boot_args CommandLine offset");
_Static_assert(offsetof(boot_args, MemoryMap) == 1032, "unexpected boot_args MemoryMap offset");
_Static_assert(offsetof(boot_args, MemoryMapDescriptorSize) == 1040, "unexpected boot_args MemoryMapDescriptorSize offset");
_Static_assert(offsetof(boot_args, VideoV1) == 1048, "unexpected boot_args VideoV1 offset");
_Static_assert(offsetof(boot_args, deviceTreeP) == 1072, "unexpected boot_args deviceTreeP offset");
_Static_assert(offsetof(boot_args, kaddr) == 1080, "unexpected boot_args kaddr offset");
_Static_assert(offsetof(boot_args, ksize) == 1084, "unexpected boot_args ksize offset");
_Static_assert(offsetof(boot_args, efiRuntimeServicesPageStart) == 1088, "unexpected boot_args runtime page offset");
_Static_assert(offsetof(boot_args, PhysicalMemorySize) == 1144, "unexpected boot_args PhysicalMemorySize offset");
_Static_assert(offsetof(boot_args, Video) == 1192, "unexpected boot_args Video offset");
_Static_assert(offsetof(boot_args, KC_hdrs_vaddr) == 1256, "unexpected boot_args KC_hdrs_vaddr offset");

static EFI_SERIAL_IO_PROTOCOL *serial_io;

static int
file_range_is_valid(UINT64 offset, UINT64 length, UINT64 file_size)
{
	return offset <= file_size && length <= file_size - offset;
}

static void
serial_write(const char *message)
{
	UINTN size;

	if (serial_io == NULL)
		return;
	for (size = 0; message[size] != '\0'; size++)
		;
	uefi_call_wrapper(serial_io->Write, 3, serial_io, &size, (VOID *)message);
}

static EFI_STATUS
probe_xnu_kernel(EFI_HANDLE image_handle, EFI_SYSTEM_TABLE *system_table)
{
	EFI_STATUS status;
	EFI_LOADED_IMAGE *loaded_image = NULL;
	EFI_SIMPLE_FILE_SYSTEM_PROTOCOL *file_system = NULL;
	EFI_FILE_PROTOCOL *root = NULL;
	EFI_FILE_PROTOCOL *kernel_file = NULL;
	EFI_FILE_INFO *file_info = NULL;
	struct debxnu_mach_header_64 header;
	struct debxnu_load_command *commands = NULL;
	UINTN file_info_size = 0;
	UINTN header_size = sizeof(header);
	UINTN commands_size;
	UINTN cursor = 0;
	UINT32 command_index;
	UINT32 segment_count = 0;
	UINT32 entry_count = 0;
	UINT64 entry_vmaddr = 0;
	BOOLEAN entry_is_file_backed = FALSE;
	EFI_STATUS result = EFI_SUCCESS;

	status = uefi_call_wrapper(system_table->BootServices->HandleProtocol, 3,
	    image_handle, &LoadedImageProtocol, (VOID **)&loaded_image);
	if (EFI_ERROR(status))
		return status;
	status = uefi_call_wrapper(system_table->BootServices->HandleProtocol, 3,
	    loaded_image->DeviceHandle, &FileSystemProtocol, (VOID **)&file_system);
	if (EFI_ERROR(status))
		return status;
	status = uefi_call_wrapper(file_system->OpenVolume, 2, file_system, &root);
	if (EFI_ERROR(status))
		return status;

	status = uefi_call_wrapper(root->Open, 5, root, &kernel_file,
	    L"\\EFI\\DEBXNU\\kernel.development", EFI_FILE_MODE_READ, 0);
	if (EFI_ERROR(status)) {
		serial_write("XNU kernel image not found at EFI/DEBXNU/kernel.development\r\n");
		result = EFI_NOT_FOUND;
		goto done;
	}

	status = uefi_call_wrapper(kernel_file->GetInfo, 4, kernel_file,
	    &GenericFileInfo, &file_info_size, NULL);
	if (status != EFI_BUFFER_TOO_SMALL || file_info_size < SIZE_OF_EFI_FILE_INFO) {
		result = EFI_LOAD_ERROR;
		goto done;
	}
	status = uefi_call_wrapper(system_table->BootServices->AllocatePool, 3,
	    EfiLoaderData, file_info_size, (VOID **)&file_info);
	if (EFI_ERROR(status)) {
		result = status;
		goto done;
	}
	status = uefi_call_wrapper(kernel_file->GetInfo, 4, kernel_file,
	    &GenericFileInfo, &file_info_size, file_info);
	if (EFI_ERROR(status) || file_info->FileSize < sizeof(header)) {
		result = EFI_LOAD_ERROR;
		goto done;
	}

	status = uefi_call_wrapper(kernel_file->Read, 3, kernel_file, &header_size, &header);
	if (EFI_ERROR(status) || header_size != sizeof(header) ||
	    header.magic != DEBXNU_MH_MAGIC_64 || header.cputype != DEBXNU_CPU_TYPE_X86_64 ||
	    header.filetype != DEBXNU_MH_EXECUTE || header.ncmds == 0 ||
	    header.ncmds > (header.sizeofcmds / sizeof(struct debxnu_load_command)) ||
	    header.sizeofcmds > (1024 * 1024) ||
	    header.sizeofcmds > file_info->FileSize - sizeof(header)) {
		result = EFI_LOAD_ERROR;
		goto done;
	}

	commands_size = header.sizeofcmds;
	status = uefi_call_wrapper(system_table->BootServices->AllocatePool, 3,
	    EfiLoaderData, commands_size, (VOID **)&commands);
	if (EFI_ERROR(status)) {
		result = status;
		goto done;
	}
	status = uefi_call_wrapper(kernel_file->Read, 3, kernel_file, &commands_size, commands);
	if (EFI_ERROR(status) || commands_size != header.sizeofcmds) {
		result = EFI_LOAD_ERROR;
		goto done;
	}

	for (command_index = 0; command_index < header.ncmds; command_index++) {
		struct debxnu_load_command *command;

		if (cursor > header.sizeofcmds - sizeof(struct debxnu_load_command)) {
			result = EFI_LOAD_ERROR;
			goto done;
		}
		command = (struct debxnu_load_command *)((UINT8 *)commands + cursor);
		if (command->cmdsize < sizeof(struct debxnu_load_command) ||
		    (command->cmdsize & 7) != 0 ||
		    command->cmdsize > header.sizeofcmds - cursor) {
			result = EFI_LOAD_ERROR;
			goto done;
		}
		if (command->cmd == DEBXNU_LC_UNIXTHREAD) {
			UINTN thread_cursor = sizeof(struct debxnu_load_command);
			UINTN command_end = command->cmdsize;
			UINT8 *command_bytes = (UINT8 *)command;

			if (command->cmdsize < thread_cursor + 2 * sizeof(UINT32)) {
				result = EFI_LOAD_ERROR;
				goto done;
			}
			while (thread_cursor <= command_end - 2 * sizeof(UINT32)) {
				UINT32 flavor, count;
				UINTN state_bytes;
				UINT8 *state;

				CopyMem(&flavor, command_bytes + thread_cursor, sizeof(flavor));
				CopyMem(&count, command_bytes + thread_cursor + sizeof(UINT32), sizeof(count));
				thread_cursor += 2 * sizeof(UINT32);
				if (count > (command_end - thread_cursor) / sizeof(UINT32)) {
					result = EFI_LOAD_ERROR;
					goto done;
				}
				state_bytes = (UINTN)count * sizeof(UINT32);
				state = command_bytes + thread_cursor;
				if (flavor == DEBXNU_X86_THREAD_STATE64) {
					if (count < DEBXNU_X86_THREAD_STATE64_COUNT || entry_count != 0) {
						result = EFI_LOAD_ERROR;
						goto done;
					}
					CopyMem(&entry_vmaddr,
					    state + DEBXNU_X86_THREAD_STATE64_RIP_INDEX * sizeof(UINT64),
					    sizeof(entry_vmaddr));
					entry_count++;
				}
				thread_cursor += state_bytes;
			}
			if (thread_cursor != command_end) {
				result = EFI_LOAD_ERROR;
				goto done;
			}
		}
		if (command->cmd == DEBXNU_LC_SEGMENT_64) {
			struct debxnu_segment_command_64 *segment = (struct debxnu_segment_command_64 *)command;
			if (command->cmdsize < sizeof(*segment) ||
			    (command->cmdsize - sizeof(*segment)) % sizeof(struct debxnu_section_64) != 0 ||
			    segment->nsects !=
			    (command->cmdsize - sizeof(*segment)) / sizeof(struct debxnu_section_64) ||
			    segment->filesize > segment->vmsize ||
			    segment->vmsize > DEBXNU_UINT64_MAX - segment->vmaddr ||
			    !file_range_is_valid(segment->fileoff, segment->filesize,
			        file_info->FileSize)) {
				result = EFI_LOAD_ERROR;
				goto done;
			}
			if (segment->filesize != 0)
				segment_count++;
		}
		cursor += command->cmdsize;
	}
	if (cursor != header.sizeofcmds || segment_count == 0 || entry_count != 1 || entry_vmaddr == 0) {
		result = EFI_LOAD_ERROR;
		goto done;
	}

	/* The LC_UNIXTHREAD RIP must resolve to bytes supplied by a file-backed segment. */
	cursor = 0;
	for (command_index = 0; command_index < header.ncmds; command_index++) {
		struct debxnu_load_command *command =
		    (struct debxnu_load_command *)((UINT8 *)commands + cursor);
		if (command->cmd == DEBXNU_LC_SEGMENT_64) {
			struct debxnu_segment_command_64 *segment = (struct debxnu_segment_command_64 *)command;
			if (entry_vmaddr >= segment->vmaddr &&
			    entry_vmaddr - segment->vmaddr < segment->filesize) {
				entry_is_file_backed = TRUE;
				break;
			}
		}
		cursor += command->cmdsize;
	}
	if (!entry_is_file_backed) {
		result = EFI_LOAD_ERROR;
		goto done;
	}
	serial_write("XNU kernel Mach-O 64 x86_64 header, segments, and entry validated\r\n");


done:
	if (commands != NULL)
		uefi_call_wrapper(system_table->BootServices->FreePool, 1, commands);
	if (file_info != NULL)
		uefi_call_wrapper(system_table->BootServices->FreePool, 1, file_info);
	if (kernel_file != NULL)
		uefi_call_wrapper(kernel_file->Close, 1, kernel_file);
	if (root != NULL)
		uefi_call_wrapper(root->Close, 1, root);
	if (result == EFI_LOAD_ERROR)
		serial_write("XNU kernel image failed Mach-O validation\r\n");
	return result;
}

EFI_STATUS
efi_main(EFI_HANDLE image_handle, EFI_SYSTEM_TABLE *system_table)
{
	EFI_STATUS status;
	EFI_GRAPHICS_OUTPUT_PROTOCOL *gop = NULL;
	EFI_MEMORY_DESCRIPTOR *memory_map = NULL;
	UINTN memory_map_size = 0;
	UINTN map_key = 0;
	UINTN descriptor_size = 0;
	UINT32 descriptor_version = 0;
	UINTN map_entries = 0;
	UINTN memory_map_capacity = 0;
	UINTN pool_size;

	InitializeLib(image_handle, system_table);
	(void)uefi_call_wrapper(system_table->BootServices->LocateProtocol, 3,
	    &SerialIoProtocol, NULL, (VOID **)&serial_io);

	Print(L"Debxnu UEFI loader prototype\r\n");
	Print(L"Target: x86_64 UEFI PC\r\n");
	Print(L"Kernel: Apple XNU (Mach + BSD)\r\n\r\n");
	serial_write("Debxnu UEFI loader prototype\r\n");
	serial_write("Target: x86_64 UEFI PC; kernel: Apple XNU (Mach + BSD)\r\n");
	serial_write("Pinned XNU x86 boot_args ABI verified: revision 0, version 2, 4096 bytes\r\n");

	status = probe_xnu_kernel(image_handle, system_table);
	if (EFI_ERROR(status) && status != EFI_NOT_FOUND)
		Print(L"XNU image probe failed (status 0x%lx)\r\n", status);

	status = uefi_call_wrapper(system_table->BootServices->LocateProtocol, 3,
	    &GraphicsOutputProtocol, NULL, (VOID **)&gop);
	if (EFI_ERROR(status)) {
		Print(L"GOP: unavailable (status 0x%lx)\r\n", status);
		serial_write("GOP: unavailable\r\n");
	} else {
		Print(L"GOP: %ux%u framebuffer available\r\n",
		    gop->Mode->Info->HorizontalResolution,
		    gop->Mode->Info->VerticalResolution);
		serial_write("GOP: available\r\n");
	}

	status = uefi_call_wrapper(system_table->BootServices->GetMemoryMap, 5,
	    &memory_map_size, memory_map, &map_key, &descriptor_size,
	    &descriptor_version);
	if (status != EFI_BUFFER_TOO_SMALL || descriptor_size == 0) {
		Print(L"Memory map query failed (status 0x%lx)\r\n", status);
		return EFI_DEVICE_ERROR;
	}

	/* Leave room for descriptors created while allocating the map buffer. */
	memory_map_capacity = memory_map_size + (descriptor_size * 8);
	pool_size = memory_map_capacity;
	status = uefi_call_wrapper(system_table->BootServices->AllocatePool, 3,
	    EfiLoaderData, pool_size, (VOID **)&memory_map);
	if (EFI_ERROR(status)) {
		Print(L"Could not allocate memory-map buffer (status 0x%lx)\r\n", status);
		return status;
	}

	memory_map_size = memory_map_capacity;
	status = uefi_call_wrapper(system_table->BootServices->GetMemoryMap, 5,
	    &memory_map_size, memory_map, &map_key, &descriptor_size,
	    &descriptor_version);
	if (EFI_ERROR(status) || descriptor_size == 0) {
		Print(L"Memory map read failed (status 0x%lx)\r\n", status);
		uefi_call_wrapper(system_table->BootServices->FreePool, 1, memory_map);
		return EFI_DEVICE_ERROR;
	}

	map_entries = memory_map_size / descriptor_size;
	Print(L"UEFI memory map: %lu descriptors (version %u)\r\n",
	    map_entries, descriptor_version);
	serial_write("UEFI memory map: read successfully\r\n");
	Print(L"\r\nKernel handoff is intentionally disabled.\r\n");
	Print(L"XNU kernelcache, boot_args, and platform handoff are not ready.\r\n");
	Print(L"No disks or partitions were modified.\r\n");
	serial_write("Kernel handoff intentionally disabled; no storage writes performed.\r\n");

	uefi_call_wrapper(system_table->BootServices->FreePool, 1, memory_map);
	return EFI_SUCCESS;
}
