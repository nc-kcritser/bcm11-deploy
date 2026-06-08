#!/bin/bash

RAC=/opt/dell/srvadmin/sbin/racadm

$RAC set BIOS.ProcSettings.CcdCores All
$RAC set BIOS.ProcSettings.ProcCcds=All
$RAC set BIOS.ProcSettings.ProcX2Apic=Enabled

echo "Restarting to apply settings..."

sleep 3

$RAC jobqueue create BIOS.Setup.1-1 -r pwrcycle -s TIME_NOW
