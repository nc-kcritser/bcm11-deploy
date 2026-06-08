#!/bin/bash

# Define an array of services
echo "Checking services..."
echo ""
services=("cmd" "dhcpd" "tftpd" "sshd" "nfs-server" "named" "chronyd"  "NetworkManager" "opensmd" "openibd" "slapd" "sssd" "rsyslog" "slurmdbd" "slurmctld" "httpd" "postfix")

# Loop through each service and check its status
for service in "${services[@]}"; do
    status=$(systemctl show -p ActiveState --value $service)
    
    echo -n "Checking status of $service... "
    
    if [[ "$status" == "active" ]]; then
        echo -e "\e[32m$service is running.\e[0m"  # Highlight service in green background
    elif [[ "$status" == "inactive" ]]; then
	echo -e "\e[33m$service is not running.\e[0m"  # Highlight in yellow background
    elif [[ "$status" == "activating" ]]; then
	echo -e "\e[33m$service is not running.\e[0m"  # Highlight in yellow background
    elif [[ "$status" == "failed" ]]; then
        echo -e "\e[41m$service has FAILED!\e[0m"  # Highlight failure in red background
    else
        echo "Not running"
    fi
done

echo ""
echo ""

# Check for cmsupport user
echo "Checking cmsupport user..."
echo ""
support_user=`cmsh -c "user;list|grep cmsupport"|awk -F ' ' '{print $1}'`

if [[ "$support_user" == "cmsupport" ]];then
	echo -e "\e[32m$support_user user is detected.\e[0m"  # Highlight user in green background
else
	echo -e "\e[41m$support_user user NOT detected! Investigate possible LDAP failure.\e[0m"  # Highlight failure in red background
fi

echo ""
echo ""
# Display current network configuration
echo "Showing current network configuration..."
echo ""
ip a

echo ""
echo ""
# Display current disk configuration
echo "Showing current disk configuration..."
echo ""
df -h

echo ""
echo ""
# Display current NFS configuration
echo "Showing current NFS exports..."
echo ""
showmount -e
