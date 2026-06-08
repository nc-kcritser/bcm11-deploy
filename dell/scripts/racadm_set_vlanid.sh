#!/bin/bash

RAC=/opt/dell/srvadmin/sbin/racadm

$RAC set idrac.nic.VLanEnable Enabled
$RAC set idrac.nic.VLanID 101
