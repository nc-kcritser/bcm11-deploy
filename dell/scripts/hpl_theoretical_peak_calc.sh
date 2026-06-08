#!/bin/bash
#
# A script to calculate theoretical peak (Rpeak) for a given number of nodes.
#
# Author: Aaron Carr <aaron.carr@dell.com>
#
# Aliases and functions
#
function USAGE ()
{
    echo "$0" "-- A script to calculate the theoretical peak performance of a number of nodes"
    echo ""
    echo "Usage: $0 -c <number of cores> -g <Ghz of cpus> -f <floating point opts> -n <number of nodes>"
    echo ""
    echo "For -f Intel CPUs are typically 32, where AMD CPUs are typically 16"
    exit 1
}

if [ $# -lt 5 ]; then USAGE; fi

#
# Process command line arguments
#
ARGV=$#
APP=$(basename $0)
OPTIND=1
while getopts ":c:f:g:n:" args; do
   case "$args" in
      c)
         CORES=$OPTARG
      ;;
      f)
         FPOPTS=$OPTARG
      ;;
      g)
         GH=$OPTARG
      ;;
      n)
         NNODES=$OPTARG
      ;;
      \?)
         echo "$APP: invalid option: -$OPTARG" >&2
         USAGE
      ;;
   esac
done
shift $((OPTIND-1))

RPeak=`echo "($CORES*$FPOPTS*$GH*$NNODES)"|bc`

nitety_five_percent=`echo "($CORES*$FPOPTS*$GH*$NNODES) * .95"|bc`
ninety_percent=`echo "($CORES*$FPOPTS*$GH*$NNODES) * .9"|bc`
eighty_five_percent=`echo "($CORES*$FPOPTS*$GH*$NNODES) * .85"|bc`
eighty_percent=`echo "($CORES*$FPOPTS*$GH*$NNODES) * .8"|bc`
seventy_five_percent=`echo "($CORES*$FPOPTS*$GH*$NNODES) * .75"|bc`
seventy_percent=`echo "($CORES*$FPOPTS*$GH*$NNODES) * .7"|bc`

echo ""
printf "         Number of cores per node: "$CORES""
printf '%s\n'
printf "               Clock Speed in GHz: "$GH""
printf '%s\n'
printf "FLOPS [floating point operations]: "$FPOPTS""
printf '%s\n'
printf "            Total Number of Nodes: "$NNODES""
printf '%s\n'
echo ""
echo ""
echo "Theoretical peak [Rpeak] for this test is $RPeak GFLOPS."
echo ""
echo "95% Efficiency would be "$nitety_five_percent" GFLOPS."
echo "90% Efficiency would be "$ninety_percent" GFLOPS."
echo "85% Efficiency would be "$eighty_five_percent" GFLOPS."
echo "80% Efficiency would be "$eighty_percent" GFLOPS."
echo "75% Efficiency would be "$seventy_five_percent" GFLOPS."
echo "70% Efficiency would be "$seventy_percent" GFLOPS."
