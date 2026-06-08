#!/bin/bash

RAC=/opt/dell/srvadmin/sbin/racadm

$RAC get bios.memsettings.hbmmode|awk -F = '{print $2}'|grep -v BIOS
