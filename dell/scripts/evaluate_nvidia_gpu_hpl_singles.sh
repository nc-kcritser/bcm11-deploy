#!/bin/bash

# This is the result line, this may change in the future.
TEST_RESULT="WC0"

# Variables
NOW=$(date +"%m-%d-%Y")
EVALFILE="gpu_hpl_single_results-${NOW}.csv"
HOME_DIR=/home/hpl
GREEN_CHECK="\033[32m\u2714\033[0m"

if [ -d /opt/ohpc/pub/apps/nvidia ]; then
	LOG_DIR='/opt/ohpc/pub/apps/nvidia/benchmarks/logs/hpl'
	NODE_LIST=/opt/ohpc/pub/apps/nvidia/benchmarks/nodelist
	echo -e "$GREEN_CHECK Detected OpenHPC Environment"
elif [ -d /cm/shared/apps/nvidia ]; then
	LOG_DIR='/cm/shared/apps/nvidia/benchmarks/logs/hpl'
	NODE_LIST=/cm/shared/apps/nvidia/benchmarks/nodelist
	echo -e "$GREEN_CHECK Detected Bright/BCM Environment"
fi

for i in $(cat ${NODE_LIST}); do
    grep -w ${LOG_DIR}/$i.log -e "$TEST_RESULT" | awk -v node="$i" '{s+=$7}END{printf "%s,%d\n", node, (NR ? s : "NaN")}' >> ${HOME_DIR}/${EVALFILE}
done

echo -e "$GREEN_CHECK Results have been placed in $HOME_DIR/$EVALFILE"
