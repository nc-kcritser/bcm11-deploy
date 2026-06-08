#!/bin/bash

ib_card=`lspci|grep -i Mellanox|grep -v Ethernet`

if [ -z "${ib_card}" ];then
        echo "No InfiniBand Card installed!"
        exit 1
fi

controller_id=`lspci | grep Mellanox|awk -F : '{print $1}'|head -1`

pcie_value=`printf "%d\n" 0x${controller_id}`

racadm set bios.integrateddevices.PciePreferredIoBusVal ${pcie_value}
racadm set bios.integrateddevices.PcieEnhancedPreferredIo Enabled
racadm jobqueue create BIOS.Setup.1-1 -r pwrcycle -s TIME_NOW
