#!/bin/bash

NOW=$(date +"%m-%d-%Y")
work_dir=/home/hpl/pairs
home_dir=/home/hpl

cd ${work_dir}

for i in `ls -d */|grep -v logs`; do grep -w $i/stdout.txt -e 'WR[^ ][^ ][^ ][^ ][^ ][^ ][^ ]' | awk -v node="$i" '{s+=$7}END{print node","(NR?s/NR:"NaN")}'>> ${home_dir}/hpl_pair_results-${NOW}.csv; done
