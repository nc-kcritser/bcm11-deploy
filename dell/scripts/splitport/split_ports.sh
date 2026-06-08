#!/bin/sh
guid=$1

lid=`ibswitches | grep "$guid" | awk '{print $((NF-2))}'`
echo "y" | python ./swportsplitv2.py enable_split -d lid-$lid -s 1 -e 13
echo "y" | python ./swportsplitv2.py enable_split -d lid-$lid -s 28 -e 40 --reboot

