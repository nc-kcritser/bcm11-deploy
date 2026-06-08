#!/bin/bash

RAC=/opt/dell/srvadmin/sbin/racadm

# Configure booting to PXE device first:
$RAC set bios.bootsettings.bootseq NIC.Embedded.1-1-1,HardDisk.List.1-1

# Configure booting to InfiniBand device first:
#racadm set bios.bootsettings.bootseq InfiniBand.Slot.4-1,HardDisk.List.1-1

# Configure booting to disk first (example: Storage node):
#racadm set bios.bootsettings.bootseq HardDisk.List.1-1;NIC.Embedded.1-1-1

$RAC jobqueue create BIOS.Setup.1-1 -r pwrcycle -s TIME_NOW
