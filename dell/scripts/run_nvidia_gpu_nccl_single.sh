#!/bin/bash

## Execute on each node using pdsh as root.
##
## Execute NCCL tests using nvidia hpc-benchmarks container.
##
## Requirements:
## Nodes booted to softwareimage suitable for hpc-benchmarks container - Nvidia GPU driver, nvlsm, singularity, cuda toolkit, nvidia-farbicmanager
## .sif archive of container image located on local or shared storage.
## Shared storage to export files.
##
## contact: bradley.richardson@dell.com
##
## modified by: aaron.carr@dell.com
##

if [ -d /opt/ohpc/pub/apps ]; then
	LOGDIR='/opt/ohpc/pub/apps/nvidia/benchmarks/nccl/logs/'
	BASEDIR='/opt/ohpc/pub/apps/nvidia/benchmarks'
	benchmark_file=`ls -tr $BASEDIR|grep sif|tail -1`
	CONT="/opt/ohpc/pub/apps/nvidia/benchmarks/$benchmark_file"
	MOUNT="/opt/ohpc/pub/apps/nvidia/benchmarks/:/my-dat-files"
elif [ -d /cm/shared/apps ]; then
	LOGDIR='/cm/shared/apps/nvidia/benchmarks/nccl/logs'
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

set -e

CONTAINER_EXEC="/usr/local/bin/all_reduce_perf"
CONTAINER_ARGS="-b 8 -e 8G -f 2 -g $GPU_COUNT"

HOSTNAME_SHORT=$(hostname -s)
HOST_LOG=${LOGDIR}/${HOSTNAME_SHORT}.log
ARCHIVE_DIR="${LOGDIR}/archive"


# Create log, archive, and running directories if they don't exist.
echo "Setting up log directories."
mkdir -p "$LOGDIR"
mkdir -p "$ARCHIVE_DIR"


# Find and move previous log files for this node to the archive.
echo "Checking for previous logs from node ${HOSTNAME_SHORT}."
shopt -s nullglob
for old_log in "${LOGDIR}/${HOSTNAME_SHORT}"*.log; do
  if [ -f "$old_log" ]; then
    timestamp=$(date +%Y_%m_%d_%H%M)
    base_name=$(basename "$old_log" .log)
    new_name="${ARCHIVE_DIR}/${base_name}_${timestamp}.log"
    echo "Archiving ${old_log} as ${new_name}"
    mv "$old_log" "$new_name"
  fi
done
shopt -u nullglob

echo ""
echo "Running NCCL benchmark against $GPU_COUNT $GPU_MODEL GPUs."
echo ""

singularity run \
    --nv \
    "$CONT" \
    "$CONTAINER_EXEC" $CONTAINER_ARGS \
    2>&1 | tee "${HOST_LOG}"

echo "Test finished. Log saved to: ${HOST_LOG}"

exit 0
