#!/bin/ksh93

# This a copy should by in sync with: ~elkner/adm/linux/ubuntu/bootd-update.sh

typeset -r VERSION='1.0' FPROG=${.sh.file} PROG=${FPROG##*/} SDIR=${FPROG%/*}

X=${ id -u ; }
[[ $X != '0' ]] && print -u2 'Run this script as root.' && return 99

if [[ -x /usr/bin/bootctl ]]; then
	# Too many arguments fix:
	sed -i -e '/bootctl update/ s/bootctl.*/bootctl --graceful update/' \
		-e '/bootctl install/ { s/install //; s/=auto/=auto install/; }' \
		/var/lib/dpkg/info/systemd-boot.postinst
	rm -f /etc/initramfs/post-update.d/systemd-boot

	if [[ ! -s /usr/sbin/update-efi && -s ${SDIR}/update-efi ]]; then
		cp ${SDIR}/update-efi /usr/sbin/update-efi
		chmod 0755 /usr/sbin/update-efi
	fi
	# Don't run twice - same file as above
	rm -f /etc/kernel/post{inst,rm}.d/zz-systemd-boot
fi

# kvm bullshit
sed -i -e '/ kvm / s/^/#/' /usr/lib/tmpfiles.d/static-nodes-permissions.conf
apt upgrade -y
