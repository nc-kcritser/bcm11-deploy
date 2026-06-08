#!/bin/bash

# raid-config.sh

# To get disk information, use MegaCli64 -PDList -aALL

MEGA=/cm/shared/apps/MegaRAID/MegaCli64

# This is the RAID controller number
R_CTLR=0

# The is the desired RAID level
R_LVL=0

# This is the RAID enclosure ID
R_ENC_ID=32

$MEGA -CfgClr -a$R_CTLR
$MEGA -CfgLdAdd -r$R_LVL [$R_ENC_ID:0,$R_ENC_ID:1,$R_ENC_ID:2,$R_ENC_ID:3,$R_ENC_ID:4,$R_ENC_ID:5] -a$R_CTLR
