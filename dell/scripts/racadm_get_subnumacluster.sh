#!/bin/bash

RAC=/opt/dell/srvadmin/sbin/racadm

$RAC get bios.procsettings.subnumacluster|awk -F = '{print$2}'|grep -v BIOS
