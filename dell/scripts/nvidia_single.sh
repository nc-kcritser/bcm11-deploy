#!/bin/bash

mpirun --bind-to none -np ${GPU_COUNT} /workspace/hpl.sh --dat ${DATFILE} | tee ${LOGDIR}/$HOSTNAME.log 
