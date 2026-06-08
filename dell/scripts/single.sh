#!/bin/bash

config_dir=/home/hpl/single/`hostname -s`
log_dir=/home/hpl/single/logs
my_log_file=`hostname -s`.log
LOG=${log_dir}/${my_log_file}

# Create config_dir so we have our own HPL.dat file
if [ ! -d /home/hpl/single/`hostname -s` ]; then
	mkdir -p /home/hpl/single/`hostname -s`
	chown hpl:dell /home/hpl/single/`hostname -s`
fi

if [ ! -d /home/hpl/single/logs ]; then
  mkdir -p /home/hpl/single/logs
  chown hpl:dell /home/hpl/single/logs
fi

if [ -f "$LOG" ];then
        mkdir -p ${log_dir}/archive
        chown hpl:dell ${log_dir}/archive
        mv $LOG ${log_dir}/archive/`hostname -s`.hpl.`date '+%F_%H%M'`.log
fi

# Calculate problem size and customize HPL.dat
cp /home/hpl/single/HPL.dat $config_dir/
chown hpl:dell $config_dir/HPL.dat
def_problem_size=`cat $config_dir/HPL.dat|grep Ns|grep -v NBMINs|awk -F ' ' '{print $1}'`
free_mem=`free -b|grep Mem|awk -F ' ' '{print $2}'`
problem_size=`echo "sqrt ($free_mem/8*.92)/384*384"|bc`
sed -i "/Ns/s/$def_problem_size/$problem_size/g" $config_dir/HPL.dat

# Execute HPL using our custom dat file
su - hpl -c "cd /home/hpl/single/`hostname -s` ; mpirun -np 1 -ppn 1 -host `hostname -s` ~/oneapi_2023_1/mkl/latest/benchmarks/mp_linpack/xhpl_intel64_dynamic|tee /home/hpl/single/logs/`hostname -s`.log"
