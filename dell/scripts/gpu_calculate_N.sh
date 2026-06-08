#!/bin/bash

# Select single or multi node HPL
PS3="Enter HPL run type: "
select type in single multi;
do
        echo ""
        break;
done

# Get number of GPUs for the test
echo "Enter ranks (number of GPUs per node) : "

read -i "4" -e num_ranks
echo ""

# Get free memory in bytes
echo "Enter memory per GPU (from nvidia-smi) : "
echo ""
echo "Common memory amounts are 16384 32768 40960 81920"

read -i "" -e memory_per_gpu
echo ""

# Determine NB to use for calculation
PS3="Enter NB to use (192 is the default used by the Nvidia calculator): "
select nb in 192 224 384;
do
	echo ""
        break;
done

# Determine how much system memory to use for HPL job
PS3="Enter percent of memory to use (99% is typical for GPU linpack): "
select percent in 60 80 90 95 99;
do
        echo ""
        break;
done

if [ "$type" == "multi" ]; then
        echo "Enter number of GPU nodes : "
        read -i "2" -e num_nodes
fi

memory_per_gpu_bytes=$(expr $memory_per_gpu \* 1048576)
total_mem=$(expr $memory_per_gpu_bytes \* $num_ranks)

single_node () {
	total_mem=$(expr $memory_per_gpu_bytes \* $num_ranks)
	problem_size=`echo "sqrt ($total_mem/8*.$percent)/$nb*$nb"|bc`
	num_nodes=1
}

multi_node () {
	total_mem=$(expr $memory_per_gpu_bytes \* $num_ranks \* $num_nodes)
	problem_size=`echo "sqrt ($total_mem/8*.$percent)/$nb*$nb"|bc`
}

if [ "$type" == "single" ]; then
	single_node
elif [ "$type" == "multi" ]; then
	multi_node
fi

echo ""
echo "HPL.dat N size for $num_nodes node(s) @ ${percent=99}% is $problem_size"
