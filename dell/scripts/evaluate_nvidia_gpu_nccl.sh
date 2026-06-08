#!/bin/bash

# Formatting Values
GREEN_CHECK="\033[32m\u2714\033[0m"

if [ -d /opt/ohpc/pub/apps/nvidia ]; then
	        LOG_DIR='/opt/ohpc/pub/apps/nvidia/benchmarks/nccl/logs'
		NODE_LIST=/opt/ohpc/pub/apps/nvidia/benchmarks/nodelist
		echo -e "$GREEN_CHECK Detected OpenHPC Environment"
elif [ -d /cm/shared/apps/nvidia ]; then
	LOG_DIR='/cm/shared/apps/nvidia/benchmarks/nccl/logs'
	NODE_LIST=/cm/shared/apps/nvidia/benchmarks/nodelist
	echo -e "$GREEN_CHECK Detected Bright/BCM Environment"
fi

NOW=$(date +"%m-%d-%Y")
HOME_DIR=/root
OUTPUT_FILE="${HOME_DIR}/nvidia_gpu_nccl_results-${NOW}.csv"

for i in `cat ${NODE_LIST}`; do node=$i; nccl_result=`cat ${LOG_DIR}/$node.log|grep "Avg bus bandwidth"|awk -F : '{print $2}'|sed 's/^[[:space:]]*//;s/[[:space:]]*$//'`; str=$node","$nccl_result; echo $str >> $OUTPUT_FILE; done

echo -e "$GREEN_CHECK Output Results are located in $OUTPUT_FILE"
