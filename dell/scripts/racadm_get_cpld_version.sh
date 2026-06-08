#!/bin/bash

RAC=/opt/dell/srvadmin/sbin/racadm

$RAC get BIOS.sysinformation.SystemCpldVersion|awk -F = '{print $2}'|grep -v BIOS|head -1
