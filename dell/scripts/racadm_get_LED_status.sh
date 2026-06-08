#!/bin/bash

RAC=/opt/dell/srvadmin/sbin/racadm

$RAC getsysinfo | grep RollupStatus|awk -F = '{print $2}'|sed "s/^[ \t]*//"
