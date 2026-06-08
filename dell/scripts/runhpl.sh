#!/bin/sh

# Job Sizes to run
# sizes="35x35 40x40 40x41 40x42"
sizes="40x40"

# Percent of RAM
pm=.8

# Memory per node
mpn=201152692224

# nb
nb=384

for size in $sizes;
do

	# per-job cleanup
	sudo rm -rf /tmp/mlnx/logs/*
	mkdir $size.rundir
	p=`echo $size | awk -F'x' '{print $1}'`;
	q=`echo $size | awk -F'x' '{print $2}'`;
	np=`echo "$p*$q"|bc`
	n=`echo "sqrt($mpn/8*$pm*$np)/$nb*$nb"|bc`
	echo "mpirun -np $np --machinefile machinefile ~/bin/xhpl -n $n -p $p -q $q 2>&1 | tee $size.rundir/output.log" > $size.rundir/cmdline
	mpirun -np $np --machinefile machinefile ~/bin/xhpl -n $n -p $p -q $q 2>&1 | tee $size.rundir/output.log
	i=0
	ps -ef | grep ibdiag | grep -v grep  | awk '{print $2}' | xargs sudo kill -9
done
