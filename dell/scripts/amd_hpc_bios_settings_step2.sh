#!/bin/bash
# This script created by the Dell|EMC HPC delivery team.

RAC=/opt/dell/srvadmin/sbin/racadm

# Make sure OpenManage is started:
/opt/dell/srvadmin/sbin/srvadmin-services.sh start

# Set the power profile
echo "Configuring power profile..."
$RAC set BIOS.SysProfileSettings.SysProfile Custom
$RAC jobqueue create BIOS.Setup.1-1 -r pwrcycle -s TIME_NOW
