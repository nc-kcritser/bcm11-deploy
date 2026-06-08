#!/bin/bash

# This is a script to update ip addresses on nodes in a Bright cluster.
#
# Please note that this script is not smart.  It does not know subnets.
# If the nodes you're going to edit span multiple segments of a network,
# you'll have to run it more than once.
# For example, the first run should stop at 172.16.0.254
# The next run should start at 172.16.1.1

# Gather node info.
read -e -p "Enter node base name: " -i "node" base_name

read -e -p "Enter first node number: " -i "001" start_num

read -e -p "Enter last node number: " -i "128" last_num

nodelist=~/nodes

# Clear any existing nodelist
rm -f $nodelist

# Create the nodelist
for i in `seq -w $start_num $last_num`; do echo $base_name$i >> $nodelist; done

# Gather network info.
read -e -p "Enter provisioning network base: " -i "172.16.0" prov_net

read -e -p "Enter iDRAC network base: " -i "172.16.2" drac_net

read -e -p "Enter InfiniBand network base: " -i "172.16.4" ib_net

read -e -p "Enter first ip address to use: " -i "51" ip


# Intarface definition:
prov_iface=bootif
drac_iface=drac0
ib_iface=ib0


test_run () {
# Validate that everything looks right...
cat $nodelist | while read node; do
	echo cmsh -c "device;use $node;interfaces;use $prov_iface;set ip $prov_net.$ip;commit"
	echo cmsh -c "device;use $node;interfaces;use $drac_iface;set ip $drac_net.$ip;commit"
	echo cmsh -c "device;use $node;interfaces;use $ib_iface;set ip $ib_net.$ip;commit"
	ip=`expr $ip + 1`
done
}

do_it () {
# Here's where the work happens:
cat $nodelist | while read node; do
	cmsh -c "device;use $node;interfaces;use $prov_iface;set ip $prov_net.$ip;commit"
	cmsh -c "device;use $node;interfaces;use $drac_iface;set ip $drac_net.$ip;commit"
	cmsh -c "device;use $node;interfaces;use $ib_iface;set ip $ib_net.$ip;commit"
	ip=`expr $ip + 1`
done
}

test_run
echo ""
echo ""
read -e -p "Does the output look correct y/n? " -i "y" correct

if [ "$correct" == "y" ]; then
	do_it
fi

rm -f $nodelist
