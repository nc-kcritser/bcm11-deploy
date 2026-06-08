#!/bin/bash

RAC=/opt/dell/srvadmin/sbin/racadm

$RAC jobqueue delete -i JID_CLEARALL_FORCE

sleep 120

$RAC racreset -f
