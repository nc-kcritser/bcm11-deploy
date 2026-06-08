#!/bin/bash

NOW=$(date +"%m-%d-%Y")
node_list=/home/hpl/nodelist
log_dir=/home/hpl/stream/logs
home_dir=/home/hpl

for i in `cat ${node_list}`; do node=$i; stream_result=`cat ${log_dir}/$node/stream.log|grep Triad|awk -F ' ' '{print $2}'`; str=$node","$stream_result; echo $str >> ${home_dir}/stream_results-${NOW}.csv; done
