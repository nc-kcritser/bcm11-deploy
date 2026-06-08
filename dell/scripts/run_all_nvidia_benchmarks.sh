#!/bin/bash

if [ -d /opt/ohpc/pub/apps ]; then
	BASEDIR='/opt/ohpc/pub/apps/nvidia/benchmarks'
elif [ -d /cm/shared/apps ]; then
	BASEDIR='/cm/shared/apps/nvidia/benchmarks'
fi

echo ""
echo "Running Nvidia Stream Benchmark"
echo ""
$BASEDIR/run_nvidia_gpu_stream.sh

echo ""
echo "Running Nvidia NCCL Benchmark"
echo ""
$BASEDIR/evaluate_nvidia_gpu_nccl.sh

echo ""
echo "Running Nvidia Linpack Benchmark"
echo ""
$BASEDIR/run_nvidia_gpu_single_hpl.sh
