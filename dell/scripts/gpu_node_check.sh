#!/bin/bash

# Gather CPU info
intelcpu () {
        # This routine to collect info for Intel CPUs
        cpu_model=`cat /proc/cpuinfo|grep "model name"|head -1|awk -F ' ' '{print $7}'`
        cpu_freq=`cat /proc/cpuinfo|grep "model name"|head -1|awk -F ' ' '{print $10}'`
}

amdcpu () {
        # This routine to collect info for AMD CPUs
        cpu_model=`cat /proc/cpuinfo |grep AMD|tail -1|awk -F : '{print $2}'|awk -F " " '{print $3}'`
        cpu_freq=`cat /proc/cpuinfo|grep MHz|tail -1|awk -F : '{print $2}'|awk -F " " '{print $1}'`
}

cpu_vendor=`cat /proc/cpuinfo|grep AuthenticAMD|tail -1|awk -F : '{print $2}'|sed -e 's/^[ \t]*//'`
num_cpu=`cat /proc/cpuinfo|grep processor|wc -l`

if [ "$cpu_vendor" == "AuthenticAMD" ];then
	cpu_manufacturer=AMD
        amdcpu
    else
	cpu_manufacturer=Intel
        intelcpu
fi

# Gather mem info
free_mem=`free -m|grep Mem|awk -F ' ' '{print $2}'`
free_mem_gb=`free -g|grep Mem|awk -F ' ' '{print $2}'`

# Gather GPU info with Nvidia SMI
num_gpu=`nvidia-smi --query-gpu=gpu_name --format=csv|grep -v name|wc -l`
gpu_model=`nvidia-smi --query-gpu=gpu_name --format=csv|grep -v name|head -1|awk -F ' ' '{print $2}'`
gpu_mem=`nvidia-smi --query-gpu=memory.total --format=csv|grep -v memory|head -1|awk -F ' ' '{print $1}'`
gpu_mem_gb=$(expr ${gpu_mem} / 1024)
total_gpu_mem=$(expr $num_gpu \* $gpu_mem)
total_gpu_mem=$(expr $num_gpu \* $gpu_mem_gb)
total_gpu_mem_gb=$(expr $total_gpu_mem / 1024)

# Report summary
echo "System has ${num_gpu} Nvidia ${gpu_model} GPUs with ${gpu_mem_gb}GB of memory each, totalling ${total_gpu_mem}GB"
echo "System has ${num_cpu} ${cpu_manufacturer} ${cpu_model} processors running at ${cpu_freq} GHz"
echo "System has ${free_mem_gb}GB of system memory installed"

if [ "$total_gpu_mem" -ge "$free_mem_gb" ]; then
        echo "WARNING!!!  GPU Memory exceeds system memory.  This will cause performance issues!"
fi

memtotal=`cat /proc/meminfo|grep MemTotal|awk -F : '{print $2}'|sed 's/^[ \t]*//'|sed "s/[^0-9.]*//g"`
memtotalgb=$(expr $memtotal / 1024 / 1024 )