#!/bin/bash
# This script created by the Dell|EMC HPC delivery team.

RAC=/opt/dell/srvadmin/sbin/racadm

# Configure iDRAC ip address
idrac_password=calvin
myname=`hostname -s`
idrac_addr=`nslookup $myname.idrac.cluster|grep Address|grep -v '#'|awk -F ' ' '{print $2}'`
idrac_netmask=255.255.252.0
idrac_gateway=172.16.4.1

# Allow for any password to be set
echo "Disabling default credential warning..."
sleep 2
$RAC set iDRAC.tuning.DefaultCredentialWarning 0
echo "Enabling use of any password..."
sleep 2
$RAC set idrac.security.minimumpasswordscore 0

# Disable ipv6
echo "Disabling ipv6..."
sleep 2
$RAC set idrac.ipv6.AutoConfig Disabled
$RAC set idrac.ipv6.Enable Disabled

# Apply the settings we've gathered:
echo "Configuring iDRAC ip address..."
sleep 2
$RAC set iDRAC.Users.2.Password $idrac_password
$RAC set iDRAC.IPMILan.Enable 1
$RAC set iDRAC.Nic.Enable 1
$RAC set iDRAC.IPv4.Address $idrac_addr
$RAC set iDRAC.IPv4.Netmask $idrac_netmask
$RAC set iDRAC.IPv4.Gateway $idrac_gateway
$RAC set iDRAC.IPv4.DHCPEnable 0
$RAC set iDRAC.IPv4.DNSFromDHCP 0
$RAC set iDRAC.Nic.DNSDomainFromDHCP 0
$RAC set iDRAC.Nic.DNSRegister 0
#$RAC set iDRAC.Nic.DNSDomainName MYDOMAIN
$RAC set iDRAC.NIC.DNSRacName iDRAC-"$myname"

# Configure DNS Resolution:
#echo "Configuring DNS Resolution..."
#sleep 2
#$RAC set iDRAC.IPv4.DNS1 8.8.8.8
#$RAC set iDRAC.IPv4.DNS2 8.8.4.4

# Configure NTP:
# echo "Configuring NTP..."
# sleep 2
#$RAC set idrac.NTPConfigGroup.ntp1 time.google.com
#$RAC set idrac.NTPConfigGroup.NTPEnable Enabled
#$RAC set idrac.NTPConfigGroup.NTPMaxDist 16
#$RAC set idrac.time.timezone CST6CDT

# Configure the shared / dedicated state ( 1 = Dedicated / 2 = Shared LOM1):
echo "Configuring iDRAC LOM..."
sleep 2
$RAC set iDRAC.NIC.Selection LOM1

# Configure VLAN tagging
# echo "Configuring VLAN Tagging..."
# sleep 2
#$RAC set idrac.nic.VLanEnable Enabled
#$RAC set idrac.nic.VLanID 4

echo "Resetting iDRAC..."
$RAC racreset soft
