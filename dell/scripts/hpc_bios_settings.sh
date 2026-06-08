#!/bin/bash
# This script created by the Dell|EMC HPC delivery team.

if [ ! -d /cm/shared/apps/dell/validation/BIOS ]; then
	mkdir -p /cm/shared/apps/dell/validation/BIOS
fi

RAC=/opt/dell/srvadmin/sbin/racadm
SYSCFG=/opt/dell/toolkit/bin/syscfg
LOGDIR=/cm/shared/apps/dell/validation/BIOS
LOG=`hostname -s`.BIOS.`date '+%F_%H%M'`.log
TMPBOOTMODE=`racadm get BIOS.BiosBootSettings.Bootmode|awk -F = '{print $2}'|awk -F ' ' '{print $1}'`
BOOTMODE=`echo $TMPBOOTMODE|awk -F ' ' '{print $2}'`

# Determine if this is a GPU node
gpu=`lspci|grep -i nvidia`

# Make sure OpenManage is started:
/opt/dell/srvadmin/sbin/srvadmin-services.sh start

# Disable default password warning
mysql=`rpm -qa|grep cm-config-mysql`
if [ -z "$mysql" ]; then
echo "Disabling default user/password warning..."
$RAC set iDRAC.Tuning.DefaultCredentialWarning Disabled
fi

# Configure processor settings
echo "Configuring processor settings..."
$RAC set BIOS.ProcSettings.ProcVirtualization Disabled
$RAC set BIOS.ProcSettings.LogicalProc Disabled
$RAC set BIOS.SysProfileSettings.ProcCStates Disabled
$RAC set BIOS.ProcSettings.ProcCores All
$RAC set bios.integrateddevices.snoophldoff Roll2KCycles
$RAC set bios.procsettings.llcprefetch Enabled

# Check for Intel HBM CPU
hbm=`cat /proc/cpuinfo |grep model|grep Max`
if [ ! -z "$hbm" ];then
	$RAC set bios.memsettings.hbmmode HbmCacheMode
fi

# Set the power profile
echo "Configuring power profile..."
$RAC set BIOS.SysProfileSettings.SysProfile PerfOptimized
$RAC set BIOS.SysProfileSettings.EnergyPerformanceBias MaxPower
$RAC set BIOS.SysProfileSettings.ProcPwrPerf MaxPerf

# Configure memory settings
echo "Configuring memory settings..."
$RAC set BIOS.MemSettings.MemOpMode OptimizerMode
$RAC set BIOS.MemSettings.NodeInterleave Disabled

# Set the HPC workload profile
echo "Configuring HPC workload profile..."
$RAC set BIOS.SysProfileSettings.WorkloadProfile HpcProfile

# Set the HPC thermal profile
echo "Configuring thermal profile..."
$RAC set system.thermalsettings.ThermalProfile 1

# Reduce the thermal shutdown temp to 140F
#echo "Configuring thermal shutdown temp..."
#$RAC set system.thermalsettings.AirExhaustTemp 4

# Disable OS to iDRAC pass-thru for iDRAC service module (automatically create a pseudo NIC in OS)
# Unsure if this one is disirable
#$RAC set iDRAC.OS-BMC.AdminState Disabled

# Set Front LCD to hostname (Obviously, will fail if no LCD present)
echo "Configuring LCD to display hostname..."
LCDCONFIG=`hostname -s`
$RAC set System.LCD.lcduserstring $LCDCONFIG

# Set Front LCD to ServiceTag (Obviously, will fail if no LCD present)
#echo "Configuring LCD to display ServiceTag..."
#$RAC set System.LCD.Configuration 32

# Disable ECC support for GPU nodes
if [ ! -z "$gpu" ];then
	nvidia_prog=`find / -name nvidia-smi|grep -v gpu-compute`
        ${nvidia_prog} -e 0
fi

# Configure Power Recovery Policy
echo "Configuring power recovery profile..."
$RAC set BIOS.SysSecurity.AcPwdRcvry Last

# Make sure BIOS doesn't change boot mode on you:
# The script captured the setting when it began.
# Now it's setting it again just to be sure nothing else modified it.
$RAC set BIOS.BiosBootSettings.Bootmode $BOOTMODE

# Export current BIOS settings to log directory for collection
echo "Saving BIOS settings to log..."
$SYSCFG -o $LOGDIR/$LOG

echo "Restarting to apply settings..."

sleep 3

$RAC jobqueue create BIOS.Setup.1-1 -r pwrcycle -s TIME_NOW
