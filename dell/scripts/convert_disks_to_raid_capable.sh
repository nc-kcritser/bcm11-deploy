#!/bin/bash

RAC=/opt/dell/srvadmin/sbin/racadm

mkdir -p /cm/shared/apps/MegaRAID/logs/

HOST=`hostname`

# To get the disk information that goes below, use the following:
# racadm storage get pdisks

$RAC storage converttoraid:Disk.Bay.0:Enclosure.Internal.0-1:RAID.Mezzanine.1-1
$RAC storage converttoraid:Disk.Bay.1:Enclosure.Internal.0-1:RAID.Mezzanine.1-1
$RAC storage converttoraid:Disk.Bay.2:Enclosure.Internal.0-1:RAID.Mezzanine.1-1
$RAC storage converttoraid:Disk.Bay.3:Enclosure.Internal.0-1:RAID.Mezzanine.1-1
$RAC storage converttoraid:Disk.Bay.4:Enclosure.Internal.0-1:RAID.Mezzanine.1-1
$RAC storage converttoraid:Disk.Bay.5:Enclosure.Internal.0-1:RAID.Mezzanine.1-1

# Modify the following to be whatever controller is listed:
#
# racadm jobqueue create RAID.Slot.5-1 -s TIME_NOW --realtime > /cm/shared/apps/MegaRAID/logs/$HOST.jobqueue.log
$RAC jobqueue create RAID.Mezzanine.1-1 -s TIME_NOW --realtime > /cm/shared/apps/MegaRAID/logs/$HOST.jobqueue.log
