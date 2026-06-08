#!/bin/bash

RAC="/opt/dell/srvadmin/sbin/racadm --nocertwarn"

# NOTE: To create an encrypted virtual disk, you must first add the key and passphrase to the controller.
# Then you must add "-sd enabled" to the end of the line that creates the virtual disk.

raid_level=1

virtual_disk_name=VD_0

# To see the controllers installed on the system, use 'racadm storage get controllers'
# Set this variable to the correct controller.
controller=RAID.SL.3-1

# To see the disks installed on the system, use 'racadm storage get pdisks'
# Set the variables below to the correct disks that are present.
disk1=Disk.Bay.0:Enclosure.Internal.0-1
disk2=Disk.Bay.1:Enclosure.Internal.0-1
disk3=Disk.Bay.2:Enclosure.Internal.0-1
disk4=Disk.Bay.3:Enclosure.Internal.0-1
disk5=Disk.Bay.4:Enclosure.Internal.0-1
disk6=Disk.Bay.5:Enclosure.Internal.0-1

hotsparedisk=Disk.Bay.6:Enclosure.Internal.0-1

# Create RAID1
$RAC raid createvd:${controller} -rl r${raid_level} -wp wb -rp ra -name ${virtual_disk_name} -pdkey:${disk1}:${controller},${disk2}:${controller}

# Create RAID0
# For this, you *could* just change the RAID type, but you can also add more disks if present
#$RAC raid createvd:${controller} -rl r${raid_level} -wp wb -rp ra -name ${virtual_disk_name} -pdkey:${disk1}:${controller},${disk2}:${controller}

# Create RAID5
#$RAC raid createvd:${controller} -rl r${raid_level} -wp wb -rp ra -name ${virtual_disk_name} -pdkey:${disk1}:${controller},${disk2}:${controller},${disk3}:${controller}

# Create RAID6
#$RAC raid createvd:${controller} -rl r${raid_level} -wp wb -rp ra -name ${virtual_disk_name} -pdkey:${disk1}:${controller},${disk2}:${controller},${disk3}:${controller},${disk4}:${controller}

# Assign hot spare
#$RAC storage hotspare:${hotsparedisk}:${controller} -assign yes

$RAC jobqueue create ${controller} -s TIME_NOW --realtime
