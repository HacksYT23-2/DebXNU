# XNU candidate segment-layout audit

## Purpose

`tools/audit-xnu-layout.py` performs a read-only audit of the pinned XNU
`kernel.development` Mach-O file. It checks whether each non-empty segment's
low 32-bit virtual-address alias can be represented without crossing the
4-GiB boundary, whether candidate ranges overlap, and whether the
`LC_UNIXTHREAD` entry point is in file-backed bytes.

Run it after obtaining the XNU build artifact:

```sh
python3 tools/inspect-macho.py /path/to/kernel.development
python3 tools/audit-xnu-layout.py /path/to/kernel.development
```

The unit tests can run on Linux, without Xcode, a kernel build, or QEMU:

```sh
python3 tools/test-xnu-layout-audit.py
```

## Interpretation

The pinned development artifact previously examined in
[`XNU_ARTIFACT_ANALYSIS.md`](XNU_ARTIFACT_ANALYSIS.md) produced ten
non-overlapping low-32-bit segment aliases ending below 24 MiB. This tool
makes those arithmetic checks reproducible against a newly supplied artifact
rather than relying on a copied report.

A passing result establishes only the following properties of that artifact:

- The Mach-O is structurally parseable as x86_64 `MH_EXECUTE`.
- Each non-empty segment's low 32-bit alias plus `vmsize` stays within the
  32-bit address space.
- The candidate low-address ranges do not overlap one another.
- The thread-state RIP resolves to file-backed bytes in a segment.

It does **not** establish that masking the high bits is the correct physical
load rule. It does not verify segment alignment, page protections, zero-fill
semantics, relocation or slide behavior, kernel collection requirements,
required auxiliary files, firmware memory-map reservations, runtime regions,
or the complete `boot_args` and device tree. It does not load, relocate,
or execute XNU.

The next loader milestone therefore remains blocked on authoritative
revision-specific boot requirements and a controlled QEMU experiment that
loads the correct kernel image and constructs the complete handoff. A report
from this tool must never be treated as authorization to boot from or write to
a physical disk.


## Verified artifact result

The audit was also run against the real `kernel.development` downloaded from
GitHub Actions run [49101725405](https://github.com/HacksYT23-2/DebXNU/actions/runs/49101725405).
The artifact SHA-256 was
`5803cfd500574a6cf52d7c93d4aba2aef49ae66acea6b1abc20aa1c60f912680`.
The read-only audit passed with ten non-overlapping candidate ranges, an
entry alias of `0x00100000`, and an overall candidate span of
`0x00100000` through `0x017d8000` (23,953,408 bytes). The four unit tests
also passed locally: disjoint ranges accepted; overlapping ranges rejected;
4-GiB wrap rejected; and an entry outside file-backed bytes rejected.

This result reproduces the earlier segment arithmetic for this exact artifact.
It does not upgrade the inferred aliases into a verified load contract and
does not make the artifact bootable.
