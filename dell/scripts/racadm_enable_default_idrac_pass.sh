#!/bin/bash

RAC=/opt/dell/srvadmin/sbin/racadm

# Disable ipv6
$RAC set idrac.ipv6.AutoConfig Disabled
$RAC set idrac.ipv6.Enable Disabled

$RAC set idrac.security.minimumpasswordscore 0
$RAC set iDRAC.Tuning.DefaultCredentialWarning Disabled
