#!/bin/bash

RAC=/opt/dell/srvadmin/sbin/racadm

# Declare functions

enable_f1_stop () {
	$RAC set bios.MiscSettings.ErrPrompt Enabled
	$RAC jobqueue create BIOS.Setup.1-1 -r pwrcycle -s TIME_NOW
}

disable_f1_stop () {
	$RAC set bios.MiscSettings.ErrPrompt Disabled
	$RAC jobqueue create BIOS.Setup.1-1 -r pwrcycle -s TIME_NOW
}

# Determine action based on script argument

if [ "$1" == enable ];then
	enable_f1_stop
elif [ "$1" == disable ];then
	disable_f1_stop
else
	echo "You must use either "enable" or "disable" as an argument to the script"
fi
