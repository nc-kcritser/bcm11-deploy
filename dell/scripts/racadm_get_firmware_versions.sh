#!/bin/bash

RAC=/opt/dell/srvadmin/sbin/racadm

IDRACVER=$($RAC get iDRAC.Info|grep Version|grep -v CPLD|grep -v IPMI|grep -v Rollback|awk -F = '{print $2}')
CPLDVER=$($RAC get BIOS.sysinformation.SystemCpldVersion|awk -F = '{print $2}'|grep -v BIOS|head -1)
BIOSVER=$($RAC getsysinfo|grep  "System BIOS Version"|awk -F = '{print $2}'|sed "s/^[ \t]*//")

echo "IDRAC: $IDRACVER"
echo "CPLD : $CPLDVER"
echo "BIOS : $BIOSVER"
