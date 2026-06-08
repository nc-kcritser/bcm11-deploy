#!/bin/bash

function pause(){
   read -p "$*"
}

# Let the user know what this is about...
echo "This script will write to a file system in order to test that it is functional."
sleep 3
clear
echo "You will be asked to provide the full path to a nodelist.  This should be a list of four or more nodes,and formatted as such:"
echo "n001"
echo "n002"
echo "n003"
echo "n004"
sleep 4
clear
echo "You will be asked to provide the path to the {Lustre/Isilon/NSSHA/PanFS/GPFS} file system."
sleep 4
clear
pause 'Press [Enter] key to continue...'

LOGDIR=/cm/shared/apps/dell/validation/net_fs_test/
mkdir -p $LOGDIR

# Get the data node list
read -p 'Enter the location of your node list: ' datanodes

# Get the file system information
read -p 'Enter the mount point to be tested: ' netfs

# Set up the test
mkdir -p $netfs/write-test
chown HPL:dell $netfs/write-test

# Run the test
for i in `cat $datanodes`; do sudo -u HPL ssh $i dd if=/dev/zero of=$netfs/write-test/$i.test.out bs=1024k count=10240 > $LOGDIR/"$i"_`date '+%F'`.log 2>&1; done

# Gather the results in one bundle
tar zcvf /cm/shared/apps/dell/validation/net_fs_validation.tgz $LOGDIR*.log
mv /cm/shared/apps/dell/validation/net_fs_validation.tgz /cm/shared/apps/dell/validation/net_fs_validation_`date '+%F'`.tgz

echo "Your result file is located in /cm/shared/apps/dell/validation/"
