#!/bin/bash

RAC=/opt/dell/srvadmin/sbin/racadm

# if cabling is 1GB
$RAC set iDRAC.NIC.Selection LOM1

# if cabling is 10GB or 25GB
#$RAC set iDRAC.NIC.Selection LOM3

# if cabling is dedicated iDRAC port
#$RAC set iDRAC.NIC.Selection Dedicated
