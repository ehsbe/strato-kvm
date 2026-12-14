#!/bin/ksh93

# Strato setzt die virtuelle KVM-Disk für Ubuntu 24.04 wie folgt auf:

typeset -r DEV='vda'		# Die zu ändernde disk. Nur mit vda bisher getestet.

#Disk /dev/vda: 503316480 sectors, 240.0 GiB
#Sector size (logical/physical): 512/4096 bytes
#Disk identifier (GUID): 7340D696-EAEA-42EF-AFE4-F203DF363C53
#Partition table holds up to 128 entries
#Main partition table begins at sector 2 and ends at sector 33
#First usable sector is 34, last usable sector is 503316446
#Partitions will be aligned on 2048-sector boundaries
#Total free space is 4061 sectors (2.0 MiB)
#
#Number  Start (sector)    End (sector)  Size       Code  Name
#   -               0               0   512 B                  MBR
#   -               1              33   16.5 KiB               GPT
#  14            2048           10239   4.0 MiB     EF02       Grub Stage 1.5
#  15           10240          227327   106.0 MiB   EF00       EFI
#  16          227328         2097152   913.0 MiB   EA00       ExtendedBoot
#   1         2099200       503316446   239.0 GiB   8300       Linux
#   -       503316447       503316479	16.5 KiB               GPT Backup

# Das Produktiv-System (default) wird per Legacy-Boot (MBR) via /dev/vda, das
# Rettungssystem/Installer? per UEFI-Boot von einer virtuellen CD gebooted. 
# Legacy-Bootloader ist Grub, ergo wird Sektor 0 durch den MBR und die
# Sektoren 1..33 durch die GPT belegt. In der ersten BIOS GPT-Partition (14)
# befindet sich das grub core.img auch als stage 1.5 bezeichnet (was bei
# einer legacy disk zwischen MBR und erster Partition liegt). Da wir nur vfat
# und keine zusätzlichen SchickiMicky brauchen, reicht 1 MiB dafür locker
# aus. Sektor 2028 ist wahrscheinlich zwecks Partitions-Alignment (1 MiB) als
# nächstmöglicher Sektor automat. für die Partition gewählt worden, obwohl
# nen 4K-Alignment auch vollkommen ausreichen würde. Die EFI-Partition (15)
# ist allerdings viel zu klein (sollte mind. 256 MiB groß sein) und die
# Linux-Extended-Boot-Partition (16) völlig überflüssiger Ubuntu/Debian-
# Bullshit, denn selbst Grub kommt mit VFAT problemlos klar, VFAT ändert sich
# auch nicht mehr und ist somit als stabil - safe boot partition zu
# betrachten (was sich die UEFI-Leute sicher auch dabei gedacht haben).

# Ziel ergo: die Grub Stage 1.5 Partition (14) zu verkleinern und unmittelbar
# nach der GPT anzuordnen (4 KiB alignment), die EFI-Partition auf 512 MiB zu
# vergrößern und direkt nach der Grub Stage 1.5 anzuordnen, den Grub-Kram
# (Stage 2) aus der Extended-Boot-Partition (16) auf EFI zu verschieben, und
# final die Linux-Extended-Boot-Partition (16) zu löschen. Die Linux FS
# Partition wird dann im nächsten Schritt (010_bootstrap-ubuntu.sh) als ZFS-
# Partition mit allem noch übriggebliebenen Platz neu angelegt. Komplettes
# Layout ist dann:
#
#Number  Start (sector)    End (sector)  Size       Code  Name
#   -               0               0   512 B                  MBR
#   -               1              33   16.5 KiB               GPT
#  15              40            2047   1004.0 KiB  EF02       Grub Stage 1.5
#   1            2048         1050623   512.0 MiB   EF00       EFI
#   2         1050624       503316446   239.0 GiB   8300       ZFS
#   -       503316447       503316479	16.5 KiB               GPT Backup

# Damit die Einträge in der UEFI-Partition (1) auch automat. mit ins Grub-
# Menu aufgenommen werden, schieben wir Grub unser /etc/grub.d/42_custom
# unter. Sprich, wenn am UEFI-Boot was geändert wird, dann einfach
# update-grub aufrufen und fertig.
 
typeset -r VERSION='1.0' FPROG=${.sh.file} PROG=${FPROG##*/} SDIR=${FPROG%/*}

for H in log.kshlib ; do
	X=${SDIR}/$H
	[[ -r $X ]] && . $X && continue
	X=${ whence $H; }
	[[ -z $X ]] && print "$H not found - exiting." && exit 1
	. $X
done
unset H

PLUS=

function showUsage {
	[[ -n $1 ]] && X='-?' ||  X='--man'
	getopts -a ${PROG} "${ print ${USAGE} ; }" OPT $X
}

function installSystemdBoot {
	[[ ! -x /usr/bin/bootctl ]] && ${DRY} ${PLUS} apt install -y systemd-boot
	[[ -x /usr/bin/bootctl ]] && Log.info 'systemd-boot ok.' || exit 99
	print 'timeout 30\nconsole-mode keep'  \
		>/tmp/loader.conf
	${DRY} ${PLUS} cp /tmp/loader.conf /boot/efi/loader/
	${DRY} ${PLUS} cp ${SDIR}/update-efi ${TMP_ROOT}/usr/sbin/update-efi
	print '#!/bin/bash\n/usr/sbin/update-efi -a "$1" -k ${2%/*}' \
		>/tmp/efi
	typeset F='/etc/initramfs/post-update.d/efi'
	${DRY} ${PLUS} cp /tmp/efi "$F"
	${DRY} ${PLUS} chmod 0755 "$F"
	${DRY} ${PLUS} ${SDIR}/bootd-update.sh
}

function getPartitions {
	typeset -n P=$1
	typeset X  NUM START END SZ UNIT CODE NAME T
	integer S E N DSZ SSZ	# DiskSiZe  SectorSiZe

	P[ROOTP]= P[BOOTP]= P[ESP]= P[GRUB]=
	${PLUS} sgdisk -p /dev/${DEV} | \
	while read NUM START END SZ UNIT CODE NAME T ; do
		[[ ${NUM} == 'Disk' ]] && P[DSZ]=${END} && continue
		if [[ ${NUM} == 'Sector' ]]; then
			P[LSSZ]=${SZ%/*} P[PSSZ]=${.sh.match:1}
			continue
		fi
		[[ ${NUM} =~ ^[0-9]+ ]] || continue
		X="${DEV}${NUM}"
		(( N = ${END} - ${START} + 1 ))
		P["$X"]="${NUM} ${START} ${END} $N ${CODE} ${NAME}"
		[[ -n ${DRY} ]] && print /dev/$X ${P["$X"]}
		[[ ${CODE} == 'EF02' ]] && P[GRUB]="$X"
		[[ ${CODE} == '8300' || ${CODE} == 'BF01' ]] && P[ROOTP]="$X"
		[[ ${CODE} == 'EA00' ]] && P[BOOTP]="$X"
		[[ ${CODE} == 'EF00' ]] && P[ESP]="$X"
	done
	df -h | while read -A T ; do
		[[ $T == /dev/${DEV}+([0-9]) ]] && P[MP${T:5}]="${T[5]}"
	done
}

function adjustGrub {
	Log.info "Verlege Grub config + modules nach /boot/efi/ ..."

	${DRY} ${PLUS} grub-install --target=i386-pc --boot-directory=/boot/efi \
  		/dev/${DEV}
	${DRY} ${PLUS} rm -rf /boot/grub
	${DRY} ${PLUS} ln -s efi/grub /boot/grub
	${DRY} ${PLUS} update-grub
	typeset F=/etc/default/grub.d/51-jel.cfg
	print "# $F"'
GRUB_TIMEOUT=30
GRUB_TIMEOUT_STYLE=menu
GRUB_DISABLE_OS_PROBER=true
GRUB_CMDLINE_LINUX_DEFAULT="net.ifnames=0 console=tty1 systemd.unified_cgroup_hierarchy=1 swapaccount=1 noresume crashkernel=auto bootdegraded=true zdirs=/dev/chassis/SYS,/dev debug=y"
GRUB_TERMINAL=console
'		>/tmp/grub-settings.cfg
	[[ -n ${DRY} ]] && cat /tmp/grub-settings.cfg || \
		${PLUS} cp /tmp/grub-settings.cfg "$F"

	# Grub-ZFS ist für die Tonne, kann eh nicht direkt von der HDD booten.
	# Ergo lassen wir gar nicht erst irgendwelchen Dünnpfiff generieren:
	${DRY} ${PLUS} chmod -x /etc/grub.d/10_linux_zfs

	typeset R=/etc/grub.d/42_custom
	${DRY} ${PLUS} cp ${SDIR}/42_custom "$R"
	${DRY} ${PLUS} chmod 0755 "$R" 
	[[ -e ${ZROOT}/boot/grub/device.map ]] || \
		${DRY} ${PLUS} /usr/sbin/grub-mkdevicemap
	${DRY} ${PLUS} update-grub
}

function doMain {
	if [[ ${ id -u ; } != '0' ]]; then
		PLUS=${ whence + ; }
		[[ -z ${PLUS} ]] && PLUS=${ whence sudo ; }
		[[ -z ${PLUS} ]] && Log.fatal "Weder + noch sudo sind installiert." \
			"Ergo mußt du das script als root laufen lassen." && exit 98
	fi

	if [[ -n ${EXEC} ]]; then
		${EXEC}
		return $?
	fi

	typeset -A P2I
	typeset P A MP E
	integer N CHANGED=0

	getPartitions P2I		# see  sgdisk -p /dev/vda

	P=${P2I[ESP]}
	if [[ -n $P ]] ; then
		MP=${P2I[MP${P}]}
		[[ -n ${MP} ]] && ${DRY} ${PLUS} umount "${MP}"
		A=( ${P2I[$P]} )
		${DRY} ${PLUS} sgdisk -d $A /dev/${DEV} && P2I[$P]= && \
			${DRY} ${PLUS} sed -i -e '/\/boot\/efi[[:space:]]/ d' /etc/fstab
		(( CHANGED++ ))
	fi

	P=${P2I[BOOTP]}
	if [[ -n $P ]] ; then
		# Delete extended Boot, but make sure to keep kernel images/miniroots
		MP=${P2I[MP${P}]}
		if [[ -n ${MP} ]]; then
			${DRY} ${PLUS} umount "${MP}"
			${DRY} ${PLUS} mount /dev/$P /mnt
			${DRY} ${PLUS} cp -a /mnt/* /boot/
			${DRY} ${PLUS} umount /mnt
			${DRY} ${PLUS} sed -i -e '/\/boot[[:space:]]/ d' /etc/fstab
			${DRY} ${PLUS} systemctl daemon-reload
		fi
		A=( ${P2I[$P]} )
		${DRY} ${PLUS} sgdisk -d $A /dev/${DEV} && P2I[$P]=
		(( CHANGED++ ))
	fi

	# remove grub stage 1.5 partition
	P=${P2I[GRUB]}
	if [[ -n $P ]] ; then
		A=( ${P2I[$P]} )
		${DRY} ${PLUS} sgdisk -d $A /dev/${DEV} && P2I[$P]=
		(( CHANGED++ ))
	fi
	(( CHANGED )) && ${DRY} ${PLUS} partprobe
	sync

	# now we should have /dev/vda1 (Linux), only.
	P=${P2I[ROOTP]}
	if [[ -n $P ]] ; then
		MP=${P2I[MP${P}]}
		if [[ ${MP} != '/' ]]; then
			Log.fatal "/dev/$P ist nicht an / gemounted." && return 98
		fi
		A=( ${P2I[$P]} )
		N=$A
	fi
	# create grub stage 1.5 partition
	${DRY} ${PLUS} sgdisk -a 8 -n 15:40:2047 -t 15:ef02 -c 15:grub /dev/${DEV}
	(( N == 1 )) && E=2 || E=1
	# create ESP on 2 and swap it with 1 later
	${DRY} ${PLUS} sgdisk -n ${E}:2048:1050623 -t ${E}:ef00 -c ${E}:efi /dev/${DEV}
	A="/dev/${DEV}${E}	/boot/efi	vfat	defaults	0 0"
	[[ -n ${DRY} ]] && print "$A >> /etc/fstab" || { print "$A" >> /etc/fstab; }
	${DRY} ${PLUS} systemctl daemon-reload
	${DRY} ${PLUS} partprobe
	sync

	${DRY} ${PLUS} mkfs.vfat /dev/${DEV}${E}
	${DRY} ${PLUS} mount /dev/${DEV}${E} /boot/efi

	installSystemdBoot
	adjustGrub
	${DRY} ${PLUS} sgdisk -p /dev/${DEV}
	bootctl --no-pager list
}

USAGE="[-?${VERSION}"' ]
[-copyright?Copyright (c) 2026 Jens Elkner. All rights reserved.]
[-license?CDDL 1.0]
[+NAME?'"${PROG}"' - ESP-Anpassungsscript für Strato-KVM VC-Server]
[+DESCRIPTION?Löscht Grub-Stage1.5-, ESP- und ExtendedBoot-Parition, populiert die ESP und Grub-Stage1.5-Partition neu und justiert grub so, daß es /boot/efi/grub beim Booten benutzt. Damit entfällt die Notwendigkeit für eine separate Partition (Linux Extended Boot), die den von Grub zu lesenden Kernel (vmlinuz) und das jeweilige Miniroot (initrd) enthält. Final ist /boot/efi/ so vorbereitet, daß es per Rettungssystem via BootManager direkt gestartet werden kann. Da vfat relativ simple und stabil ist (ändert sich nicht mehr), ist man auf die steinzeitlichen/buggy Grub-Module nicht mehr angewiesen und kann das Filesystem nutzen, was immer sein miniroot mit den installierten kernel modulen unterstützt.]
[h:help?Diese Hilfe ausgegeben und Script beenden.]
[F:functions?Liste aller definierten Funktionen im Script ausgeben (\btypeset +f\b).]
[H:usage]:[function?Hilfe für die angegebene Script-Funktion bzw. Objekttyp anzeigen (soweit verfügbar) und Script beenden. Siehe auch Option \b-F\b.]
[T:trace]:[fname_list?Eine Komma- oder Leerzeichen-separierte Liste von Funktionsnamen, die während ihrer Ausführung getracet werden sollen.]
[+?]
[n:dry?Nur zeigen was getan werden würde, aber nicht wirklich ausführen.]
[x:exec]:[fname?Nur die angegebene Funktion \afname\a ausführen und script beenden.]
'
X="${ print ${USAGE} ; }"
DRY= EXEC=
while getopts "${X}" OPT ; do
	case ${OPT} in
		h) showUsage ; exit 0 ;;
		T)	if [[ ${OPTARG} == 'ALL' ]]; then
				typeset -ft ${ typeset +f ; }
			else
				typeset -ft ${OPTARG//,/ }
			fi
			;;
		F) typeset +f && exit 0 ;;
		n) DRY='print -- ' ;;
		x) EXEC=${OPTARG} ;;
		*) showUsage 1 ; exit 1 ;;
	esac
done

X=$((OPTIND-1))
shift $X && OPTIND=1
unset X

doMain "$@"
