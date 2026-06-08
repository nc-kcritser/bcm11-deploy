#!/bin/bash

LOGDIR=/cm/shared/apps/dell/validation/bibw_logs/
mkdir -p $LOGDIR 

module load intel-cluster-runtime/intel64/2017.0

MV2_ENABLE_AFFINITY=0

read -p 'Enter base node name: ' basenode

read -p 'Enter your node list: ' nodelist

for i in `cat $nodelist`; do mpirun -np 2 -ppn 1 --host "$basenode","$i" /cm/shared/apps/mvapich2/gcc/64/2.2rc1/libexec/osu-micro-benchmarks/mpi/pt2pt/osu_bibw >> $LOGDIR/"$i".log; done

tar zcvf /cm/shared/apps/dell/validation/bibw_results-`date '+%F'`.tgz $LOGDIR

tail -n 1 $LOGDIR/*.log
