#!/bin/sh
apt install zfsutils-linux ksh
ssh-keygen -A
systemctl restart ssh
cd /
cp /mnt/misc/recovery-mount.sh /tmp/
cp /mnt/misc/authorized_keys2 /root/.ssh/
umount /dev/vda1
