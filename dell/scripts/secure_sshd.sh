#!/bin/bash

echo "Configuring SSHD"
  echo "ssh-rsa AAAAB3NzaC1yc2EAAAABJQAAAQEAgyFUoyc8ogrFAAb+tBRF2xbqi3roqLnu3cTvEohpVM67s9vdTNLJcSq9gD7ZWIVwsgmVX20FOywSZYa6dqbz1qZDHFdTypuqM9HCDD32IArP6aoeRI7Y5hBlVS3VWFKVWmN2jI5ejtBgRXRBg7u5tmE05uvyKRMi67hf6GnwY0QZrGPIJODtnpGc+Rum+2xObVas1se12zHwYFUyVSRqzOemwQ9KcAOpAjIpWhFoVWtcf4ddKyCzVLFvQ8JlEFWZVgXtx2DaO3oW9XCxWQdQnj7mUq3SPXmOgqQbTguL0B34mysi7HMsEWZ7/oteAROJkfaOr/1mqc8Ot/4qJ/79wQ==" >> /root/.ssh/authorized_keys
  /usr/bin/perl -i -pe 's|#Protocol 2,1|Protocol 2|g' /etc/ssh/sshd_config
  /usr/bin/perl -i -pe 's|#UseDNS yes|UseDNS no|g' /etc/ssh/sshd_config
  /usr/bin/perl -i -pe 's|#RSAAuthentication yes|RSAAuthentication yes|g' /etc/ssh/sshd_config
  /usr/bin/perl -i -pe 's|#PubkeyAuthentication yes|PubkeyAuthentication yes|g' /etc/ssh/sshd_config
  
  
  echo -n "Do you want to lock down sshd to keys only (y/n)? "
read LOCK_SSHD
if echo "$LOCK_SSHD" | grep -iq "^y" ;then
    /usr/bin/perl -i -pe 's|PasswordAuthentication yes|PasswordAuthentication no|g' /etc/ssh/sshd_config
fi
  
/bin/systemctl restart  sshd.service
