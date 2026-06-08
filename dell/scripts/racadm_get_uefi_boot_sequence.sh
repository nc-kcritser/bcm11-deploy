#!/bin/bash

RAC=/opt/dell/srvadmin/sbin/racadm

$RAC get bios.bootsettings.UefiBootSeq|grep -v BIOS.Setup.1|awk -F = '{print $2}'
