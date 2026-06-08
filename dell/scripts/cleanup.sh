#!/bin/bash

cd /root/

rm -rf dell Documents Downloads Music Public Templates Videos Pictures
rm -rf dell_bright_9x_install*.tgz dell_bright_9x_install*.md5

# Remove CUDA dir since we're not allowed to leave it.
gpu_user=`cmsh -c "user;list"|grep gpu|awk -F ' ' '{print $1}'`
if [ ! -z "$gpu_user" ]; then
        gpu_dir=`cmsh -c "user;use ${gpu_user};get homedirectory"|tail -1`
        cuda_file=`ls ${gpu_dir}|grep hpl_cuda`
        rm -rf ${gpu_dir}/${cuda_file}
fi
