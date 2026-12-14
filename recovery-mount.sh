#!/bin/ksh93

DEFAULT_ROOT='/target'
ROOT_ZFS='rpool/ROOT/linux'

typeset -r VERSION='1.0' FPROG=${.sh.file} PROG=${FPROG##*/} SDIR=${.sh.file%/*}

function doMount {
	typeset ROOT="$1"
	[[ -x /usr/sbin/zpool ]] || apt install zfsutils-linux
	zpool import -N -f -R ${ROOT} ${ROOT_ZFS%%/*}
	zfs mount ${ROOT_ZFS}
	mount -t zfs ${ROOT_ZFS}/var ${ROOT}/var
	mount /dev/vda1 ${ROOT}/boot/efi
	mkdir /target/{dev,proc,sys}
	mount --bind /dev ${ROOT}/dev
	mount --bind /proc ${ROOT}/proc
	mount --bind /sys ${ROOT}/sys
	zfs mount -a
}

function doUmount {
	typeset ROOT="$1"
	zfs umount -a
	umount ${ROOT}/sys
	umount ${ROOT}/proc
	umount ${ROOT}/dev
	umount ${ROOT}/boot/efi
	umount ${ROOT}/var
	zfs umount ${ROOT_ZFS}
	zpool export ${ROOT_ZFS%%/*}
}

function showUsage {
	[[ -n $1 ]] && X='-?' ||  X='--man'
	getopts -a ${PROG} "${ print ${USAGE} ; }" OPT $X
}

function doMain {
	(( ! DO_MOUNT )) && { showUsage 1; return 0; }
	(( DO_MOUNT == 1 )) && doMount "${DST}" || doUmount "${DST}"
}

USAGE="[-?${VERSION}"' ]
[-copyright?Copyright (c) 2026 Jens Elkner. All rights reserved.]
[-license?CDDL 1.0]
[+NAME?'"${PROG}"' - Kleines Script, daß Linux boot env an- und abflanscht.]
[+DESCRIPTION?Je nach  \b-m\b (mount) oder \b-u\b (umount) wird der ZFS pool \brpool\b importiert mit einem temporären root mountpoint importiert (default: '"${DEFAULT_ROOT}"') und \brpool/ROOT/linux\b, \brpool/ROOT/linux/var\b, \b/dev/vda1\b und übrige ZFS ein- bzw. ausgehangen und ggf. der zpoool exportiert. Vollständigerweise werden ebenso /{dev,proc,sys} des hosts per bind mount angebunden, so daß das boot environment per \bchroot '"${DEFAULT_ROOT}"' /bin/bash\b nutzbar sein sollte.]
[h:help?Print this help and exit.]
[F:functions?Print a list of all functions available.]
[T:trace]:[functionList?A comma separated list of functions of this script to trace (convinience for troubleshooting).] 
[+?]
[m:mount?\brpool\b importieren und alle relevanten mounts einhängen.]
[u:umount?Alle relevanten mounts aushängen und \brpool\b exportieren.]
[r:root]:[path?Nutze \apath\a anstatt '"${DEFAULT_ROOT}"' als temporäres root Verzeichnis.]
'
X="${ print ${USAGE} ; }"
integer DO_MOUNT=0
DST="${DEFAULT_ROOT}"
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
		m) DO_MOUNT=1 ;;
		u) DO_MOUNT=2 ;;
		r) DST="${OPTARG}" ;;
		*) showUsage 1 ; exit 1 ;;
	esac
done

X=$((OPTIND-1))
shift $X && OPTIND=1
unset X

doMain "$@"
