#!/bin/bash

# Create your node list
# Replace "cn" with your compute node prefix.
# for i in `seq -w 001 064`; do echo cn$i >> nodelist; done

# To gather InfiniBand GUIDs (as MACs):
# Replace "cn" with your compute node prefix.
# for i in `seq -w 001 064` ; do cmsh -c "device; use cn$i;get mac" >> infiniband_guids; done

for i in {1..64}
do
x=`sed -n "$i"p nodelist`
y=`sed -n "$i"p infiniband_guids`
cmsh -c "device;use $x;set mac $y;commit"
done
