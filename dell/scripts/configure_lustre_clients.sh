#!/bin/bash

# The following will configure the necessary files for the lustre client in Bright software images.

# Configure LNet device
for i in `ls /cm/images/`; do echo 'options lnet networks="o2ib0(ib0)"' > /cm/images/$i/etc/modprobe.d/lustre.conf; done

# Ensure that LNet and Lustre kernel modules are told to load at boot
for i in `ls /cm/images/`; do echo "lnet" > /cm/images/$i/etc/modules-load.d/lnet.conf; done
for i in `ls /cm/images/`; do echo "lustre" > /cm/images/$i/etc/modules-load.d/lustre.conf; done
