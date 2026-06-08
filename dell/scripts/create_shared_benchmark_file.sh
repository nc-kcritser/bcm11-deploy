#!/bin/bash

benchmark_container=hpc-benchmarks:25.04
benchmark_version=`echo $benchmark_container|awk -F : '{print $2}'`

if [ -d /opt/ohpc/pub/apps ]; then
        BASEDIR='/opt/ohpc/pub/apps/nvidia/benchmarks'

elif [ -d /cm/shared/apps ]; then
	BASEDIR='/cm/shared/apps/nvidia/benchmarks'
fi

singularity pull ${BASEDIR}/hpc-benchmarks-${benchmark_version}.sif docker://nvcr.io/nvidia/${benchmark_container}
