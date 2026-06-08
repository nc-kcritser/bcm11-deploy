#!/bin/bash
# Run_NVidia_GPU_Single.sh
# Version 1.5 - Updated 5-29-2025
# Author: Ken Critser

# Script Info
# Can be run as root or hpl

if [ -d /opt/ohpc/pub/apps ]; then
        LOGDIR='/my-dat-files/hpl/logs/'
	BASEDIR='/opt/ohpc/pub/apps/nvidia/benchmarks'
	benchmark_file=`ls -tr $BASEDIR|grep sif|tail -1`
        CONT="/opt/ohpc/pub/apps/nvidia/benchmarks/$benchmark_file"
        MOUNT="/opt/ohpc/pub/apps/nvidia/benchmarks/:/my-dat-files"
elif [ -d /cm/shared/apps ]; then
        LOGDIR='/my-dat-files/hpl/logs/'
	BASEDIR='/cm/shared/apps/nvidia/benchmarks'
	benchmark_file=`ls -tr $BASEDIR|grep sif|tail -1`
        CONT="/cm/shared/apps/nvidia/benchmarks/$benchmark_file"
        MOUNT="/cm/shared/apps/nvidia/benchmarks/:/my-dat-files"
fi

# Get GPU model and count the number of GPUs in one call
GPU_INFO=$(nvidia-smi --query-gpu=name --format=csv,noheader)
GPU_MODEL=$(echo "$GPU_INFO" | head -n 1 | awk '{print $2}')
GPU_COUNT=$(echo "$GPU_INFO" | wc -l)
GPU_MEM=`nvidia-smi --query-gpu=memory.total --format=csv,noheader|head -1|sed 's/[^[:digit:]]\+//g'`

# Display the detected GPU model and count
echo "Detected GPU model: $GPU_MODEL"
echo "Number of GPUs: $GPU_COUNT"

# Determine the DAT file based on the number of GPUs and GPU model
case "$GPU_COUNT-$GPU_MODEL" in
  1-A30)
    DATFILE="/my-dat-files/sampledat/HPL-A30-1GPU.dat"
    echo "Selected DAT file for 1 A30 GPU"
    ;;
  2-A30)
    DATFILE="/my-dat-files/sampledat/HPL-A30-2GPUs.dat"
    echo "Selected DAT file for 2 A30 GPUs"
    ;;
  4-A30)
    DATFILE="/my-dat-files/sampledat/HPL-A30-4GPUs.dat"
    echo "Selected DAT file for 4 A30 GPUs"
    ;;
  1-L40S)
    DATFILE="/my-dat-files/sampledat/HPL-L40S-1GPU.dat"
    echo "Selected DAT file for 1 L40S GPU"
    ;;
  2-L40S)
    DATFILE="/my-dat-files/sampledat/HPL-L40S-2GPUs.dat"
    echo "Selected DAT file for 2 L40S GPUs"
    ;;
  4-L40S)
    DATFILE="/my-dat-files/sampledat/HPL-L40S-4GPUs.dat"
    echo "Selected DAT file for 4 L40S GPUs"
    ;;
  2-H100)
    DATFILE="/workspace/hpl-linux-x86_64/sample-dat/HPL-GH-2GPUs.dat"
    echo "Selected DAT file for 2 H100 GPUs"
    ;;
  4-H100)
    DATFILE="/workspace/hpl-linux-x86_64/sample-dat/HPL-GH-4GPUs.dat"
    echo "Selected DAT file for 4 H100 GPUs"
    ;;
  8-H100)
    DATFILE="/workspace/hpl-linux-x86_64/sample-dat/HPL-GH-8GPUs.dat"
    echo "Selected DAT file for 8 H100 GPUs"
    ;;
  2-H200)
    DATFILE="/workspace/hpl-linux-x86_64/sample-dat/HPL-H200-2GPUs.dat"
    echo "Selected DAT file for 2 H200 GPUs"
    ;;
  4-H200)
    DATFILE="/workspace/hpl-linux-x86_64/sample-dat/HPL-H200-4GPUs.dat"
    echo "Selected DAT file for 4 H200 GPUs"
    ;;
  8-H200)
    DATFILE="/workspace/hpl-linux-x86_64/sample-dat/HPL-H200-8GPUs.dat"
    echo "Selected DAT file for 8 H200 GPUs"
    ;;
  *)
    echo "Unsupported configuration: $GPU_COUNT GPUs with $GPU_MODEL"
    exit 1
    ;;
esac

export LOGDIR
export BASEDIR
export DATFILE
export GPU_MODEL
export GPU_COUNT

# Check for previous run, if found archive it
if [ -f "${LOGDIR}/$HOSTNAME.log" ];then
        mkdir -p ${LOGDIR}/archive
        mv ${LOGDIR}/$HOSTNAME.log ${LOGDIR}/archive/$HOSTNAME.`date '+%F_%H%M'`.log
fi

export TEST_LOOPS=10
export WARMUP_END_PROG=5

singularity run --nv -B "${MOUNT}" "${CONT}" /my-dat-files/nvidia_single.sh
