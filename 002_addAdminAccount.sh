#!/bin/ksh93

typeset -r VERSION='1.0' FPROG=${.sh.file} PROG=${FPROG##*/} SDIR=${FPROG%/*}

for H in log.kshlib ; do
	X=${SDIR}/$H
	[[ -r $X ]] && . $X && continue
	X=${ whence $H; }
	[[ -z $X ]] && print "$H not found - exiting." && exit 1
	. $X
done
unset H

function showUsage {
	[[ -n $1 ]] && X='-?' ||  X='--man'
	getopts -a ${PROG} "${ print ${USAGE} ; }" OPT $X
}

function doMain {
	typeset ID=${ id -u ; }
	[[ ${ID} != '0' ]] && Log.fatal 'Script should be run as root!' && return 1

	for F in passwd shadow group ; do
		[[ -s /etc/${F}.orig ]] || cp -p /etc/$F /etc/${F}.orig
	done
	
	# we want group staff to be GID=10, but on Foobuntu uucp is initially 10
	sed -i -re '/^uucp/ s/:.*/:x:16:/' /etc/group
	sed -i -re '/^staff/ s/:.*/:x:10:/' /etc/group
	
	# admin should have UID=101 and group staff, but Foobuntu does not care
	sed -i -re '/^messagebus/ s/:[0-9]+:[0-9]+:/:31:31:/' /etc/passwd
	sed -i -re '/^messagebus/ s/:.*/:x:31:/' /etc/group
	
	useradd -c Administrator -d /local/home/admin -u 101 -g 10 \
		-s /usr/bin/tcsh -m -r admin
	
	locale-gen de_DE.UTF-8
	
	wget -O /tmp/root.deb \
		http://pkg.cs.ovgu.de/LNF/linux/ubuntu/24.04/root-1.2.1-1.deb 
	dpkg -i /tmp/root.deb
	printf 'admin\t*,default:root\n' >/etc/root.conf
	chmod 0600 /etc/root.conf
	mkdir /var/adm
	
	wget -O /tmp/admin.txz http://pkg.cs.ovgu.de/intern/admin.txz
	cd /local/home
	xz -dc /tmp/admin.txz |tar xvf -
	chown -R admin:staff admin
	Log.info 'Now try to login with  ssh admin@...'
}

USAGE="[-?${VERSION}"' ]
[-copyright?Copyright (c) 2026 Jens Elkner. All rights reserved.]
[-license?CDDL 1.0]
[+NAME?'"${PROG}"' - setup admin account]
[+DESCRIPTION?This little script creates the group staff (10) and the user account admin (101), moves messagebus to 31:31 and group uucp to 16. Finally it generates the de_DE.UTF-8 locale catalogs, installs the root alias + package, outs admin into the default root.conf and finally downloads and extracts the admin home. After the run you should be able to login as admin.]
[h:help?Print this help and exit.]
[F:functions?Print a list of all functions available.]
[T:trace]:[functionList?A comma separated list of functions of this script to trace (convinience for troubleshooting).] 
'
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
		*) showUsage 1 ; exit 1 ;;
	esac
done

X=$((OPTIND-1))
shift $X && OPTIND=1
unset X

doMain "$@"
