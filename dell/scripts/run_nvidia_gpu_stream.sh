#!/bin/bash
# Script Name: run_gpu_nvidia_stream.sh
# Author: Ken Critser

# Description: Runs the NVidia Stream memory test via Singularity
# Prereqs - NVidia Drivers and Toolkit, Singularity, HPC-Benchmarks Container\

# Date: 05-29-2025
# Version: 1.2
# Notes - This is intended to be ran as root, and can be run via pdsh.

# Set Variable locations based on the cluster manager
if [ -d /opt/ohpc/pub/apps/nvidia ]; then
        LOGDIR='/opt/ohpc/pub/apps/nvidia/benchmarks/stream/logs'
	BASEDIR='/opt/ohpc/pub/apps/nvidia/benchmarks'
	benchmark_file=`ls -tr $BASEDIR|grep sif|tail -1`
	CONT="/opt/ohpc/pub/apps/nvidia/benchmarks/$benchmark_file"
elif [ -d /cm/shared/apps/nvidia ]; then
        LOGDIR='/cm/shared/apps/nvidia/benchmarks/stream/logs'
	BASEDIR='/cm/shared/apps/nvidia/benchmarks'
	benchmark_file=`ls -tr $BASEDIR|grep sif|tail -1`
	CONT="/cm/shared/apps/nvidia/benchmarks/$benchmark_file"
fi

# Set # of GPU - based on count seen by nvidia-smi
GPUCOUNT=$(nvidia-smi --query-gpu=name --format=csv,noheader | wc -l)

echo "******  Starting NVIDIA Stream Test for Multiple GPUs **************** "
if ls ${LOGDIR}/$HOSTNAME-gpu*.log 1> /dev/null 2>&1; then
    mkdir -p ${LOGDIR}/archive
    # move each gpu log
    for file in ${LOGDIR}/$HOSTNAME-gpu*.log; do
        # echo "*** Archiving previous run attempt - $file"
        mv "$file" "${LOGDIR}/archive/$(basename "$file" .log).$(date '+%F_%H%M').log"
    done
fi

# Show information
echo "INFO: Detected $GPUCOUNT NVidia GPUs"

# Initialize the GPU_NUM variable
GPU_NUM=0

# Iterate from 0 to GPUCOUNT-1 (NVIDIA GPU Numbering starts at 0)
while [ $GPU_NUM -lt $GPUCOUNT ]; do
    echo "UPDATE: $HOSTNAME - Processing GPU $GPU_NUM"
    singularity exec --nv "${CONT}" /workspace/stream-gpu-test.sh --d ${GPU_NUM} --t T | tee ${LOGDIR}/$HOSTNAME-gpu${GPU_NUM}.log
    GPU_NUM=$((GPU_NUM + 1))
done

echo "INFO: NVIDIA Stream tests have been completed for $HOSTNAME"
