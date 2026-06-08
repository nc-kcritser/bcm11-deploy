#!/bin/bash

RAC=/opt/dell/srvadmin/sbin/racadm

$RAC getsysinfo | grep RollupStatus
