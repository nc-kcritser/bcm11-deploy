#!/bin/bash

RAC=/opt/dell/srvadmin/sbin/racadm

idrac_addr=10.10.10.100
idrac_netmask=255.255.255.0
idrac_gateway=10.10.10.1

# Disable ipv6
echo "Disabling ipv6..."
sleep 2
$RAC set idrac.ipv6.AutoConfig Disabled
$RAC set idrac.ipv6.Enable Disabled

# Enable ipmi
$RAC set iDRAC.IPMILan.Enable 1

# Configure ip address
$RAC set iDRAC.IPv4.DHCPEnable 0
$RAC set iDRAC.IPv4.DNSFromDHCP 0
$RAC setniccfg -s $idrac_addr $idrac_netmask $idrac_gateway
