#!/bin/sh

pdsh -g category=compute -f 500 ~/amd-zen-stream-2022_11/node.sh | sed -e s/": "/,/g > $HOSTNAME-stream.csv
echo "CSV created $HOSTNAME-stream.csv"
echo "All results under $HOME/amd-zen-stream-2022_11/logs"
