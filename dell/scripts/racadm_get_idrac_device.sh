#!/bin/bash

RAC=/opt/dell/srvadmin/sbin/racadm

$RAC get idrac.nic.selection|grep -v Key|awk -F = '{print $2}'
