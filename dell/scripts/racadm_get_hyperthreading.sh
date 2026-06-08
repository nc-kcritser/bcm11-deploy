#!/bin/bash

RAC=/opt/dell/srvadmin/sbin/racadm

$RAC get BIOS.ProcSettings.LogicalProc|grep -v Key|awk -F = '{print $2}'
