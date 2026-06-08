#!/bin/bash

RAC=/opt/dell/srvadmin/sbin/racadm

MODEL=`dmidecode|grep "Product Name:"|head -1|awk -F : '{print $2}'|awk -F " " '{print $2}'`

ST=`$RAC getsvctag`

echo "The ServiceTag on this Dell "$MODEL" is "$ST"."
