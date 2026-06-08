#!/bin/bash

RAC=/opt/dell/srvadmin/sbin/racadm

#Get Dell ServiceTag
service_tag=`$RAC getsvctag`

# Generate the report
$RAC supportassist accepteula
$RAC supportassist collect -t Debug

# Monitor the racadm job
percent_done=`racadm jobqueue view|tail -3|grep Percent|awk -F = '{print $2}'`

until [ $percent_done = "[100]" ]
do
        sleep 5
        percent_done=`racadm jobqueue view|tail -3|grep Percent|awk -F = '{print $2}'`
done

$RAC supportassist exportlastcollection -f TSR.zip

mv TSR.zip TSR`date '+%F-%H%M'`_$service_tag.zip
