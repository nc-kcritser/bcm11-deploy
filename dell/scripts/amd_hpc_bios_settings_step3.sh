#!/bin/bash
# This script created by the Dell|EMC HPC delivery team.

RAC=/opt/dell/srvadmin/sbin/racadm
$RAC set bios.sysprofilesettings.apbdis Enabled
$RAC set bios.integrateddevices.PciePreferredIoBus Enabled
$RAC jobqueue create BIOS.Setup.1-1 -r pwrcycle -s TIME_NOW
