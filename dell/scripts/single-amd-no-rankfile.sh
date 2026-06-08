#!/bin/bash

config_dir=/home/hpl/single/`hostname -s`
log_dir=/home/hpl/single/logs
my_log_file=`hostname -s`.log
LOG=${log_dir}/${my_log_file}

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
nb_size=240
cp /home/hpl/single/HPL.dat $config_dir/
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

# Execute HPL
su - hpl -c "cd /home/hpl/single/`hostname -s` ; mpirun --oversubscribe --host localhost:slots=2 --map-by socket:PE=64 -np 2 --bind-to core -x OMP_NUM_THREADS=64 -x OMP_PROC_BIND=close -x OMP_PLACES=cores -x UCX_NET_DEVICES=mlx5_0:1 -x UCX_LOG_LEVEL=info /home/hpl/amd-hpl/bin/bindmem.sh /home/hpl/amd-hpl/bin/xhpl -p|tee /home/hpl/single/logs/$HOSTNAME.log"
