#!/bin/bash
show_menu(){
    NORMAL=`echo "\033[m"`
    MENU=`echo "\033[36m"` #Blue
    NUMBER=`echo "\033[33m"` #yellow
    FGRED=`echo "\033[41m"`
    RED_TEXT=`echo "\033[31m"`
    ENTER_LINE=`echo "\033[33m"`
    echo -e "${MENU}************************************************${NORMAL}"
    echo -e "${MENU}***********Dell HPC Slurm Base Config***********${NORMAL}"
    echo -e "${MENU}************************************************${NORMAL}"
    echo -e "${MENU}**${NUMBER} 1)${MENU} Setup default client role ${NORMAL}"
    echo -e "${MENU}**${NUMBER} 2)${MENU} Setup login submit role ${NORMAL}"
    echo -e "${MENU}**${NUMBER} 3)${MENU} Setup compute client role ${NORMAL}"
    echo -e "${MENU}**${NUMBER} 4)${MENU} Setup bigmem client role ${NORMAL}"
    echo -e "${MENU}**${NUMBER} 5)${MENU} Setup gpu client role ${NORMAL}"
    echo -e "${MENU}************************************************${NORMAL}"
    echo -e "${MENU}************************************************${NORMAL}"
    echo -e "${ENTER_LINE}Please enter a menu option and enter or ${RED_TEXT}enter to exit. ${NORMAL}"
    read opt

  while [ opt != '' ]
  do
    if [[ $opt = "" ]]; then
      exit;
    else
      case $opt in
      1) clear;
      option_picked "Option 1 Picked";
	# Configure client role for default category
	cmsh -c 'configurationoverlay; use slurm-client; set categories default; commit'
	clear;
      show_menu;
      ;;

      2) clear;
      option_picked "Option 2 Picked";
	# Configure submit role for login category
	cmsh -c 'configurationoverlay; use slurm-submit; set categories login; commit'
	clear;
      show_menu;
      ;;

      3) clear;
      option_picked "Option 3 Picked";
	# Configure client role for compute category
	cmsh -c 'configurationoverlay; clone slurm-client slurm-client-compute; set categories compute; commit'
	# Setup compute node specs
	read -p "Enter the name of a functional compute node that is up: " compute1
	crealmem=`ssh $compute1 "free -g | grep Mem" | awk '{ print $2 }'`G
	csock=`ssh $compute1 "lscpu | grep Socket" | awk '{ print $NF }'`
	ctper=`ssh $compute1 "lscpu | grep 'per core'" | awk '{ print $NF }'`
	ccper=`ssh $compute1 "lscpu | grep 'per socket'" | awk '{ print $NF }'`
	cmsh -c "configurationoverlay; use slurm-client-compute; roles; use slurmclient; set sockets $csock; set corespersocket $ccper; set threadspercore $ctper; set realmemory $crealmem; commit"
        clear;
      show_menu;
      ;;

      4) clear;
      option_picked "Option 4 Picked";
        # Configure client role for bigmem category
	cmsh -c 'configurationoverlay; clone slurm-client slurm-client-bigmem; set categories bigmem; commit'
	# Configure jobqueue for bigmem category
        cmsh -c 'wlm; jobqueue; clone defq bigmemq; set default no; commit'
        cmsh -c 'configurationoverlay; use slurm-client-bigmem; roles; use slurmclient; set queues bigmemq; commit'
        # Setup bigmem node specs
	read -p "Enter the name of a functional bigmem node that is up: " bigmem1
        brealmem=`ssh $bigmem1 "free -g | grep Mem" | awk '{ print $2 }'`G
        bsock=`ssh $bigmem1 "lscpu | grep Socket" | awk '{ print $NF }'`
        btper=`ssh $bigmem1 "lscpu | grep 'per core'" | awk '{ print $NF }'`
        bcper=`ssh $bigmem1 "lscpu | grep 'per socket'" | awk '{ print $NF }'`
        cmsh -c "configurationoverlay; use slurm-client-bigmem; roles; use slurmclient; set sockets $bsock; set corespersocket $bcper; set threadspercore $btper; set realmemory $brealmem; commit"
        clear;
      show_menu;
      ;;


      5) clear;
      option_picked "Option 5 Picked";
        # Configure client role for gpu category
        cmsh -c 'configurationoverlay; clone slurm-client slurm-client-gpu; set categories gpu; commit'
	# Configure jobqueue for gpu category
	cmsh -c 'wlm; jobqueue; clone defq gpuq; set default no; commit'
	cmsh -c 'configurationoverlay; use slurm-client-gpu; roles; use slurmclient; set queues gpuq; commit'
        # Setup gpu node specs
	read -p "Enter the name of a functional gpu node that is up: " gpu1
        grealmem=`ssh $gpu1 "free -g | grep Mem" | awk '{ print $2 }'`G
        gsock=`ssh $gpu1 "lscpu | grep Socket" | awk '{ print $NF }'`
        gtper=`ssh $gpu1 "lscpu | grep 'per core'" | awk '{ print $NF }'`
        gcper=`ssh $gpu1 "lscpu | grep 'per socket'" | awk '{ print $NF }'`
        cmsh -c "configurationoverlay; use slurm-client-gpu; roles; use slurmclient; set sockets $gsock; set corespersocket $gcper; set threadspercore $gtper; set realmemory $grealmem; commit"
        clear;
      show_menu;
      ;;
      esac
    fi
  done
}

function option_picked() {
    COLOR='\033[01;31m' # bold red
    RESET='\033[00;00m' # normal white
    MESSAGE=${@:-"${RESET}Error: No message passed"}
    echo -e "${COLOR}${MESSAGE}${RESET}"
}

clear
show_menu
