#!/bin/ksh93

typeset -r VERSION='1.0' FPROG=${.sh.file} PROG=${FPROG##*/}

typeset -r DEFAULT_ESP='/boot/efi' DEFAULT_LIVE_DIR='live' \
	DEFAULT_CFG_URL='http://example.com/cfg/' \
	DEFAULT_ISO_URLS=(
	'http://ftp.uni-erlangen.de/mirrors/ubuntu-releases/releases/@OS_REL@/ubuntu-@OS_REL@-live-server-amd64.iso'
	'http://releases.ubuntu.com/@OS_REL@/ubuntu-@OS_REL@-live-server-amd64.iso'
)


LIC='[-?'"${VERSION}"' ]
[-copyright?Copyright (c) 2026 Jens Elkner. Alle Rechte vorbehalten.]
[-license?CDDL 1.0]'
SDIR=${.sh.file%/*}

for H in log.kshlib ; do
	X=${SDIR}/$H
	[[ -r $X ]] && . $X && continue
	X=${ whence $H; }
	[[ -z $X ]] && print "$H nicht gefunden - Abbruch." && exit 1
	. $X 
done
unset H

function showUsage {
	[[ -n $1 ]] && X='-?' ||  X='--man'
	getopts -a ${PROG} "${ print ${USAGE} ; }" OPT $X
}

function checkArgs {
	[[ -z ${ARG[ESP]} ]] && ARG[ESP]=${DEFAULT_ESP}
	[[ -z ${ARG[ROOT]} ]] && ARG[ROOT]=/
	[[ -z ${ARG[LIVE]} ]] && ARG[LIVE]=${DEFAULT_LIVE_DIR}
	typeset ESP=${ARG[ESP]} ROOTFS=${ARG[ROOT]} LIVE=${ARG[LIVE]} VERS= X MID
	if [[ -z ${ARG[VERS]} ]]; then
		if [[ -s ${ROOTFS}/etc/lsb-release ]]; then
			. ${ROOTFS}/etc/lsb-release
		elif [[ -s /etc/lsb-release ]]; then
			. /etc/lsb-release
		else
			DISTRIB_DESCRIPTION=${ lsb-release -ds ; }
		fi
		if [[ -z ${DISTRIB_DESCRIPTION} ]]; then
			Log.fatal 'Kann die zu verwendende Version nicht bestimmen.' \
				'Bitte via Option -v ... explizit angeben.'
			return 99
		fi
		X=${DISTRIB_DESCRIPTION:7}
		ARG[VERS]=${X%% *}
	fi
	VERS=${ARG[VERS]}
	if [[ ${VERS} != +([0-9]).04.+([0-9]) && ${VERS} != +([0-9]).10 ]]; then
		Log.fatal 'Die Version des Live-Servers muß dem Format "X.04.Y" oder' \
			'"X.10" entsprechen.'
		return 98 
	fi
	for X in ${DEFAULT_ISO_URLS[@]} ; do
		MID=${X//@OS_REL@/${VERS}}
		ARG[ISO]+="${MID} "
	done
	Log.info "Live-Server-Version: ${VERS}"
	if [[ ! -d ${ROOTFS} ]]; then
		Log.fatal "Das Root filesystem '${ROOTFS}' gibt es nicht."
		return 97
	fi
	MID=$(<${ROOTFS}/etc/machine-id)
	if [[ -z ${MID} ]]; then
		Log.fatal "Kann die machine-ID (${ROOTFS}/etc/machine-id) nicht lesen."\
			"systemd-machine-id-setup schonlaufen gelassen?"
		return 96
	fi
	ARG[MID]=${MID}
	if [[ ! -d ${ROOTFS}${ESP}/loader/entries ]]; then
		Log.fatal "Die EFI Boot Partition scheint nicht an ${ROOTFS}${ESP}/'" \
			'gemountet bzw. systemd-boot noch nicht installiert zu sein.'
		return 95
	fi
	if [[ ${LIVE} != +([._a-zA-Z0-9])+([-._a-zA-Z0-9]) ]]; then
		Log.fatal "Der Live-Pfad enthält unzulässige Zeichen."
		return 94
	fi
	if [[ ${ROOTFS} =~ ^.*/[./]*/.*$ ]]; then
		Log.fatal "Der root Pfad ist nicht kanonisch."
		return 93
	fi
	if [[ ${ESP} =~ ^.*/[./]*/.*$ ]]; then
		Log.fatal "Der ESP-Pfad ist nicht kanonisch."
		return 92
	fi
	if [[ ! -d ${ROOTFS}${ESP}/${LIVE} ]]; then
		if ! ${DRY} mkdir -p "${ROOTFS}${ESP}/${LIVE}" ; then
			Log.fatal "Live-Pfad '${ROOTFS}${ESP}/${LIVE}' nicht verfügbar."
			return 91
		fi
	fi
	return 0
}

function getLivePath {
	print "${ARG[ROOT]}/${ARG[ESP]}/${ARG[LIVE]}/${ARG[VERS]}-live"
}

function cleanupMiniroots {
	[[ -n ${ARG[KEEP]} ]] && return 0

	typeset X F D P=${ getLivePath; } \
		LP="${ARG[ROOT]}/${ARG[ESP]}/loader/entries/${ARG[LIVE]}"
	integer LEN=${#ARG[LIVE]}
	cd ${P%/*} || return 0
	for D in ~(N)*-live ; do
		X=${D%-*-live}				# rm URL-NUM
		[[ -z "$X" || $X == ${ARG[VERS]} ]] && continue
		Log.info "Lösche $D ..."
		${DRY} rm -rf "$D"
		F="${LP}-${D}.conf"
		[[ -e $F ]] && rm -f "$F"
	done
	# perhaps some relicts from previous runs
	cd "${LP%/*}" || return 0
	for D in ~(N)${ARG[LIVE]}-*-live.conf ; do
		[[ -z $D ]] && continue
		X=${D:LEN}
		[[ ${X%-*-live.conf} == ${ARG[VERS]} ]] && continue
		Log.info "Lösche $D ..."
		${DRY} rm -f "$D"
	done
}

function createLoaderEntries {
	cd "${ARG[ROOT]}/${ARG[ESP]}/loader/entries" || return 1

	typeset E X LP=${ getLivePath ; } RP CFG SITE
	integer LEN N=0

	(( LEN = ${#ARG[ROOT]} + 1 + ${#ARG[ESP]} + 1 ))
	RP=${LP:LEN}
	OPTS="ip=dhcp root=/dev/ram0 ramdisk_size=2000000"
	#OPTS+=" autoinstall ds=nocloud;s=${DEFAULT_CFG_URL}"
	for X in ${ARG[ISO]} ; do
		E=${X##*://}
		SITE=${E%%/*}
		CFG="${ARG[LIVE]}-${ARG[VERS]}-${N}-live.conf"
		Log.info "Generiere ${CFG} (${SITE}) ..."
		E=${ print -n '
# '"${CFG}"'
title   Ubuntu '"${ARG[VERS]}"' Live CD ('"${SITE}"')
linux   '"/${RP}"'/linux
initrd  '"/${RP}"'/initrd
options '"${OPTS} url=$X"'
'; }
		[[ -n ${DRY} ]] && print "$E" || { print "$E" >"${CFG}" ;  }
		(( N++ ))
	done
	cd ..
	LEN=0 E=
	if [[ -e loader.conf ]]; then
		while read -A X ; do
			[[ $X == 'timeout' ]] && LEN=${X[1]}
			[[ $X == 'console-mode' ]] && E=${X[1]}
		done<loader.conf
	fi
	X=
	(( LEN < 5 )) && X='timeout 30'
	[[ -z $E ]] && X+='\nconsole-mode keep'
	[[ -z $X ]] && return 0
	${DRY} sed -i -e '/^timeout/ d' loader.conf
	if [[ -n ${DRY} ]]; then
		${DRY} print "$X >> /boot/efi/loader/loader.conf"
		return 0
	fi
	print "$X" >>loader.conf
}

function installMiniroot {
	typeset F X URL \
		DST=${ getLivePath ; } KRNL="linux" MINIROOT="initrd" \
		CURL=${ whence curl; } \
		CURL_ARGS='--connect-timeout 5 -m 30 -L --max-redirs 10 -s -q'
	integer HAS_ISO
	if [[ -s ${DST}/${KRNL} && -s ${DST}/${MINIROOT} ]]; then
		[[ -z ${ARG[FORCE]} ]] && Log.info 'Kernel und Miniroot sind schon da.'\
			'Skippe download.' && return 0 
	fi
	if [[ -z ${CURL} ]]; then
		Log.fatal "curl nicht nutzbar. PATH ordentlich gesetzt?"
		return 1
	fi
	TDIR=${ mktemp -d /tmp/netboot.XXXXX ; }
	[[ -z ${TDIR} ]] && \
		Log.fatal 'Kann keinen temp. Ordner anlegen.' && return 2
	F="${TDIR}/netboot.tgz"
	for X in ${ARG[ISO]} ; do
		HAS_ISO=0
		${CURL} ${CURL_ARGS} -I "$X" | \
		while IFS=$' \t\n\r' read -A LINE ; do
			[[ ${LINE} == 'Content-Type:' ]] || continue
			[[ ${LINE[1]} == 'application/x-iso9660-image' ]] && HAS_ISO=1
		done
		if (( ! HAS_ISO )); then
			Log.warn "Ignoriere '$X' - kein ISO image."
			continue
		fi
		URL="${X%/*}/ubuntu-${ARG[VERS]}-netboot-amd64.tar.gz"
		HAS_ISO=0
		${CURL} ${CURL_ARGS} -I "${URL}" | \
		while IFS=$' \t\n\r' read -A LINE ; do
			[[ ${LINE} == 'Content-Type:' ]] || continue
			[[ ${LINE[1]} == 'application/x-gzip' ]] && HAS_ISO=1
		done
		if (( ! HAS_ISO )); then
			Log.warn "Ignoriere '${URL}' - kein gzip file."
			continue
		fi
		if ! ${DRY} ${CURL} ${CURL_ARGS} -o "$F" "${URL}"; then
			Log.warn "Download von '${URL}' ging schief."
			continue
		fi
		${DRY} tar xzf "$F" -C "${TDIR}" --strip-components=2 \
			./amd64/initrd ./amd64/linux 
		if [[ -n ${DRY} ]] || [[ -s ${TDIR}/initrd && -s ${TDIR}/linux ]]; then
			[[ -d ${DST} ]] || { ${DRY} mkdir ${DST} || return 3; }
			${DRY} cp -p ${TDIR}/{initrd,linux} ${DST}/
			if [[ -n ${DRY} ]] || [[ -s ${DST}/initrd && -s ${DST}/linux ]]
			then
				${DRY} rm -rf ${TDIR}
				return 0
			fi
			# Probably a permission problem
			break
		fi
	done
	Log.info "'${TDIR}' löschen, wenn es nicht mehr gebraucht wird."
	return 5
}

function doMain {
	checkArgs || return $?
	installMiniroot || return 89
	createLoaderEntries
	bootctl --no-pager list
}

USAGE="[-?${VERSION}"' ]
[-copyright?Copyright (c) 2026 Jens Elkner. All rights reserved.]
[-license?CDDL 1.0]
[+NAME?'"${PROG}"' - Aktualisiert Web-Boot-Eintrag Ubuntu Live-Server]
[+DESCRIPTION?Kleines Skript, das den UEFI-Boot-Konfig-Einträge der Form \aESP\a\b/loader/entries/live-\b\aN\a\b.conf\b löscht und neu einrichtet. Analog wird \aESP\a\b/live/\b aufgeräumt und evtl. benötigte Kernel/Miniroots vom jeweiligen Server heruntergeladen und installiert.]
[h:help?Diese Hilfe ausgegeben und Script beenden.]
[F:functions?Liste aller definierten Funktionen im Script ausgeben (\btypeset +f\b).]
[H:usage]:[function?Hilfe für die angegebene Script-Funktion bzw. Objekttyp anzeigen (soweit verfügbar) und Script beenden. Siehe auch Option \b-F\b.]
[T:trace]:[fname_list?Eine Komma- oder Leerzeichen-separierte Liste von Funktionsnamen, die während ihrer Ausführung getracet werden sollen.]
[+?]
[d:dry?Nur die neuen Einträge anzeigen und zeigen, was gemacht werden würde.]
[e:esp-path]:[path?Pfad an dem die EFI System Partition gemountet ist. Default: \b'"${DEFAULT_ESP}"']
[f:force?Auch wenn es schon den Kernel und das Miniroot für die relevanten Ubuntu-Version schon gibt, trotzdem das entsprechende Netboot-Archive herunterladen und Kernel sowie Miniroot extrahieren und "alte" Dateien überschreiben.]
[k:keep?Alte Live-Server-Einträge die nicht der relevanten Ubuntu-Version entsprechen behalten, nicht löschen. Per default werden nicht relevante Live-Server-Boot-Einträge inkl. Kernel und Miniroots gelöscht.]
[l:live-dir]:[path?Pfad bzgl. \aESP\a-Pfad, in dem sich die relevanten Kernel und Miniroots für Live-Server-ISOs befinden. Als Zeichen sind nur [-._a-zAz0-9]] erlaubt. Wird ebenfalls als Prefix für die loader Einträge genutzt. Default: '"${DEFAULT_LIVE_DIR}"']
[r:root]:[path?Pfad an dem das betreffende Root-Filesystem gemountet ist. Default: \b/\b]
[v:version]:[spec?Ubuntu Version des gewünschten ISO-Live-Images. Dabei muß \aspec\a immer die Form \aM\a\b.04.\b\aP\a oder \aM\a\b.10\b haben - siehe auch "lsb_release -ds".]

'
X="${ print ${USAGE} ; }"
unset ARG DRY; typeset -A ARG
DRY=
while getopts "${X}" OPT ; do
	case "${OPT}" in
		h) showUsage ; exit 0 ;;
		F) typeset +f ; exit 0 ;;
		H)  if [[ ${OPTARG%_t} != $OPTARG ]]; then
				${OPTARG} --man   # self-defined types
			else
				showUsage "${OPTARG}"   # function
			fi
			exit 0
			;;
		T)	if [[ ${OPTARG} == 'ALL' ]]; then
				typeset -ft ${ typeset +f ; }
			else
				typeset -ft ${OPTARG//,/ }
			fi
			;;
		C) ARG[KEEP]=1 ;;
		d) DRY='print -- ';;
		e) ARG[ESP]=${OPTARG%%/} ;;
		f) ARG[FORCE]=1 ;;
		k) ARG[KEEP]=${OPTARG} ;;
		l) ARG[LIVE]=${OPTARG} ;;
		r) ARG[ROOT]=${OPTARG%%/} ;;
		v) ARG[VERS]=${OPTARG} ;;
		*) showUsage 1;;
	esac
done
X=$((OPTIND-1))
shift $X

doMain "$@"
