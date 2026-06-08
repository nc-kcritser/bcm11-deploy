#!/bin/bash

# Get memory to use for N in GB
echo "Enter memory per node in GB:"
read -i "256" -e memory
free_mem=`echo ""$memory" * 1073741824"|bc`

# Select single or multi node HPL
PS3="Enter HPL run type: "
select type in multi single;
do
	echo ""
	break;
done

# Determine NB to use for calculation
PS3="Enter NB to use (384 for Intel, others are for AMD): "
select nb in 384 240 224 168;
do
	echo ""
        break;
done

# Determine how much system memory to use for HPL job
PS3="Enter percent of memory to use (92% is default safe metric): "
select percent in 80 85 90 92;
do
        echo ""
        break;
done

single_node () {
  problem_size=`echo "sqrt ($free_mem/8*.$percent)/$nb*$nb"|bc`
  num_nodes=1
}

multi_node () {
  echo "Enter number of nodes:"
  read -i "16" -e num_nodes
  echo ""
  problem_size=`echo "sqrt ($free_mem*$num_nodes/8*.$percent)/$nb*$nb"|bc`
}

if [ "$type" == "single" ]; then
	single_node
elif [ "$type" == "multi" ]; then
	multi_node
fi

echo ""
echo "HPL N for "$percent"% of memory for $num_nodes node(s) is $problem_size"
