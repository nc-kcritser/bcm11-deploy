#!/bin/bash

echo "This will check for the presence of devices configured with ip addresses within the range you enter."
echo ""

read -e -p "Enter network base: " -i "172.16.0" base_net

read -e -p "Enter first address to check: " -i "1" net_start

read -e -p "Enter last address to check: " -i "255" net_end


prefix=$base_net && for i in `seq $net_start $net_end`; do ping -c 1 $prefix.$i &> /dev/null && echo "Answer from: $prefix.$i" ; done
