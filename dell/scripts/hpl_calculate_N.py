#!/usr/bin/env python3

import sys
import getopt
import math

def print_help():
    print("")
    print("hpl_calculate_N.py -- A script to calculate the value of N using % of available memory")
    print("")
    print("Example:")
    print("    ./hpl_calculate_N.py --mem <memory per node in GB> --nb <block size 384/240/192/etc> --percent <percentage of memory> --nodes <number of nodes>")
    print("")
    print("")
    print("Options:")
    print("    --mem : Total memory per node in MB")
    print("    --nb : value of NB")
    print("    --percent : Percent of memory to use")
    print("    --nodes : Total number of nodes")
    print("")
    print("")


opts,args=getopt.getopt(sys.argv[1:],'h',['mem=','nb=','percent=','nodes=','help'])

memsize=0
nb=0
percent=0
nodes=0

for opt,arg in opts:
    if opt in ('--mem'):
        memsize=int(arg)
    elif opt in ('--nb'):
        nb=int(arg)
    elif opt in ('--percent'):
        percent=int(arg)
    elif opt in ('--nodes'):
        nodes=int(arg)
    elif opt in ('--help','h'):
        print_help()
        exit()
    else:
        print_help()
        exit()

if memsize == 0:
    print("ERROR: memsize not set")
    print_help()
    exit()

if nb == 0:
    print("ERROR: nb not set")
    print_help()
    exit()

if percent == 0:
    print("ERROR: percent not set")
    print_help()
    exit()

if nodes == 0:
    print("ERROR: nodes not set")
    print_help()
    exit()
    
print("")
print("HPL N Calculator")
print("")
print("Total Memory Per Node (GB): %d" % memsize)
print("              Specified NB: %d" % nb)
print("     Percentage of memory : %d" % percent)
print("     Total Number of Nodes: %d" % nodes)

# Find memory value
gb_in_byte = 1073741824
memory_in_bytes = memsize * gb_in_byte

# Find value of N
value_of_n = math.sqrt( memory_in_bytes * nodes / 8 * percent/100 ) / nb * nb 

print("")
print("Value of N : %d" % value_of_n )

print("")
print("")
