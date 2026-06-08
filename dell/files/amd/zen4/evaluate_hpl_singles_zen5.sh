#!/bin/bash

NOW=$(date +"%m-%d-%Y")
node_list=/home/hpl/nodelist
log_dir=/home/hpl/single/logs
home_dir=/home/hpl

for i in `cat ${node_list}`; do grep -w ${log_dir}/$i.log -e 'WR[^ ][^ ][^ ][^ ][^ ][^ ][^ ][^ ][^ ]' | awk -v node="$i" '{s+=$8}END{print node","(NR?s/NR:"NaN")}'>> ${home_dir}/hpl_single_results-${NOW}.csv; done
