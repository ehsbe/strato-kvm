#!/bin/ksh93

# This copy should be in sync with: ~elkner/etc/inventory.sh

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

function checkDisks {
	typeset X Y ROOT_DISKS DISKS LAST
	typeset -A PART2DISK SEEN
	integer HAS_NVME=0

	run lsblk -dp
	run df -h
	LAST=
	lsblk -pno name,type | while read X Y ; do
		if [[ $Y == 'disk' ]]; then
			DISKS+=( "$X" )
			LAST="$X"
			[[ ${X:0:9} == '/dev/nvme' ]] && HAS_NVME=1
		elif [[ $Y == 'part' ]]; then
			PART2DISK["${X#*/}"]="${LAST}"
		fi
	done
	X=( ${ df -h / ; } )
	if [[ ${X[7]:0:5} == '/dev/' ]]; then
		X=${ realpath "${X[7]}" ; }
		ROOT_DISKS+=( ${PART2DISK["${X:1}"]} )
	else
		zpool status -P ${X[7]%%/*} 2>/dev/null |while read X Y ; do
			[[ ${X:0:5} == '/dev/' ]] || continue
			X=${ realpath "$X" ; }
			ROOT_DISKS+=( ${PART2DISK["${X:1}"]} )
		done
	fi
	for X in ${ROOT_DISKS[@]} ; do
		run -p sgdisk -p "$X"
		[[ -n ${OPT[DISKSPEED]} ]] && run -p hdparm -Tt --direct "$X"
	done
	for X in ${DISKS[@]} ; do
		${PLUS} sgdisk  -p "$X"
	done >misc/sgdisk-p.out
	lsblk -p >misc/lsblk-p.out

	(( HAS_NVME )) || return
	X=${ whence nvme ; }
	[[ -z $X ]] && ${PLUS} apt install nvme-cli
	nvme list >misc/nvme-list.txt
	nvme list -o json >misc/nvme-list.json
	nvme intel version "$Y" >nvme-intel-version.txt
	for X in ${DISKS[@]} ; do
		[[ ${X:0:9} == '/dev/nvme' ]] || continue
		${PLUS} nvme id-ns -H "$X" >misc/"${X##*/}"-id-ns.txt
		${PLUS} nvme id-ns -o json /dev/"${X##*/}" >"${X##*/}"-id-ns.json
		Y="${X%n*}"
		[[ -n ${SEEN["$Y"]} ]] && continue
		SEEN["$Y"]=1
		${PLUS} nvme intel id-ctrl -H "$Y"  >"${Y##*/}"-id-ctrl.txt
		${PLUS} nvme intel id-ctrl -o json "$Y"  >"${Y##*/}"-id-ctrl.json
		${PLUS} nvme intel smart-log-add "$Y" >"${Y##*/}"-smart-log.txt
	done
}

function collectSystemd {
	export SYSTEMD_COLORS=256
	systemctl list-unit-files >misc/systemctl-list-unit-files.out
	systemctl >misc/systemctl.out
	systemctl --all list-sockets>misc/systemctl--all-list-sockets.out
	systemctl --all list-timers>misc/systemctl--all-list-timers.out
	systemctl list-paths>misc/systemctl-list-paths.out
	systemctl --all list-automounts>misc/systemctl--all-list-automounts.out
	systemctl show >misc/systemctl-show.out
	systemctl status >misc/systemctl-status.out
	systemctl get-default>misc/systemctl-get-default.out
	systemctl show-environment>misc/systemctl-show-environment.out
}

function collectHWloc {
	typeset X=${ whence hwloc-gather-topology ; }
	[[ -z $X ]] && ${PLUS} apt install -y hwloc
	X=${ whence bzip2 ; }
	[[ -z $X ]] && ${PLUS} apt install -y bzip2
	run -p hwloc-gather-topology --io --dmi ${TDIR}.out |while read X; do
		printf '.'
	done
	cp "${TDIR}.out.xml" ${TDIR}/misc/hwloc-topology.xml
	cp "${TDIR}.out.tar.bz2" ${TDIR}/misc/hwloc-topology.tar.bz2
	${PLUS} rm -f ${TDIR}.out.*

}

function collectNetwork {
	typeset L
	run networkctl -l --no-pager
	run networkctl -l --no-pager status
	networkctl -l --no-pager | while read -A L ; do
		[[ $L == 'IDX' || ${L[1]} == 'lo' ]] && continue
		[[ -z $L ]] && break
		run networkctl -l --no-pager cat @${L[1]}
		run networkctl -l --no-pager status ${L[1]}
	done
	run ip a
	run ip route
	run ip neigh
	run ip route show table all
	run routel
}

function doMain {
	typeset X
	cd $TDIR || return 99

	ID=${ id -u ; }
	if [[ ${ID} != '0' ]]; then
		[[ -x /usr/sbin/+ ]] && PLUS='/usr/sbin/+' || PLUS='/usr/bin/sudo'
	fi

	mkdir -p rootfs misc

	run lsb_release -a
	collectNetwork

	showFile /etc/hosts
	showFile /etc/resolv.conf
	
	${PLUS} cp -a /etc rootfs/
	${PLUS} rm -f rootfs/etc/ssl/certs/*

	dpkg -l >misc/dpkg-l.out

	run bootctl list
	cat /proc/cmdline >misc/cmdline.out
	[[ -f /boot/grub/grub.cfg ]] && ${PLUS} cat /boot/grub/grub.cfg >misc/grub.cfg
	[[ -d /boot/efi/loader/entries ]] && cp /boot/efi/loader/entries/* misc/
	${PLUS} dmesg -e --color=always >misc/dmesg.out

	collectSystemd

	ps -N --ppid=2 -o user,pid,ppid,pcpu -o pmem,vsz=VSZ\[KB\] -o rss=RSS\[KB\] -o s,etime,cmd --sort=+user,+pid >misc/xps.out
	ps --ppid=2 -o user,pid,ppid,pcpu -o pmem,vsz=VSZ\[KB\] -o rss=RSS\[KB\] -o s,etime,cmd --sort=+user,+pid >misc.xpsk.out
	ps -N --ppid=2 --forest -f >misc/fps.out

	checkDisks
	run -p dmidecode -t 0,1
	${PLUS} dmidecode >misc/dmidecode.out

	X=${ whence prtdiag ; }
	if [[ -z $X ]]; then
		[[ -d ~/etc ]] || mkdir ~/etc
		wget -q -O ~/etc/prtdiag http://pkg.cs.ovgu.de/intern/prtdiag
		chmod 0755 ~/etc/prtdiag
		PATH=${PATH}:~/etc
	fi
	${PLUS} prtdiag >misc/prtdiag.out
	cp /proc/cpuinfo misc/
	cp /proc/meminfo misc/

	[[ -n ${OPT[HWLOC]} ]] && collectHWloc

	${PLUS} cp -p /root/docker-compose.yaml misc/n8n-compose.yaml 2>/dev/null

	${PLUS} tar -czf /tmp/inventory.tar.gz --transform 's,^,inventory/,' \
		-C ${TDIR} .
}

function run {
	typeset SUDO= X F
	while getopts "p" OPT ; do
		case "${OPT}" in
			p) SUDO="${PLUS}" ;;
		esac
	done
	X=$((OPTIND-1))
	shift $X

	X=${ whence $1 ; }
	[[ -z $X ]] && return 1
	Log.printMarker
	Log.info "$@"
	Log.printMarker
	${SUDO} "$@"
	F=
	for X ; do
		X=${X// /_}
		X=${X//$'/'/_}
		F+="_$X"
	done
	${SUDO} "$@" >"${TDIR}/misc/${F:1}.run.out"
}

function showFile {
	typeset SUDO= X=
	integer WITHCOMMENTS=0
	while getopts "p" OPT ; do
		case "${OPT}" in
			p) SUDO="${PLUS}" ;;
			c) WITHCOMMENTS=1 ;;
		esac
	done
	X=$((OPTIND-1))
	shift $X

 	[[ -f "$1" ]] || return 1
	Log.printMarker
	Log.info "${1}:"
	Log.printMarker
	(( WITHCOMMENTS )) && ${SUDO} cat "$1" || ${SUDO} grep -v '^#' "$1"
}

function showUsage {
	[[ -n $1 ]] && X='-?' ||  X='--man'
	getopts -a ${PROG} "${ print ${USAGE} ; }" OPT $X
}

USAGE="[-?${VERSION}"' ]
[-copyright?Copyright (c) 2026 Jens Elkner. All rights reserved.]
[-license?CDDL 1.0]
[+NAME?'"${PROG}"' - Linux inventory script]
[+DESCRIPTION?Collects more or less essential information about the running system which may help support to understand the setup/environment and to identify possible problems.]
[h:help?Print this help and exit.]
[F:functions?Print a list of all functions available.]
[T:trace]:[functionList?A comma separated list of functions of this script to trace (convinience for troubleshooting).] 
[+?]
[s:speed?Run a simple speedtest for all root disks found (hdparm -Tt ...).]
[l:hwloc?Run hwloc to collect hardware info - takes ~ 1 minute or so.]
'

function cleanup {
	[[ -z ${TDIR} || ! -d ${TDIR} ]] && return 0
	[[ -z ${LOGNAME} ]] && LOGNAME="${USER}"
	${PLUS} chown -R ${LOGNAME} ${TDIR}/rootfs/etc
	rm -rf "${TDIR}"
}

unset OPT
typeset -A OPT

X="${ print ${USAGE} ; }"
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
		s) OPT[DISKSPEED]=1 ;;
		l) OPT[HWLOC]=1 ;;
		*) showUsage 1 ; exit 1 ;;
	esac
done

X=$((OPTIND-1))
shift $X && OPTIND=1
unset X TDIR

trap cleanup EXIT
TDIR=${ mktemp -d /tmp/inv.XXXXX; }
[[ -z ${TDIR} ]] && exit 99
trap cleanup EXIT

doMain "$@"
