#!/bin/bash
#
# A script to calculate N for a given number of nodes.
#
# Author: Aaron Carr <aaron_carr@dell.com>
#
# Aliases and functions
#
function USAGE ()
{
    echo "$0" "-- A script to calculate the efficiency of a Linpack test"
    echo "" 
    echo "Usage: $0 -t <theoretical peak [Rpeak]> -a <achieved result [Rmax]>"
    exit 1
}

if [ $# -lt 2 ]; then USAGE; fi

#
# Process command line arguments
#
ARGV=$#
APP=$(basename $0)
OPTIND=1
while getopts ":t:a:" args; do
   case "$args" in
      t)
         RPEAK=$OPTARG
      ;;
      a)
         RMAX=$OPTARG
      ;;
      f)
         FRACTION=$OPTARG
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

efficiency=`echo "scale=4; (($RMAX / $RPEAK) * 100)"|bc -l|sed 's/0\+$//;s/\.$/.0/'`

echo ""
echo "Efficiency achieved for this test is "$efficiency"%"
echo ""
