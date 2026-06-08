#!/bin/bash

if [ $UID -ne 0 ];
then
	echo "$0: Needs to be run as root."
	exit 1
fi

# Make sure any processes owned by the HPL user are cleaned up
pkill -u hpl
swapoff -a
swapon -a

# Disable security features that impact performance. 
echo 0  > /proc/sys/kernel/randomize_va_space

# Disable transparent hugepage 
echo never > /sys/kernel/mm/transparent_hugepage/enabled
echo never > /sys/kernel/mm/transparent_hugepage/defrag
#echo always > /sys/kernel/mm/transparent_hugepage/enabled
#echo always > /sys/kernel/mm/transparent_hugepage/defrag

# Disable numa balancing
echo 0  > /proc/sys/kernel/numa_balancing

# Setup power settings
cpupower -c 0-127 idle-set -d cc6 > /dev/null 2>&1
cpupower -c 0-127 idle-set -d 2  > /dev/null 2>&1

echo 0 > /proc/sys/kernel/yama/ptrace_scope

echo 0  > /proc/sys/kernel/yama/ptrace_scope
echo -1  > /proc/sys/kernel/perf_event_paranoid
echo 3  > /proc/sys/vm/drop_caches
echo 1  > /proc/sys/vm/compact_memory
echo 0  > /proc/sys/vm/nr_hugepages

# Stop and disable tuned
systemctl stop tuned
systemctl disable tuned

# Make the libnuma symlink required by the AMD HPL
if [ ! -e "/usr/lib64/libnuma.so" ];
then
	ln -s /usr/lib64/libnuma.so.1.0.0 /usr/lib64/libnuma.so
fi


