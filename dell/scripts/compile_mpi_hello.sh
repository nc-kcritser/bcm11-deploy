#!/bin/bash

# Unload unwanted modules
module unload intel-cluster-runtime/intel64/2017.0
module unload intel/mpi/64/2018/1.163

# Load OpenMPI module
module load openmpi/gcc/64/1.10.7

# Compile the app
mpicc -o mpitest mpitest.c
