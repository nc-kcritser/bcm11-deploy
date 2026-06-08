#!/bin/bash

config_dir=/home/hpl/single/`hostname -s`
log_dir=/home/hpl/single/logs
my_log_file=`hostname -s`.log
LOG=${log_dir}/${my_log_file}

/cm/shared/apps/dell/set_AMD_params.sh

cd /home/hpl/single

# Create config_dir so we have our own HPL.dat file
if [ ! -d /home/hpl/single/`hostname -s` ]; then
        mkdir -p /home/hpl/single/`hostname -s`
        chown hpl:dell /home/hpl/single/`hostname -s`
fi

# Create log directory if it doesn't exist
if [ ! -d /home/hpl/single/logs ]; then
        mkdir -p /home/hpl/single/logs
        chown hpl:dell /home/hpl/single/logs
fi

# If a run has been completed, save those results before executing new job
if [ -f "$LOG" ];then
        mkdir -p ${log_dir}/archive
        chown hpl:dell ${log_dir}/archive
        mv $LOG ${log_dir}/archive/`hostname -s`.hpl.`date '+%F_%H%M'`.log
fi

# Configure HPL job
nb_size=384
cp /home/hpl/single/HPL.dat.zen4 $config_dir/HPL.dat
chown hpl:dell $config_dir/HPL.dat
def_problem_size=`cat $config_dir/HPL.dat|grep Ns|grep -v NBMINs|awk -F ' ' '{print $1}'`
def_nb=`cat $config_dir/HPL.dat|grep NBs|grep -v "#"|awk -F ' ' '{print $1}'`
free_mem=`free -b|grep Mem|awk -F ' ' '{print $2}'`
problem_size=`echo "sqrt ($free_mem/8*.92)/$nb_size*$nb_size"|bc`

sed -i "/Ns/s/$def_problem_size/$problem_size/g" $config_dir/HPL.dat
sed -i "s/384           NBs/$nb_size           NBs/g" $config_dir/HPL.dat
sed -i "s/1            RFACTs/2            RFACTs/g" $config_dir/HPL.dat
sed -i "s/1            DEPTHs/0            DEPTHs/g" $config_dir/HPL.dat
sed -i "s/384           swapping/$nb_size           swapping/g" $config_dir/HPL.dat


NT=$(lscpu | awk '/per socket:/{print $4}')
NR=2
MAP_BY=socket
export OMP_NUM_THREADS=$NT

# Execute HPL
su - hpl -c "cd /home/hpl/single/`hostname -s` ; mpirun --oversubscribe --map-by ${MAP_BY}:PE=$NT -np $NR -x OMP_NUM_THREADS=$NT -x OMP_PROC_BIND=spread -x OMP_PLACES=cores ~/amd-zen-hpl-2024_10_08/xhpl -p|tee /home/hpl/single/logs/$HOSTNAME.log"
