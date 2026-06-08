#!/bin/bash

NOW=$(date +"%m-%d-%Y")
node_list=/home/hpl/nodelist
log_dir=/home/hpl/bibw
home_dir=/home/hpl

for i in `cat ${node_list}`; do node=$i; bibw_result=`cat ${log_dir}/$node.log|grep 4194304|awk -F ' ' '{print $2}'`; str=$node","$bibw_result; echo $str >> ${home_dir}/bibw_results-${NOW}.csv; done
