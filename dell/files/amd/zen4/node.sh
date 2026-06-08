#!/bin/bash

export OMP_NUM_THREADS=$(lscpu | awk '/CPU\(s)\:/{print $2}' | grep -v node)
export OMP_PROC_BIND=spread 
export OMP_PLACES=cores


if [ ! -d "$HOME/amd-zen-stream-2024_10_08/logs" ];then
	mkdir -p $HOME/amd-zen-stream-2024_10_08/logs
fi

mkdir -p $HOME/amd-zen-stream-2024_10_08/logs/$HOSTNAME
cd $HOME/amd-zen-stream-2024_10_08/logs/$HOSTNAME

# If log exists, move it to a dated copy for historical record.
if [ -f stream.log ];then
	mv stream.log stream.`date '+%F_%H%M'`.log
fi

$HOME/amd-zen-stream-2024_10_08/amd_zen_stream > stream.log 2> stream.err

if [ $? -eq 0 ];then
	grep ^Triad stream.log | awk '{print $2}'
else
	echo "FAIL"
fi
