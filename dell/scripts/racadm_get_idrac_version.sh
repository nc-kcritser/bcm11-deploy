#!/bin/bash

RAC=/opt/dell/srvadmin/sbin/racadm

$RAC get iDRAC.Info|grep Version|grep -v CPLD|grep -v IPMI|grep -v Rollback|awk -F = '{print $2}'
