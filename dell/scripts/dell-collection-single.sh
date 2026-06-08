#!/bin/bash

RAC=/opt/dell/srvadmin/sbin/racadm

node=$1

nic=$2

infofile=Aerojet-Server_Info-04-16-2024.csv


if [ -z "$1" ] && [ -z "$2" ];
	then
	echo "You must enter the hostname and interface for mac capture!"
	echo " Example: ./single-node-collection.sh storage eno8303"
	exit 1
fi

intelcpu () {
	# This routine to collect info for Intel CPUs
	cpu_model=`pdsh -w ${node} cat /proc/cpuinfo|grep "model name"|head -1|awk -F ' ' '{print $8}'`
	cpu_freq=`pdsh -w ${node} cat /proc/cpuinfo|grep "model name"|head -1|awk -F ' ' '{print $11}'`
}

amdcpu () {
	# This routine to collect info for AMD CPUs
	cpu_model=`pdsh -w ${node} cat /proc/cpuinfo |grep AMD|tail -1|awk -F : '{print $3}'|awk -F " " '{print $3}'`
	cpu_freq=`pdsh -w ${node} cat /proc/cpuinfo|grep MHz|tail -1|awk -F : '{print $3}'|awk -F " " '{print $1}'`
}

# Use pdsh to get info from node
gatherinfo () {
        ServiceTag=`pdsh -w ${node} $RAC getsvctag|head -1|awk -F : '{print $2}'`
        Model=`pdsh -w ${node} $RAC getsysinfo|grep Model|awk -F = '{print $2}'|awk -F ' ' '{print $2}'`
        bios_version=`pdsh -w ${node} $RAC getsysinfo -w -s|grep "System BIOS Version"|awk -F = '{print $2}'`
	cpld_version=`pdsh -w ${node} $RAC get BIOS.sysinformation.SystemCpldVersion|awk -F = '{print $2}'|grep -v BIOS`
        idrac_fw_version=`pdsh -w ${node} $RAC get iDRAC.Info|grep Version|grep -v CPLD|grep -v IPMI|grep -v Rollback|awk -F = '{print $2}'`
        MAC=`pdsh -w ${node} ifconfig ${nic}|grep ether|awk -F ' ' '{print $3}'`
        nic_speed=`pdsh -w ${node} ethtool ${nic}|grep Speed|awk -F : '{print $3}'`
	ip_addr=`cmsh -c "device;use ${node};get ip;commit"`
		cpu_vendor=`pdsh -w ${node} cat /proc/cpuinfo|grep AuthenticAMD|tail -1|awk -F : '{print $3}'|sed -e 's/^[ \t]*//'`
		num_cpu=`pdsh -w ${node} cat /proc/cpuinfo|grep processor|wc -l`
		if [ "$cpu_vendor" == AuthenticAMD ];then
			amdcpu
		else
			intelcpu
		fi
        mem=`pdsh -w ${node} free -g|grep Mem|awk -F ' ' '{print $3}'`
        ib_dev=`pdsh -w ${node} ibstat|head -1|awk -F \' '{print $2}'`
		ib_guid=`pdsh -w ${node} ibstat|grep "Node GUID"|head -1|awk -F ' ' '{print $4}'`
        ib_rate=`pdsh -w ${node} ibstat|grep Rate|head -1|awk -F : '{print $3}'`
        ib_fw_version=`pdsh -w ${node} ibstat|grep Firmware|head -1|awk -F : '{print $3}'`
        HDD_manufacturer=`pdsh -w ${node} $RAC storage get pdisks -o|grep Manufacturer|head -1|awk -F = '{print $2}'`
        HDD_serial=`pdsh -w ${node} $RAC storage get pdisks -o|grep SerialNumber|head -1|awk -F = '{print $2}'`
        mode=`pdsh -w ${node} $RAC get BIOS.BiosBootSettings.BootMode|grep -v Settings|awk -F = '{print $2}'`
		if [ "$mode" == "Bios" ];then
			bootdev=`pdsh -w ${node} $RAC get BIOS.BiosBootSettings.BootSeq|awk -F = '{print $2}'|grep -v BiosBootSettings|awk -F , '{print $1}'`
		else
			bootdev=`pdsh -w ${node} $RAC get bios.PxeDev1Settings.PxeDev1Interface|awk -F = '{print $2}'|grep -v Setup`
		fi
        idrac_dev=`pdsh -w ${node} $RAC get idrac.nic.Selection|awk -F = '{print $2}'|grep -v idrac.`
		idrac_ip=`pdsh -w ${node} $RAC get idrac.IPv4|grep Address|awk -F = '{print $2}'`
        idrac_mac=`pdsh -w ${node} $RAC get idrac.NIC|grep MACAddress|awk -F = '{print $2}'`
        echo -e "${node},${ServiceTag},${Model},${bios_version},${cpld_version},${idrac_fw_version},${MAC},${nic_speed},${ip_addr},${num_cpu},${cpu_model},${cpu_freq},${mem},${ib_guid},${ib_rate},${ib_fw_version},"${HDD_manufacturer// /}","${HDD_serial// /}",${mode},${bootdev},${idrac_dev},${idrac_ip},${idrac_mac}" >> $infofile
}

gatherinfo ${node}
