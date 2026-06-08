#!/bin/bash

echo -n "Enter node name to capture and press [ENTER]: "
read NODE

ssh $NODE /opt/dell/toolkit/bin/syscfg -o /cm/shared/apps/dell/gold_bios_setting.txt
