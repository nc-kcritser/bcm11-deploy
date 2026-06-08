#!/bin/bash

RAC=/opt/dell/srvadmin/sbin/racadm

action=$1

if [ -z "$1" ];
	then
	echo "You must enter either on or off as an argument to the script!"
	echo " Example: ./racadm_set_led.sh on"
	exit 1
fi

ledon () {
	# This will set the LED to blink, allowing you to find the server.
	$RAC setled -l 1
}

ledoff () {
	# This will set the LED not to blink.
	$RAC setled -l 0
}

if [ "$action" == "on" ];then
	ledon
elif [ "$action" == "off" ];then
	ledoff
fi
