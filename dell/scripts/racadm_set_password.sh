#!/bin/bash

RAC=/opt/dell/srvadmin/sbin/racadm


idrac_password=calvin


$RAC set iDRAC.Users.2.Password $idrac_password
