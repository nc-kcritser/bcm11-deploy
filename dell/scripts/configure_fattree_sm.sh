#!/bin/bash

opensm --create-config /etc/opensm/opensm.conf

sed -i 's/^routing_engine .*$/routing_engine ftree/' /etc/opensm/opensm.conf
perl -i -pe 's|CONFIG=/etc/sysconfig/opensm|CONFIG=/etc/opensm/opensm.conf|g' /etc/rc.d/init.d/opensmd

systemctl restart opensmd
