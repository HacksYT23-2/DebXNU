# Physical hardware safety

This is experimental kernel work. A broken boot chain or kernel can make a
machine unbootable and may cause data loss if storage is overwritten.

Rules:
- Do not use the computer's primary disk for early tests.
- Keep verified backups and recovery/firmware media.
- Prefer a spare SSD that can be physically disconnected from important disks.
- Never run an install script unless every target disk and partition is verified.
- Do not run `dd`, `wipefs`, `mkfs`, `sgdisk --zap-all`, or an installer against
  a disk based on a guessed `/dev/sdX` name.
- Early tests should be read-only hardware inventory and source builds.
- This repository currently has no installer and no bootable OS image.
