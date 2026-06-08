#!/bin/bash

node_list=/home/hpl/nodelist
log_dir=/home/hpl/stream
my_log_file=`hostname -s`.log
LOG=${log_dir}/${my_log_file}
home_dir=/home/hpl

if [ ! -d /home/hpl/stream ]; then
  mkdir -p /home/hpl/stream
  chown -R hpl:dell /home/hpl/stream
fi

if [ -f "$LOG" ];then
        mkdir -p ${log_dir}/archive
	chown -R hpl:dell ${log_dir}/archive
        mv $LOG ${log_dir}/archive/`hostname -s`.stream.`date '+%F_%H%M'`.log
fi

su - hpl -c "~/bin/stream |tee ${LOG}"
