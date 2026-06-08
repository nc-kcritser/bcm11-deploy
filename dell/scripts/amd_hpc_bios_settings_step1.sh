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

# Evaluate hardware for processor settings
l3_cache=`hwloc-info -s l3cache:all | wc -l`
cores=` lscpu | grep ^CPU\(s\) | awk '{print $2}'`
threads=$((cores/l3_cache))

dimm_slots=`lshw -class memory | awk '/bank/ {count++} END {print count}'`
empty_dimm_slots=`lshw -class memory | awk '/empty/ {count++} END {print count}'`
installed_dimms=$(($dimm_slots-$empty_dimm_slots))

if [ "$dimm_slots" == "$installed_dimms" ];then
	full=yes
else
	full=no
fi

if [ "${threads}" == "4" ] && [ "${full}" == "yes" ];then
	NumaNodesPerSocket=4
else
	NumaNodesPerSocket=2
fi

# Configure processor settings
echo "Configuring processor settings..."
$RAC set BIOS.ProcSettings.ProcVirtualization Disabled
$RAC set BIOS.ProcSettings.NumaNodesPerSocket ${NumaNodesPerSocket}
$RAC set BIOS.ProcSettings.LogicalProc Disabled
$RAC set BIOS.SysProfileSettings.ProcCStates Disabled
$RAC set BIOS.ProcSettings.ProcCores All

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

	#If there is more than one GPU, disable SubNumaCluster
	gpu_count=`lspci|grep -i nvidia|wc -l`
	if [ $gpu_count -gt "1" ];then
		$RAC set BIOS.ProcSettings.SubNumaCluster Disabled
	fi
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
