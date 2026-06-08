#!/bin/bash
#
# A script to run HPL in pairs of nodes
#
# Author: Martin Hilgeman <martin.hilgeman@dell.com>
#
# Version 2 - with updated MPI rank mapping and job spawning
#

#
# Default values
#
NPES=4                                                    # total number of MPI ranks 
PPN=2                                                     # number of MPI ranks per node
NTHREADS=64                                               # number of OpenMP threads per MPI rank
PREFIX=${HOME}/pairs                       # installation directory of this script
HPL_PREFIX=${HOME}/amd-files/amd-zen-hpl-avx2-2023_01 # installation directory of AMD's HPL package for Milan
SCR=/home/${USER}/pairs                       # scratch directory where all experiments are run
HOSTLIST=${PREFIX}/hostfile.txt                           # the list of nodes
EXE="./run.sh"                                            # HPL script to execute
#EXE="/home/hpl/pairs/run_test.sh"                                      # HPL script to execute

#
# Global arrays
#
declare -a HOST_PAIR

function create_hostlist ()
{
    if [ -f ${HOSTLIST} ]; then rm ${HOSTLIST}; fi
    if [ x${SLURM_JOBID} = x ]; then
        local COUNT
        for COUNT in $( seq -w 001 812 ); do 
            echo "c${COUNT}" >> ${HOSTLIST}
        done
    else
        scontrol show hostnames | sort | uniq  > ${HOSTLIST}
    fi
}

function create_pair()
{
    local HOST1=$1
    local HOST2=$2
    local COUNT=$3

    HOST_PAIR[${COUNT}]="${HOST1},${HOST2}"
}

function choose_pair()
{
    local NNODES=$( wc -l ${HOSTLIST} | awk '{print $1}' )
    local NEW_HOSTLIST=${PREFIX}/hostfile.txt.$$


    if [ $(( NNODES % 2 )) -ne 0 ]; then
        echo "$0: number of nodes need to be an even number. Exiting."
        exit 1
    fi

    #
    # shuffle the hostlist
    #
    cat ${HOSTLIST} | shuf | shuf > ${NEW_HOSTLIST}

    local COUNT=1
    PAIR_COUNT=0
    while [ ${COUNT} -le $(( NNODES - 1 )) ]; do
        local HOST1=$( sed -n "${COUNT}p" ${NEW_HOSTLIST} )
        local HOST2=$( sed -n "$(( ${COUNT} + 1 ))p" ${NEW_HOSTLIST} )
        COUNT=$(( COUNT + 2 ))

        PAIR_COUNT=$(( PAIR_COUNT + 1 ))
        create_pair ${HOST1} ${HOST2} ${PAIR_COUNT}
    done

    rm ${NEW_HOSTLIST}
}

function print_pairs()
{
    local ENTRY
    for ENTRY in $( seq 1 ${PAIR_COUNT} ); do
        echo ${HOST_PAIR[${ENTRY}]}
    done
}

function create_hpl_dat()
{
    cat > HPL.dat << EOF
HPLinpack benchmark input file
Innovative Computing Laboratory, University of Tennessee
HPL.out     output file name (if any)
6           device out (6=stdout,7=stderr,file)
1           # of problems sizes (N)
234480      Ns
1           # of NBs
240         # NBs
0           MAP process mapping (0=Row-,1=Column-major)
1           # of process grids (P x Q)
2           Ps
2           Qs
16.0        threshold
1           # of panel fact<
1           PFACTs (0=left, 1=Crout, 2=Right)
1           # of recursive stopping criterium
30          NBMINs (>= 1)
1           # of panels in recursion
8           NDIVs
1           # of recursive panel fact.
2           RFACTs (0=left, 1=Crout, 2=Right)
1           # of broadcast
7           BCASTs (0=1rg,1=1rM,2=2rg,3=2rM,4=Lng,5=LnM)
1           # of lookahead depth
0           DEPTHs (>=0)
2           SWAP (0=bin-exch,1=long,2=mix)
64          swapping threshold
0           L1 in (0=transposed,1=no-transposed) form
0           U in (0=transposed,1=no-transposed) form
1           Equilibration (0=no,1=yes)
8           memory alignment in double (> 0)
EOF
}

function create_scr ()
{
    local PAIR=$1
    local HOST1=$( echo ${PAIR} | awk -F, '{print $1}' )
    local HOST2=$( echo ${PAIR} | awk -F, '{print $2}' )
    local HOSTS="${HOST1}:slots=${PPN},${HOST2}:slots=${PPN}"

    mkdir -p ${SCR}/${PAIR}
    cd ${SCR}/${PAIR}

    rsync -a ${HPL_PREFIX}/ .
    create_hpl_dat

    #
    # change parameters in the run.sh script
    #
    sed -i "s/NT=.*/NT=${NTHREADS}/g" run.sh
    sed -i "s/NR=.*/NR=${NPES}/g" run.sh
#    sed -i "s/MAP_BY=.*/MAP_BY=ppr:${PPN}:node/g" run.sh
    sed -i "s/mpirun/mpirun --oversubscribe --host ${HOSTS}/g" run.sh

    if [ "x${CLUSTER}" == "xminerva" ]; then
        sed -i "/mpirun/imodule load amd/aocc/4.0.0 openmpi" run.sh
    fi

#    if [ "x${SLURM_JOBID}" != "x" ]; then
#        sed -i "s/mpirun/mpirun --oversubscribe --host ${HOSTS}/g" run.sh
#    else
#        sed -i "s/mpirun/mpirun --host ${HOSTS}/g" run.sh
#    fi

    echo "$0: Created scratch directory for HPL pair in ${SCR}/${PAIR}"
}

function start_jobs ()
{
    local ENTRY
    for ENTRY in $( seq 1 ${PAIR_COUNT} ); do

        echo "$0: starting job on HPL pair ${HOST_PAIR[${ENTRY}]}"
        create_scr ${HOST_PAIR[${ENTRY}]}

        local LAUNCH_HOST=$( echo ${HOST_PAIR[${ENTRY}]} | awk -F, '{print $1}' )
        ssh ${LAUNCH_HOST} "cd ${SCR}/${HOST_PAIR[${ENTRY}]} && ${EXE} > stdout.txt" &
    done

    wait
}


create_hostlist
choose_pair
#print_pairs
start_jobs

