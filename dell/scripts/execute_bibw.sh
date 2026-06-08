#!/bin/bash

# Script is designed for HPL ... 
if [ "$EUID" -eq 0 ]; then
    echo "⚠️ WARNING: This script should not be run as root. Please run as the hpl user."
    exit 1
fi

default_basenode=$(hostname -s)
default_nodelist="/home/hpl/nodelist"
cpu_vendor=`cat /proc/cpuinfo|grep vendor_id|head -1|awk -F : '{print $2}'|sed 's/^[ \t]*//'`


LOGDIR=/home/hpl/bibw/logs/
mkdir -p $LOGDIR 

# Prompt for base node name with default value
read -p "Enter base node name [${default_basenode}]: " basenode
basenode=${basenode:-$default_basenode}

# Prompt for node list with default value
read -p "Enter your node list [${default_nodelist}]: " nodelist
nodelist=${nodelist:-$default_nodelist}

# Unload CPU Vendor Specific Modules (OneAPI)... Placeholder for future AMD 
if [ "$cpu_vendor" == "GenuineIntel" ];then
	echo "$cpu_vendor Processor detected."
        echo "💡INFO - Unloading OneAPI Modules...."
	module unload intel/mpi/latest
	module unload intel/mkl/latest
	module unload intel/compiler-rt/latest
	module unload intel/tbb/latest
elif [ "$cpu_vendor" == "AuthenticAMD" ];then
	echo "$cpu_vendor Processor detected."
else
	echo "CPU architecture not supported!"
	exit 1
fi

for node in $(cat "$nodelist"); do
    # Print the testing message
    echo "💡 INFO: Testing $basenode <-----> $node"

    # Check if $node and $basenode are the same
    if [ "$node" == "$basenode" ]; then
        echo "⚠️ WARNING: $node and $basenode are the same node. You can not perform a bibw benchmark with this combination. Skipping mpirun command."
        continue
    fi
    
    mpirun -np 2 -N 1 -host $basenode,$node $HPCX_DIR/ompi/tests/osu-micro-benchmarks/osu_bibw | tee $LOGDIR/"$node".log
done
