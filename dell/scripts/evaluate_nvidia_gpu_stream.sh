#!/bin/bash

# Script Name: evaluate_nvidia_gpu_stream.sh
# Description: This script extracts the number next to "Triad:" from GPU log files and creates a summary line for each hostname.
# Date: 2025-01-29
# Version: 1.0
# Notes: Ensure the log files are named in the format $hostname-gpu#

# This script uses a nodelist found in the nvidia/benchmarks folder to know which variables to use.  This assume using the accompanying script run_nvidia_gpu_stream.sh which would put files with the proper naming.
# This script will accommodate based on the largest gpu, so if you have a node with 8 gpus, the output will have 9 fields (hostname + 8 triads (1 per GPU). 

# Formatting Values
GREEN_CHECK="\033[32m\u2714\033[0m"

# Initialize Variables by cluster manager
HOME_DIR=/root
NOW=$(date +"%m-%d-%Y")
if [ -d /opt/ohpc/pub/apps/nvidia ]; then
	LOG_DIR='/opt/ohpc/pub/apps/nvidia/benchmarks/stream/logs'
	NODE_LIST=/opt/ohpc/pub/apps/nvidia/benchmarks/nodelist
	echo -e "$GREEN_CHECK Detected OpenHPC Environment"
elif [ -d /cm/shared/apps/nvidia ]; then
	LOG_DIR='/cm/shared/apps/nvidia/benchmarks/stream/logs'
	NODE_LIST=/cm/shared/apps/nvidia/benchmarks/nodelist
	echo -e "$GREEN_CHECK Detected Bright/BCM Environment"
fi

# Determine the maximum GPU count
max_gpu_num=0
for node in $(cat "$NODE_LIST"); do
    current_max=$(ls ${LOG_DIR}/${node}-gpu*.log 2>/dev/null | awk -F'-gpu' '{print $2}' | awk -F'.log' '{print $1}' | sort -n | tail -1)
    if [ "$current_max" -gt "$max_gpu_num" ]; then
        max_gpu_num=$current_max
    fi
done
echo -e "$GREEN_CHECK Node List Check - Largest GPU Number found is $max_gpu_num, (meaning really $((max_gpu_num+1)) GPUs)."

# Build the header dynamically
header="Node"
for gpu_num in $(seq 0 $max_gpu_num); do
	header="$header, GPU$gpu_num-Triad"
done

# Output file for the summary
OUTPUT_FILE="${HOME_DIR}/nvidia_gpu_stream_results-${NOW}.csv"
echo "$header" > $OUTPUT_FILE

for nodename in $(cat "$NODE_LIST"); do
    # Initialize the summary line with the hostname
    summary_line="$nodename"

    # Iterate over each GPU log file for the hostname
    for gpu_num in $(seq 0 $max_gpu_num); do
        file="${LOG_DIR}/${nodename}-gpu${gpu_num}.log"
        if [ -f "$file" ]; then
            triad_value=$(grep "Triad:" "$file" | awk '{print $2}')
            summary_line="$summary_line, $triad_value"
        else
            summary_line="$summary_line, N/A"
        fi
    done

    # Append the summary line to the summary file
    echo "$summary_line" >> "$OUTPUT_FILE"
done

echo -e "$GREEN_CHECK Output Results are located in $OUTPUT_FILE"
