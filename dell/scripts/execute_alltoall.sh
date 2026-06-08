#!/bin/bash

node_list=/home/hpl/nodelist
log_dir=/home/hpl/alltoall
log_file=AlltoAll.log
home_dir=/home/hpl
hpcx_dir=`ls ~|grep hpcx|grep -v Make|tail -1`
osu_ver=`ls ${hpcx_dir}/ompi/tests|grep osu|grep -v cuda`

# Check for nodelist
if [ ! -f "$node_list" ];then
        echo "You must create the nodelist file ${node_list} prior to running.."
fi

PS3='Select number of problems per node to execute: '
options=("1" "4" "10" "20" "Quit")
select opt in "${options[@]}"
do
    case $opt in
        "1")
            num_problem=1
            break
            ;;
        "4")
            num_problem=4
            break
            ;;
        "10")
            num_problem=10
            break
            ;;
        "20")
            num_problem=20
            break
                        ;;
        "Quit")
            break
            exit 0
            ;;
        *) echo "invalid option $REPLY";;
    esac
done


if [ ! -d "$log_dir" ]; then
  mkdir -p ${log_dir}
fi

if [ -f "$log_dir"/"$log_file" ];then
        mkdir -p ${log_dir}/archive
        mv ${log_dir}/$log_file ${log_dir}/archive/${log_file}.`date '+%F_%H%M'`.log
fi

#If you need to avoid a Mellanox ethernet interface, add -IB after ppn
num_nodes=`cat ${node_list}|wc -l`

# Execute the test
mpirun -np $(($num_nodes*$num_problem)) -N ${num_problem} -machinefile ${node_list} ${home_dir}/${hpcx_dir}/ompi/tests/${osu_ver}/osu_alltoall 2>&1 |tee ${log_dir}/${log_file}
