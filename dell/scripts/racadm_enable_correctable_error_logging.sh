#!/bin/bash

RAC="/opt/dell/srvadmin/sbin/racadm --nocertwarn"

$RAC set BIOS.MemSettings.CECriticalSEL Enabled
$RAC jobqueue create BIOS.Setup.1-1 -r pwrcycle -s TIME_NOW
