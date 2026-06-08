#!/bin/bash

RAC=/opt/dell/srvadmin/sbin/racadm

$RAC getsysinfo|grep  "System BIOS Version"|awk -F = '{print $2}'|sed "s/^[ \t]*//"
