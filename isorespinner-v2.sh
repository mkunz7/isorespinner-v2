#!/bin/bash

#	This script is a refinement of 'isorespin.sh' (http://url.linuxium.com.au/isorespin_sh) which was initially based on the information documented on the following sites:
#	https://help.ubuntu.com/community/LiveCDCustomization (shared under a Creative Commons Attribution-ShareAlike 3.0 License available at https://help.ubuntu.com/community/License)
#	https://wiki.ubuntu.com/KernelTeam/GitKernelBuild (shared under a Creative Commons Attribution-ShareAlike 3.0 License available at https://help.ubuntu.com/community/License)
#	and then further developed by Linuxium (linuxium@linuxium.com.au).
#	Version 1.0.0 to 1.0.2: This work is licensed under GNU GPL version 3.
#	
#	Version 2 release notes (folder-based derivative of isorespinner.sh):
#	- Loads GRUB-32 EFI and GRUB module assets from the adjacent assets/ directory
#	  instead of carrying the original script's large appended ZIP payload.
#	- Extends Ubuntu ISO release detection and respin compatibility from 21.04
#	  through 26.04, including EOL archive mirror handling.
#	- Recognizes the newer Casper minimal/standard/live squashfs layer layout
#	  used by current Ubuntu-family images.
#	- Keeps the original command-line options and upstream implementation as its base.
#	
#	Linuxium's script to respin an Ubuntu, Ubuntu Unity, Kubuntu, Lubuntu, Ubuntu Budgie, Ubuntu GNOME, Ubuntu MATE, Xubuntu or Linux Mint desktop ISO and optionally add/remove
#	functionality like kernels/repositories/packages/files/boot parameters etc., run pre and post commands and add support for a 32-bit bootloader.
#	Copyright (C) 2022 Ian W. Morrison (linuxium@linuxium.com.au).
#	
#	This program is free software: you can redistribute it and/or modify
#	it under the terms of the GNU General Public License as published by
#	the Free Software Foundation, either version 3 of the License, or
#	(at your option) any later version.
#	
#	This program is distributed in the hope that it will be useful,
#	but WITHOUT ANY WARRANTY; without even the implied warranty of
#	MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
#	GNU General Public License for more details.
#	
#	You should have received a copy of the GNU General Public License
#	along with this program. If not, see <http://www.gnu.org/licenses/>.

VERSION="2.0.0" # Folder-based respinner with Ubuntu 21.04-26.04 support
MAINLINE_URL="http://kernel.ubuntu.com/~kernel-ppa/mainline"
SUPPORTED_OS=("Ubuntu" "Ubuntu-Unity" "Kubuntu" "Lubuntu" "Ubuntu-Budgie" "Ubuntu-GNOME" "Ubuntu-MATE" "Xubuntu" "Mint")
LONG_FLAGS_WITH_ARGUMENTS=("kernel" "repository" "erase" "package" "local-package" "file" "boot" "iso" "work-directory" "command" "grub" "key")
LONG_FLAGS_WITHOUT_ARGUMENTS=("help" "version" "check" "update" "dist-upgrade" "upgrade" "interactive" "debug" "all" "disk")
LONG_FLAGS=("${LONG_FLAGS_WITH_ARGUMENTS[@]}" "${LONG_FLAGS_WITHOUT_ARGUMENTS[@]}")
NEEDS_AN_ARGUMENT=("k" "r" "e" "p" "l" "f" "b" "i" "w" "c" "g")
DOES_NOT_NEED_AN_ARGUMENT=("${LONG_FLAGS_WITHOUT_ARGUMENTS[@]}")
# based on /usr/share/distro-info/ubuntu.csv
RELEASE_CODENAME=("trusty" "utopic" "vivid" "wily" "xenial" "yakkety" "zesty" "artful" "bionic" "cosmic" "disco" "eoan" "focal" "groovy" "hirsute" "impish" "jammy" "kinetic" "lunar" "mantic" "noble" "oracular" "plucky" "questing" "resolute")
RELEASE_VERSION=("14.04" "14.10" "15.04" "15.10" "16.04" "16.10" "17.04" "17.10" "18.04" "18.10" "19.04" "19.10" "20.04" "20.10" "21.04" "21.10" "22.04" "22.10" "23.04" "23.10" "24.04" "24.10" "25.04" "25.10" "26.04")
RELEASE_EOL=("2019-04-25" "2015-07-23" "2016-02-04" "2016-07-28" "2021-04-21" "2017-07-20" "2018-01-13" "2018-07-19" "2023-04-26" "2019-07-18" "2020-01-23" "2020-07-17" "2025-04-23" "2021-07-22" "2022-01-20" "2022-07-14" "2027-04-21" "2023-07-20" "2024-01-25" "2024-07-11" "2029-05-31" "2025-07-10" "2026-01-15" "2026-07-09" "2031-05-29")
SHELL=/bin/bash
CWD="$(pwd)"
WIP="${CWD}/isorespinner"
REMOVE_WIP=true
ISORESPINNER_LOGFILE="${CWD}/isorespinner.log"
FORCED_MESSAGE=false

trap 'FORCED_EXIT' SIGHUP SIGINT SIGTERM

function DISPLAY_WARNING {
	DISPLAY_TEXT="$1"
	echo "$(basename ${0}): WARNING: ${DISPLAY_TEXT}"
	if [ -f "${ISORESPINNER_LOGFILE}" ]; then
		echo "WARNING: ${DISPLAY_TEXT}" >> "${ISORESPINNER_LOGFILE}" 2> /dev/null
	fi
}

function DISPLAY_MESSAGE {
	DISPLAY_TEXT="$1"
	echo "$(basename ${0}): ${DISPLAY_TEXT}"
	if [ -f "${ISORESPINNER_LOGFILE}" ]; then
		echo "${DISPLAY_TEXT}" >> "${ISORESPINNER_LOGFILE}" 2> /dev/null
	fi
}

function DISPLAY_PROGRESS {
	DISPLAY_TEXT="$1"
	echo "$(basename ${0}): ${DISPLAY_TEXT}"
}

function UMOUNT {
	MOUNT_POINT=$1
	sudo umount -lf ${MOUNT_POINT} > /dev/null 2>&1
	if mountpoint -q ${MOUNT_POINT}; then
		sleep 10
	fi
	sudo umount -lf ${MOUNT_POINT} > /dev/null 2>&1
	if mountpoint -q ${MOUNT_POINT}; then DISPLAY_PROGRESS "$(basename ${0}): Cannot unmount '${MOUNT_POINT}'." && FORCED_EXIT; fi
}

function FORCED_EXIT {
	${FORCED_MESSAGE} && DISPLAY_MESSAGE "Exiting ... ISO not created."
	cd "${CWD}"
	if [ -d "${WIP}" ]; then
		cd "${WIP}"
		UMOUNT mnt
		UMOUNT iso-chroot/dev/pts
		UMOUNT iso-chroot/dev
		UMOUNT iso-chroot/sys
		UMOUNT iso-chroot/proc
		UMOUNT iso-chroot
		for LOOP_DEVICE in ${LOOP_SQUASH} ${LOOP_ISORESPINNER} ${LOOP_ISO}
		do
			UMOUNT ${LOOP_DEVICE}
			sudo losetup -d ${LOOP_DEVICE} > /dev/null 2>&1
		done
		cd "${CWD}"
		UMOUNT "${WIP}"
		${REMOVE_WIP} && sudo rm -rf "${WIP}"
	fi
	sudo rm -f "${CWD}"/.isorespinner.sh.lock
	exit -1
}

function DISPLAY_USAGE {
	echo "Usage: $(basename ${0}) [ -h | -v | --check ]"
	echo "       $(basename ${0}) -i <ISO> [ -w <directory> | -u | -k <kernel> | --dist-upgrade | --upgrade | --interactive | --all | --disk | --debug | ..."
	echo "       $(basename ${0}) ... -b [ GRUB-32 | GRUB-64 ] | -g [ \"\" | \"<kernel boot parameter> ... \" ] | c \"<cmd> ... \" | ..."
	echo "       $(basename ${0}) ... --key \"<repo> ... \" | -r \"<repo> ... \" | -p \"<pkg> ... \" | -l \"<pkg.deb> ... \" | -e \"<pkg> ... \" | -f [ \"<file> | <directory> ... \" ]"
}

function CHECK_WHETHER { for MATCHED_FLAG in "${@:2}"; do [[ "${1}" == "${MATCHED_FLAG}" ]] && return 0; done && return 1; }

function GET_LONG_FLAG { for VALUE in $(seq 0 $((${#LONG_FLAGS[@]}-1))); do [[ "${FLAG:1:1}" == "${LONG_FLAGS[${VALUE}]:0:1}" ]] && LONG_FLAG="--${LONG_FLAGS[${VALUE}]}" && return 0; done; LONG_FLAG="" && return 1; }

function PARSE_CMDLINE_OPTION {
	if [ -n "${README_FLAG}" ]; then
		case ${README_FLAG} in
			"--local-package"|"--file"|"--iso")
				for READLINK_README_ARGUMENT in ${README_ARGUMENT}
				do
					READLINK_README_ARGUMENT=${READLINK_README_ARGUMENT#\"}
					READLINK_README_ARGUMENT=${READLINK_README_ARGUMENT%\"}
					FULL_PATHNAME_README_ARGUMENT+=" $(readlink -f ${READLINK_README_ARGUMENT} 2> /dev/null)"
				done
				if [ "${README_ARGUMENT:0:1}" == '"' ]; then
					README_ARGUMENT='"'${FULL_PATHNAME_README_ARGUMENT:1}'"'
				else
					README_ARGUMENT=${FULL_PATHNAME_README_ARGUMENT:1}
				fi
				FULL_PATHNAME_README_ARGUMENT=""
				;;
		esac
		if [ "${README_FLAG}" != "--work-directory" ]; then
			README_ARGUMENT=${README_ARGUMENT%% }
			if [ -n "${README_ARGUMENT}" ]; then
				README_ARGUMENT=${README_ARGUMENT}
			elif [ "${README_FLAG}" == "--grub" ]; then
				README_ARGUMENT='""'
			fi
			README[${README_ARRAY}]="${README_FLAG} ${README_ARGUMENT}"
			((README_ARRAY++))
		fi
	fi
}

function CHECK_CMDLINE {
	ISORESPINNER_SCRIPT=$(readlink -f ${0})
	ISORESPINNER_COMMAND="$@"
	echo "Script '${0}' (version: ${VERSION}) called with '${ISORESPINNER_COMMAND}' ..." >> ${ISORESPINNER_LOGFILE}
	README[0]="$(basename ${0}) (version: ${VERSION})"
	README_ARRAY=1
	PARSE_ARGUMENT=false
	PART_OF_COMMENT=false
	if [ -f ${WIP} -o -d ${WIP} ]; then
		DISPLAY_MESSAGE "Work directory '$(basename ${WIP})' already exists."
		REMOVE_WIP=false
		FORCED_EXIT
	else
		sudo mkdir ${WIP} > /dev/null 2>&1
	fi
	for README_OPTION in "$@"
	do
		if ! ${PART_OF_COMMENT}; then
			if [ "${README_OPTION:0:1}" == "-" ]; then
				README_FLAG=${README_OPTION}
				if [ "${README_OPTION:0:2}" != "--" ]; then
					FLAG=${README_OPTION}
					GET_LONG_FLAG
					if [ -n "${LONG_FLAG}" ]; then
						README_FLAG=${LONG_FLAG}
					fi
				fi
				if (CHECK_WHETHER "${README_FLAG:2}" "${DOES_NOT_NEED_AN_ARGUMENT[@]}"); then
					README_ARGUMENT=""
					PARSE_CMDLINE_OPTION
					PARSE_ARGUMENT=false
					continue
				fi
				README_ARGUMENT=""
				PARSE_ARGUMENT=true
				continue
			fi
		fi
		if ${PARSE_ARGUMENT}; then
			if [ "${README_OPTION:0:1}" == '"' ]; then
				PART_OF_COMMENT=true
			fi
			if [ "${README_OPTION:$((${#README_OPTION}-1)):1}" == '"' ]; then
				PART_OF_COMMENT=false
			fi
			README_ARGUMENT+="${README_OPTION} "
			if ! ${PART_OF_COMMENT}; then
				PARSE_CMDLINE_OPTION
				PARSE_ARGUMENT=false
			fi
		fi
	done
	if ${PARSE_ARGUMENT}; then
		PARSE_CMDLINE_OPTION
	fi
	UPDATE_INITRAMFS=false
	UPDATE_INITRAMFS_ENVIRONMENT=""
	ALL_LAYERS=false
	INTERACTIVE=false
	DEBUG=false
	I_OPTION=false
	NEED_TO_FETCH_MAINLINE_DEBS=false
	UPDATE_KERNEL=false
	U_OPTION=false
	K_OPTION=false
	PURGE_PACKAGE=false
	APT_PURGE_OPTION="--autoremove"
	E_OPTION=false
	PURGE_ARRAY=0
	ADD_KEY=false
	KEY_OPTION=false
	KEY_ARG=false
	KEY_ARRAY=0
	ADD_REPOSITORY=false
	R_OPTION=false
	REPOSITORY_ARRAY=0
	ADD_PACKAGE=false
	P_OPTION=false
	PACKAGE_ARRAY=0
	ADD_LOCAL_PACKAGE=false
	L_OPTION=false
	LOCAL_PACKAGE_ARRAY=0
	DIST_UPGRADE=false
	UPGRADE=false
	UPGRADE_COMMAND=""
	ADD_FILE=false
	F_OPTION=false
	FILE_ARRAY=0
	ADD_COMMAND=false
	C_OPTION=false
	COMMAND_ARRAY=0
	B_OPTION=false
	BOOT="grub-64"
	ADD_KERNEL_BOOT_PARAMETER=false
	KERNEL_BOOT_PARAMETER=""
	DELETE_KERNEL_BOOT_PARAMETERS=false
	W_OPTION=false
	FLAG_FOUND=false
	ARGUMENT_FOUND=true
	MULTIPLE_ARGUMENTS=false;
	MULTIPLE=""
	EMBEDDED_QUOTE=false
	REQUIRED_SPACE=15 # minimum for RAM based non multi-layer filesystem although only 6 is required for RAM based multi-layer filesystem and disk will add gestimated respun ISO size
	DISK=false
	USING_MEMORY=false
	SYSTEMD_CHECKED=false
	for VALUE in $(seq 0 $((${#LONG_FLAGS[@]}-1)))
	do
		SHORT_FLAGS[${VALUE}]="${LONG_FLAGS[${VALUE}]:0:1}"
	done
	for EACH_OPTION_IN_CMDLINE in $(seq 1 $#)
	do
		OPTION=${@:${EACH_OPTION_IN_CMDLINE}:1}
		if [ -z "${OPTION}" ]; then
			echo "Blank"
			continue
		fi
		# flag
		if ! ${MULTIPLE_ARGUMENTS} && [ "${OPTION:0:1}" == '-' ]; then
			if ! ${ARGUMENT_FOUND}; then
				if [ -z "${LONG_FLAG}" ]; then
					GET_LONG_FLAG
				fi
				if [ "${LONG_FLAG}" == "--key" ]; then
					DISPLAY_MESSAGE "An argument must be specified when using '${LONG_FLAG}'."
				else
					DISPLAY_MESSAGE "An argument must be specified when using '${FLAG}' or '${LONG_FLAG}'."
				fi
				FORCED_EXIT
			elif [ "${OPTION:1:1}" == '-' ] ; then
				if (! CHECK_WHETHER "${OPTION:2}" "${LONG_FLAGS[@]}") ; then
					DISPLAY_MESSAGE "Invalid option '${OPTION}'."
					DISPLAY_USAGE
					rm -f ${ISORESPINNER_LOGFILE}
					FORCED_EXIT
				fi
				SHORT_FLAG="${OPTION:2:1}"
			else
				if (! CHECK_WHETHER "${OPTION:1}" "${SHORT_FLAGS[@]}"); then
					DISPLAY_MESSAGE "Invalid option '${OPTION}'."
					DISPLAY_USAGE
					rm -f ${ISORESPINNER_LOGFILE}
					FORCED_EXIT
				fi
				SHORT_FLAG="${OPTION:1}"
			fi
			FLAG="-${SHORT_FLAG}"
			LONG_FLAG=""
			FLAG_FOUND=true
			ARGUMENT_FOUND=false
			case "${SHORT_FLAG}" in
				"h")
					OPTION_HELP
					;;
				"v")
					OPTION_VERSION
					;;
				"c")	# cOMMAND or cHECK
					if [ "${OPTION}" != "-c" -a "${OPTION}" != "--command" ]; then
						OPTION_VERSION_CHECK
					else
						NEXT_OPTION_IN_CMDLINE=$((EACH_OPTION_IN_CMDLINE+1))
					fi
					;;
				"u")	# uPDATE or uPGRADE
					if [ "${OPTION}" == "--upgrade" ]; then
						LONG_FLAG="--upgrade"
						OPTION_UPGRADE
					else
						OPTION_UPDATE
					fi
					FLAG_FOUND=false
					ARGUMENT_FOUND=true
					;;
				"k")	# kERNEL or kEY
					if [ "${OPTION}" == "--key" ]; then
						LONG_FLAG="--key"
						KEY_OPTION=true
						KEY_ARG=true
					fi
					;;
				"d")	# dEBUG or dIST-UPGRADE or dISK
					if [ "${OPTION}" == "--debug" ]; then
						LONG_FLAG="--debug"
						DEBUG=true
						FLAG_FOUND=false
						ARGUMENT_FOUND=true
					elif [ "${OPTION}" == "--dist-upgrade" ]; then
						OPTION_DIST_UPGRADE
						FLAG_FOUND=false
						ARGUMENT_FOUND=true
					elif [ "${OPTION}" == "--disk" ]; then
						LONG_FLAG="--disk"
						DISK=true
						FLAG_FOUND=false
						ARGUMENT_FOUND=true
					fi
					;;
				"i")	# iNTERACTIVE
					if [ "${OPTION}" == "--interactive" ]; then
						LONG_FLAG="--interactive"
						INTERACTIVE=true
						FLAG_FOUND=false
						ARGUMENT_FOUND=true
					fi
					;;
				"a")	# all
					LONG_FLAG="--all"
					ALL_LAYERS=true
					FLAG_FOUND=false
					ARGUMENT_FOUND=true
					;;
				*)
					NEXT_OPTION_IN_CMDLINE=$((EACH_OPTION_IN_CMDLINE+1))
					;;
			esac
		# argument
		else
			if ! ${MULTIPLE_ARGUMENTS}; then
				# ""
				if [ "${#OPTION}" -eq 0 ] || [ "${OPTION:0:1}" == '"' -a "${OPTION:$((${#OPTION}-1)):1}" == '"' -a "${#OPTION}" -eq 2 ]; then
					if (CHECK_WHETHER "${SHORT_FLAG}" "${NEEDS_AN_ARGUMENT[@]}"); then
						# exception for '-g ""' which is valid
						if [ "${SHORT_FLAG}" == 'g' ]; then
							ARGUMENT_FOUND=true
						else
							ARGUMENT_FOUND=false
							break
						fi
					fi
				# "OPTION"
				elif [ "${OPTION:0:1}" == '"' -a "${OPTION:$((${#OPTION}-1)):1}" == '"' ]; then
					OPTION=${OPTION/#\"/ }
					OPTION=${OPTION/%\"/ }
					ARGUMENT_FOUND=true
				# "OPTION ...
				elif [ "${OPTION:0:1}" == '"' -a "${OPTION:$((${#OPTION}-1)):1}" != '"' ]; then
					MULTIPLE_ARGUMENTS=true;
					MULTIPLE=${OPTION:1:${#OPTION}}
				else
					ARGUMENT_FOUND=true
				fi
			else
				# ... "OPTION" ...
				if [ "${OPTION:0:1}" == '"' -a "${OPTION:$((${#OPTION}-2)):1}" != '"' -a "${OPTION:$((${#OPTION}-1)):1}" == '"' ]; then
					MULTIPLE+=" ${OPTION}"
				# ... "OPTION ...
				elif [ "${OPTION:0:1}" == '"' -a "${OPTION:$((${#OPTION}-1)):1}" != '"' ]; then
					EMBEDDED_QUOTE=true
					MULTIPLE+=" ${OPTION}"
				# ... OPTION" ...
				elif ${EMBEDDED_QUOTE} && [ "${OPTION:0:1}" != '"' -a "${OPTION:$((${#OPTION}-2)):1}" != '"' -a "${OPTION:$((${#OPTION}-1)):1}" == '"' ]; then
					EMBEDDED_QUOTE=false
					MULTIPLE+=" ${OPTION}"
				# ... OPTION"
				elif ! ${EMBEDDED_QUOTE} && [ "${OPTION:0:1}" != '"' -a "${OPTION:$((${#OPTION}-2)):1}" != '"' -a "${OPTION:$((${#OPTION}-1)):1}" == '"' ]; then
					MULTIPLE+=" ${OPTION:0:$((${#OPTION}-1))}"
					MULTIPLE_ARGUMENTS=false
					ARGUMENT_FOUND=true
					OPTION=${MULTIPLE}
				# ... OPTION""
				elif ${EMBEDDED_QUOTE} && [ "${OPTION:0:1}" != '"' -a "${OPTION:$((${#OPTION}-2)):1}" == '"' -a "${OPTION:$((${#OPTION}-1)):1}" == '"' ]; then
					MULTIPLE+=" ${OPTION:0:$((${#OPTION}-1))}"
					EMBEDDED_QUOTE=false
					MULTIPLE_ARGUMENTS=false
					ARGUMENT_FOUND=true
					OPTION=${MULTIPLE}
				# ... "OPTION"""
				elif ${EMBEDDED_QUOTE} && [ "${OPTION:0:1}" == '"' -a "${OPTION:$((${#OPTION}-2)):1}" == '"' -a "${OPTION:$((${#OPTION}-1)):1}" == '"' ]; then
					MULTIPLE+=" ${OPTION:0:$((${#OPTION}-1))}"
					EMBEDDED_QUOTE=false
					MULTIPLE_ARGUMENTS=false
					ARGUMENT_FOUND=true
					OPTION=${MULTIPLE}
				# ... "OPTION""
				elif ! ${EMBEDDED_QUOTE} && [ "${OPTION:0:1}" == '"' -a "${OPTION:$((${#OPTION}-2)):1}" == '"' -a "${OPTION:$((${#OPTION}-1)):1}" == '"' ]; then
					MULTIPLE+=" ${OPTION:0:$((${#OPTION}-1))}"
					MULTIPLE_ARGUMENTS=false
					ARGUMENT_FOUND=true
					OPTION=${MULTIPLE}
				# ... OPTION ...
				else
					MULTIPLE+=" ${OPTION}"
				fi
			fi
			if ! ${MULTIPLE_ARGUMENTS}; then
				if ! ${FLAG_FOUND} || ! (CHECK_WHETHER "${SHORT_FLAG}" "${NEEDS_AN_ARGUMENT[@]}"); then
					DISPLAY_MESSAGE "Option not specified for '${OPTION}'."
					FORCED_EXIT
				fi
				case "${FLAG}" in
					"-k")
						if ${KEY_ARG}; then
							LONG_FLAG="key"
							KEYS[${KEY_ARRAY}]="${OPTION}"
							((KEY_ARRAY++))
							KEY_ARG=false
						else
							LONG_FLAG="kernel"
							MAINLINE_BRANCH="${OPTION}"
							OPTION_KERNEL
						fi
						;;
					"-r")
						LONG_FLAG="repository"
						REPOSITORIES[${REPOSITORY_ARRAY}]="${OPTION}"
						((REPOSITORY_ARRAY++))
						R_OPTION=true
						;;
					"-e")
						LONG_FLAG="erase"
						PURGE_PACKAGES[${PURGE_ARRAY}]="${OPTION}"
						((PURGE_ARRAY++))
						E_OPTION=true
						;;
					"-p")
						LONG_FLAG="package"
						PACKAGES[${PACKAGE_ARRAY}]="${OPTION}"
						((PACKAGE_ARRAY++))
						P_OPTION=true
						;;
					"-l")
						LONG_FLAG="local-package"
						LOCAL_PACKAGES[${LOCAL_PACKAGE_ARRAY}]="${OPTION}"
						((LOCAL_PACKAGE_ARRAY++))
						L_OPTION=true
						;;
					"-f")
						LONG_FLAG="file"
						FILES[${FILE_ARRAY}]="${OPTION}"
						((FILE_ARRAY++))
						F_OPTION=true
						;;
					"-b")
						LONG_FLAG="boot"
						BOOT="${OPTION}"
						OPTION_BOOT
						;;
					"-i")
						LONG_FLAG="iso"
						ISO="${OPTION}"
						OPTION_ISO
						;;
					"-w")
						LONG_FLAG="work-directory"
						WORK_DIRECTORY="${OPTION}"
						OPTION_WORK
						;;
					"-c")
						LONG_FLAG="command"
						COMMANDS[${COMMAND_ARRAY}]="${OPTION}"
						((COMMAND_ARRAY++))
						C_OPTION=true
						;;
					"-g")
						LONG_FLAG="grub"
						if [ "${OPTION:0:1}" == " " ]; then
							OPTION="${OPTION# }"
						fi
						if [ "${OPTION: -1}" == " " ]; then
							OPTION="${OPTION% }"
						fi
						if [ -z "${OPTION}" -o "${OPTION}" == '""' ]; then
							DELETE_KERNEL_BOOT_PARAMETERS=true
						else
							ADD_KERNEL_BOOT_PARAMETER=true
							KERNEL_BOOT_PARAMETER="${KERNEL_BOOT_PARAMETER} ${OPTION}"
						fi
						;;
					*)
						DISPLAY_MESSAGE "Unknown option '${FLAG}'."
						FORCED_EXIT
						;;
				esac
				FLAG_FOUND=false
			fi
		fi
	done
	if ! ${ARGUMENT_FOUND}; then
		if [ -z "${LONG_FLAG}" ]; then
			GET_LONG_FLAG
		fi
		if [ "${LONG_FLAG}" == "--key" ]; then
			DISPLAY_MESSAGE "An argument must be specified when using '${LONG_FLAG}'."
		else
			DISPLAY_MESSAGE "An argument must be specified when using '${FLAG}' or '${LONG_FLAG}'."
		fi
		FORCED_EXIT
	fi
	if [ -z "${ISO}" ]; then
		DISPLAY_MESSAGE "An ISO must be specified using '-i' or '--iso' option."
		FORCED_EXIT
	fi
}

function PROCESS_CMDLINE {
	${W_OPTION} && \
		echo "Work directory '${WORK_DIRECTORY}/isorespinner' used ..." >> ${ISORESPINNER_LOGFILE} \
		|| (${USING_MEMORY} && \
		echo "$(basename ${0}): Running in RAM ..." && \
		echo "RAM work directory '$(basename ${WIP})' used ..." >> ${ISORESPINNER_LOGFILE} \
		||	echo "Work directory '$(basename ${WIP})' used ..." >> ${ISORESPINNER_LOGFILE})
	${C_OPTION} && PROCESS_C_OPTION
	${F_OPTION} && PROCESS_F_OPTION
	${L_OPTION} && PROCESS_L_OPTION
	${R_OPTION} && PROCESS_R_OPTION
	${KEY_OPTION} && PROCESS_KEY_OPTION
	${E_OPTION} && PROCESS_E_OPTION
	${P_OPTION} && PROCESS_P_OPTION
	${U_OPTION} && PROCESS_U_OPTION
	${K_OPTION} && PROCESS_K_OPTION
	if ${UPDATE_KERNEL}; then
		NEED_TO_FETCH_MAINLINE_DEBS=true
		LINUXIUM_ISO="linuxium-${MAINLINE_BRANCH}-$(basename ${ISO})"
	else
		LINUXIUM_ISO="linuxium-$(basename ${ISO})"
	fi
	if [ -z "${WORK_DIRECTORY}" -a -f ${LINUXIUM_ISO} ]; then
		DISPLAY_MESSAGE "Respun ISO '${LINUXIUM_ISO}' already exists."
		FORCED_EXIT
	elif [ -f ${WORK_DIRECTORY}/${LINUXIUM_ISO} ]; then
		DISPLAY_MESSAGE "Respun ISO '${WORK_DIRECTORY}/${LINUXIUM_ISO}' already exists."
		FORCED_EXIT
	fi
	if ${ADD_KERNEL_BOOT_PARAMETER}; then
		KERNEL_BOOT_PARAMETER="${KERNEL_BOOT_PARAMETER:1}"
	fi
	if [ "${BOOT}" == "grub-32" ]; then
		GRUB_32=true
	else
		GRUB_32=false
	fi
}

function CHECK_FOR_EXCLUSIVITY {
	if [ -f .isorespinner.sh.lock ]; then
		echo "$(basename ${0}): Lock file exists ... wait for running instance of isorespinner.sh to complete or remove '.isorespinner.sh.lock' and restart."
		exit -1
	else
		sudo touch .isorespinner.sh.lock
		export LC_ALL=C
		if [[ "${CWD}" =~ " " ]]; then
			echo "$(basename ${0}): Current directory '${CWD}' must not include a space in the name."
			FORCED_EXIT
		fi
		if [ -d ${ISORESPINNER_LOGFILE} ]; then
			echo "$(basename ${0}): Directory '$(basename ${ISORESPINNER_LOGFILE})' already exists ... cannot create logfile."
			FORCED_EXIT
		fi
		sudo rm -f ${ISORESPINNER_LOGFILE}
		if ! $(touch ${ISORESPINNER_LOGFILE} > /dev/null 2>&1); then
			echo "$(basename ${0}): Cannot create logfile '$(basename ${ISORESPINNER_LOGFILE})'."
			FORCED_EXIT
		fi
	fi
}

function CHECK_PACKAGE_DEPENDENCIES {
	[ "$(uname -m)" != "x86_64" ] && echo "$(basename ${0}): This script can only be run on a 64-bit (amd64 or x86_64) OS." && exit
	[ ! $(sudo bash -c "command -v bc") ] && echo "$(basename ${0}): Please ensure package 'bc' or equivalent for your distro is installed." && exit
	[ ! $(sudo bash -c "command -v losetup") ] && echo "$(basename ${0}): Please ensure package 'klibc-utils' or equivalent for your distro is installed." && exit
	[ ! $(sudo bash -c "command -v ip") ] && echo "$(basename ${0}): Please ensure package 'iproute2' or equivalent for your distro is installed." && exit
	[ ! $(sudo bash -c "command -v isoinfo") ] && echo "$(basename ${0}): Please ensure package 'genisoimage' or equivalent for your distro is installed." && exit
	[ ! $(sudo bash -c "command -v mkdosfs") ] && echo "$(basename ${0}): Please ensure package 'dosfstools' or equivalent for your distro is installed." && exit
	[ ! $(sudo bash -c "command -v mksquashfs") ] && echo "$(basename ${0}): Please ensure package 'squashfs-tools' or equivalent for your distro is installed." && exit
	[ ! $(sudo bash -c "command -v rsync") ] && echo "$(basename ${0}): Please ensure package 'rsync' or equivalent for your distro is installed." && exit
	[ ! $(sudo bash -c "command -v unsquashfs") ] && echo "$(basename ${0}): Please ensure package 'squashfs-tools' or equivalent for your distro is installed." && exit
	[ ! $(sudo bash -c "command -v unzip") ] && echo "$(basename ${0}): Please ensure package 'unzip' or equivalent for your distro is installed." && exit
	[ ! $(sudo bash -c "command -v wget") ] && echo "$(basename ${0}): Please ensure package 'wget' or equivalent for your distro is installed." && exit
	[ ! $(sudo bash -c "command -v xargs") ] && echo "$(basename ${0}): Please ensure package 'findutils' or equivalent for your distro is installed." && exit
	[ ! $(sudo bash -c "command -v xorriso") ] && echo "$(basename ${0}): Please ensure package 'xorriso' or equivalent for your distro is installed." && exit
	[ ! $(sudo bash -c "command -v script") ] && echo "$(basename ${0}): Please ensure package 'bsdutils' or equivalent for your distro is installed." && exit
	# backward compatibility
	# [ ! $(sudo bash -c "command -v 7z") ] && echo "$(basename ${0}): Please ensure package 'p7zip-full' or equivalent for your distro is installed." && exit
	# [ ! $(sudo bash -c "command -v lz4") ] && echo "$(basename ${0}): Please ensure package 'liblz4-tool' or equivalent for your distro is installed." && exit
	# [ ! $(sudo bash -c "command -v zstd") ] && echo "$(basename ${0}): Please ensure package 'zstd' or equivalent for your distro is installed." && exit
}

function CHECK_FOR_SPACE {
	FREE_MEMORY=$(echo $(grep MemFree /proc/meminfo | awk '{print $2}') / 1024 / 1024 | bc -l)
	ROUNDED_FREE_MEMORY=$(printf "%.0f\n" ${FREE_MEMORY})
	DISPLAY_FREE_MEMORY=$(printf "%.1f\n" ${FREE_MEMORY})
	# assume up to 10% increase after respinning
	POTENTIAL_SIZE_OF_RESPUN_ISO=$(stat --format="%s*1.1/1024/1024/1024+0.5" ${ISO} | bc -l)
	ROUNDED_POTENTIAL_SIZE_OF_RESPUN_ISO=$(printf "%.0f\n" ${POTENTIAL_SIZE_OF_RESPUN_ISO})
	REQUIRED_DISK_SPACE=$(echo $((${REQUIRED_SPACE}+${ROUNDED_POTENTIAL_SIZE_OF_RESPUN_ISO})))
	if ${DISK} || [ ${ROUNDED_FREE_MEMORY} -lt "${REQUIRED_SPACE}" ]; then
		! ${DISK} && DISPLAY_WARNING "Insufficient memory (only ${DISPLAY_FREE_MEMORY}GB free compared to required minimum of ${REQUIRED_SPACE}GB) so checking disk space availability ..."
		FREE_SPACE=$(stat -f --format="%a*%S/1024/1024/1024" ${WIP} | bc -l)
		ROUNDED_FREE_SPACE=$(printf "%.0f\n" ${FREE_SPACE})
		DISPLAY_FREE_SPACE=$(printf "%.1f\n" ${FREE_SPACE})
		if [ "${ROUNDED_FREE_SPACE}" -lt ${REQUIRED_DISK_SPACE} ]; then
			DISPLAY_MESSAGE "Insufficient disk space ... there is only ${DISPLAY_FREE_SPACE}GB free and at least ${REQUIRED_DISK_SPACE}GB will be required."
			FORCED_EXIT
		fi
	else
		FREE_SPACE=$(stat -f --format="%a*%S/1024/1024/1024" ${WIP} | bc -l)
		ROUNDED_FREE_SPACE=$(printf "%.0f\n" ${FREE_SPACE})
		DISPLAY_FREE_SPACE=$(printf "%.1f\n" ${FREE_SPACE})
		if [ "${ROUNDED_FREE_SPACE}" -lt ${ROUNDED_POTENTIAL_SIZE_OF_RESPUN_ISO} ]; then
			DISPLAY_MESSAGE "Insufficient disk space ... there is only ${DISPLAY_FREE_SPACE}GB free and at least ${ROUNDED_POTENTIAL_SIZE_OF_RESPUN_ISO}GB will be required."
			FORCED_EXIT
		fi
		sudo mount -t tmpfs -o size=${REQUIRED_SPACE}G tmpfs ${WIP}
		USING_MEMORY=true
	fi
}

function CHECK_USED_MEMORY {
	FINAL_FREE_MEMORY=$(echo $(grep MemFree /proc/meminfo | awk '{print $2}') / 1024 / 1024 | bc -l)
	ROUNDED_FINAL_FREE_MEMORY=$(printf "%.0f\n" ${FINAL_FREE_MEMORY})
	USED_FREE_MEMORY=$(echo ${ROUNDED_FREE_MEMORY} - ${ROUNDED_FINAL_FREE_MEMORY} | bc)
	if [ ${USED_FREE_MEMORY} -gt ${REQUIRED_SPACE} ]; then
		echo "$(basename ${0}): As a result of running in RAM the 'free' memory is now low with only ${ROUNDED_FINAL_FREE_MEMORY}GB available."
		echo "$(basename ${0}): Run 'sudo sysctl -w vm.drop_caches=3' to release the buffers/cached memory."
	elif [ ${USED_FREE_MEMORY} -lt 0 ]; then
		echo "$(basename ${0}): After running in RAM ${USED_FREE_MEMORY}GB of buffers/cached memory was released and now ${ROUNDED_FINAL_FREE_MEMORY}GB is available."
	else
		echo "$(basename ${0}): As a result of running in RAM ${USED_FREE_MEMORY}GB of buffers/cached memory was used leaving ${ROUNDED_FINAL_FREE_MEMORY}GB available."
	fi
}

function CHECK_INTERNET_ACCESS {
	if ( ! ping -q -w 1 -c 1 ubuntu.com > /dev/null 2>&1 ); then
		DISPLAY_MESSAGE "Access to the internet is required for downloading files."
		FORCED_EXIT
	fi
}

function CHECK_FOR_KERNEL_DUPLICATION {
	if ${U_OPTION}; then
		DISPLAY_MESSAGE "Kernel update to latest version already specified using '-u' or '--update' option."
		FORCED_EXIT
	elif ${K_OPTION}; then
		DISPLAY_MESSAGE "Kernel already specified using '-k' or '--kernel' option."
		FORCED_EXIT
	fi
}

function GET_MAINLINE_INDEX {
	if [ ! -f ${WIP}/mainline_index.html ]; then
		sudo wget --timeout=10 "${MAINLINE_URL}/?C=N;O=D" -qO ${WIP}/mainline_index.html
		if [ ! -f ${WIP}/mainline_index.html ]; then
			DISPLAY_MESSAGE "Cannot get list of available mainline kernels ... check your internet connection and try again."
			FORCED_EXIT
		fi
	fi
}

function OPTION_HELP {
	if [ "${NUMBER_OF_ARGUMENTS}" != 1 ]; then
		DISPLAY_MESSAGE "Invalid invocation."
	fi
	DISPLAY_USAGE
	rm -f ${ISORESPINNER_LOGFILE}
	FORCED_EXIT
}

function OPTION_VERSION {
	if [ "${NUMBER_OF_ARGUMENTS}" != 1 ]; then
		DISPLAY_MESSAGE "Invalid invocation."
		DISPLAY_USAGE
		rm -f ${ISORESPINNER_LOGFILE}
		FORCED_EXIT
	else
		DISPLAY_MESSAGE "Version: ${VERSION}"
		rm -f ${ISORESPINNER_LOGFILE}
		FORCED_EXIT
	fi
}

function OPTION_VERSION_CHECK {
	if [ "${NUMBER_OF_ARGUMENTS}" != 1 ]; then
		DISPLAY_MESSAGE "Invalid invocation."
		DISPLAY_USAGE
		rm -f ${ISORESPINNER_LOGFILE}
		FORCED_EXIT
	fi
	if ( ! ping -q -w 1 -c 1 ubuntu.com > /dev/null 2>&1 ); then
		DISPLAY_MESSAGE "Access to the internet is required for checking the version."
		rm -f ${ISORESPINNER_LOGFILE}
		FORCED_EXIT
	fi
	NEW_VERSION="$(sudo wget -qO- "https://drive.google.com/uc?export=download&id=$(sudo wget -qO- http://url.linuxium.com.au/isorespinner_sh_version | grep continue=https://drive.google.com | sed 's?.*continue=https://drive.google.com/file/d/??' | sed 's?/edit.*??')")"
	if [ -z "${NEW_VERSION}" ]; then
		DISPLAY_MESSAGE "Version: ${VERSION} and maybe the latest version."
	elif [[ "${VERSION}" < "${NEW_VERSION}" ]]; then
		DISPLAY_MESSAGE "Version: ${VERSION} should be upgraded as ${NEW_VERSION} is the latest version."
	else
		DISPLAY_MESSAGE "Version: ${VERSION} is the latest version."
	fi
	rm -f ${ISORESPINNER_LOGFILE}
	FORCED_EXIT
}

function OPTION_DIST_UPGRADE {
	if ${UPGRADE}; then
		DISPLAY_MESSAGE "Upgrade already specified using '--upgrade' option."
		FORCED_EXIT
	fi
	DIST_UPGRADE=true
	UPGRADE_COMMAND="dist-upgrade"
}

function OPTION_UPGRADE {
	if ${DIST_UPGRADE}; then
		DISPLAY_MESSAGE "Dist-upgrade already specified using '--dist-upgrade' option."
		FORCED_EXIT
	fi
	UPGRADE=true
	UPGRADE_COMMAND="upgrade"
}

function OPTION_UPDATE {
	CHECK_FOR_KERNEL_DUPLICATION
	U_OPTION=true
}

function PROCESS_U_OPTION {
	GET_MAINLINE_INDEX
	MAINLINE_BRANCH=$(sed -n '/alt=\"\[DIR\]\"/s/^.*href="\([^/]*\).*/\1/p' ${WIP}/mainline_index.html | head -1)
	sudo rm -f ${WIP}/mainline_index.html
	UPDATE_KERNEL=true
}

function OPTION_KERNEL {
	CHECK_FOR_KERNEL_DUPLICATION
	if [ -z "${MAINLINE_BRANCH}" ]; then
		DISPLAY_MESSAGE "A kernel must be specified when using '-k' or '--kernel' option."
		FORCED_EXIT
	fi
	K_OPTION=true
}

function PROCESS_K_OPTION {
	GET_MAINLINE_INDEX
	if ! $(echo $(sed -n '/alt=\"\[DIR\]\"/s/^.*href="\([^/]*\).*/\1/p' ${WIP}/mainline_index.html) | egrep -q "^${MAINLINE_BRANCH} | ${MAINLINE_BRANCH} | ${MAINLINE_BRANCH}$"); then
		DISPLAY_MESSAGE "Kernel '${MAINLINE_BRANCH}' not found in '${MAINLINE_URL}'."
		FORCED_EXIT
	else
		sudo rm -f ${WIP}/mainline_index.html
	fi
	if ${K_OPTION}; then
		if [ "${MAINLINE_BRANCH:0:1}" == 'd' -o "${MAINLINE_BRANCH:0:1}" == 'l' ]; then
			CURRENT="/current"
		elif [ "${MAINLINE_BRANCH:0:1}" == 'v' ]; then
			CURRENT=""
		elif [ "${MAINLINE_BRANCH}" == "native" ]; then
			DISPLAY_MESSAGE "Kernel '${MAINLINE_BRANCH}' is not supported."
			FORCED_EXIT
		fi
	fi
	UPDATE_KERNEL=true
}

function PROCESS_KEY_OPTION {
	ADD_KEY=true
}

function PROCESS_R_OPTION {
	ADD_REPOSITORY=true
}

function PROCESS_E_OPTION {
	PURGE_PACKAGE=true
}

function PROCESS_P_OPTION {
	ADD_PACKAGE=true
}

function PROCESS_L_OPTION {
	for LOCAL_PACKAGE_ARRAY in $(seq 0 $((${#LOCAL_PACKAGES[@]}-1)))
	do
		FULLNAME_LOCAL_PACKAGES[${LOCAL_PACKAGE_ARRAY}]=""
		BASENAME_LOCAL_PACKAGES[${LOCAL_PACKAGE_ARRAY}]=""
		for PACKAGE in ${LOCAL_PACKAGES[${LOCAL_PACKAGE_ARRAY}]}
		do
			if [ ! -f ${PACKAGE} ]; then
				DISPLAY_MESSAGE "Local package '${PACKAGE}' not found."
				FORCED_EXIT
			fi
			if [ "${PACKAGE##*.}" != "deb" ] && [ "$(file ${PACKAGE} | sed 's/.*: //' | sed 's/package.*/package/')" != "Debian binary package" ]; then
				DISPLAY_MESSAGE "Local package '${PACKAGE}' is not a Debian binary package."
				FORCED_EXIT
			fi
			FULLNAME_LOCAL_PACKAGES[${LOCAL_PACKAGE_ARRAY}]+=" $(readlink -f ${PACKAGE})"
			BASENAME_LOCAL_PACKAGES[${LOCAL_PACKAGE_ARRAY}]+=" ./$(basename $(readlink -f ${PACKAGE}))"
		done
		FULLNAME_LOCAL_PACKAGES[${LOCAL_PACKAGE_ARRAY}]="${FULLNAME_LOCAL_PACKAGES[${LOCAL_PACKAGE_ARRAY}]:1}"
		BASENAME_LOCAL_PACKAGES[${LOCAL_PACKAGE_ARRAY}]="${BASENAME_LOCAL_PACKAGES[${LOCAL_PACKAGE_ARRAY}]:1}"
		((LOCAL_PACKAGE_ARRAY++))
	done
	ADD_LOCAL_PACKAGE=true
}

function PROCESS_F_OPTION {
	for FILE_ARRAY in $(seq 0 $((${#FILES[@]}-1)))
	do
		FULLNAME_ADDITIONAL_FILES[${FILE_ARRAY}]=""
		for ADDITIONAL_FILE in ${FILES[${FILE_ARRAY}]}
		do
			if [ ! -e ${ADDITIONAL_FILE} ]; then
				DISPLAY_MESSAGE "File '${ADDITIONAL_FILE}' not found."
				FORCED_EXIT
			elif [ ! -f ${ADDITIONAL_FILE} -a ! -d ${ADDITIONAL_FILE} ]; then
				DISPLAY_MESSAGE "File '${ADDITIONAL_FILE}' incorrect file type."
				FORCED_EXIT
			fi
			FULLNAME_ADDITIONAL_FILES[${FILE_ARRAY}]+=" $(readlink -f ${ADDITIONAL_FILE}) "
		done
		FULLNAME_ADDITIONAL_FILES[${FILE_ARRAY}]="${FULLNAME_ADDITIONAL_FILES[${FILE_ARRAY}]:1}"
		((FILE_ARRAY++))
	done
	ADD_FILE=true
}

function OPTION_BOOT {
	BOOT=${BOOT,,}
	if ${B_OPTION}; then
		DISPLAY_MESSAGE "Boot option already specified using '-b' or '--boot'."
		FORCED_EXIT
	fi
	if [ "${BOOT}" != "grub-32" -a "${BOOT}" != "grub-64" ]; then
		DISPLAY_MESSAGE "Either 'GRUB-32' or 'GRUB-64' must be specified when using '-b' or '--boot' option."
		FORCED_EXIT
	fi
	B_OPTION=true
}

function PROCESS_C_OPTION {
	ADD_COMMAND=true
}

function SUPPORTED { for OS in "${@:2}"; do [[ "${OS}" == "${ISO_DISTRO}" ]] && return 0; done && return 1; }

function OPTION_ISO {
	if ${I_OPTION}; then
		DISPLAY_MESSAGE "ISO already specified using '-i' or '--iso' option."
		FORCED_EXIT
	fi
	if [ -z "${ISO}" ]; then
		DISPLAY_MESSAGE "An ISO must be specified using '-i' or '--iso' option."
		DISPLAY_USAGE
		FORCED_EXIT
	fi
	if [ ! -f "${ISO}" ]; then
		DISPLAY_MESSAGE "Cannot find ISO '${ISO}'."
		FORCED_EXIT
	fi
	ISO=$(readlink -f ${ISO})
	ISO_VOLID=$(isoinfo -d -i ${ISO} 2> /dev/null | grep '^Volume id:') && ISO_VOLID=${ISO_VOLID##Volume id: }
	DISTRO_POINT_RELEASE=$(echo ${ISO_VOLID} | awk '{print $2'})
	ISO_DISTRO=${ISO_VOLID%% *}
	[ "${ISO_DISTRO}" == "Linux" ] && ISO_DISTRO=${ISO_VOLID#Linux } && ISO_DISTRO=${ISO_DISTRO%% *}
	if ( ! SUPPORTED "${ISO_DISTRO}" "${SUPPORTED_OS[@]}" ); then
		DISPLAY_MESSAGE "'$(basename ${ISO})' must be an Ubuntu, Ubuntu Unity, Kubuntu, Lubuntu, Ubuntu Budgie, Ubuntu GNOME, Ubuntu MATE, Xubuntu or Linux Mint desktop ISO."
		FORCED_EXIT
	fi
	DISTRO_PACKAGES="Packages.gz"
	ZIP_COMMAND="gzip"
	PRESEED_SEED="${ISO_DISTRO,,}.seed"
	case "${ISO_DISTRO}" in
		"Ubuntu"|"Ubuntu-Unity"|"Kubuntu"|"Lubuntu"|"Ubuntu-Budgie"|"Ubuntu-GNOME"|"Ubuntu-MATE"|"Xubuntu")
			KERNEL_TYPE="generic"
			;;
		"Mint")
			KERNEL_TYPE="generic"
			PRESEED_SEED="linuxmint.seed"
			;;
		*)
			DISPLAY_MESSAGE "'${ISO_DISTRO}' unknown."
			FORCED_EXIT
			;;
	esac
	ISO_SQUASHFS_DIRECTORY=casper
	FILESYSTEM_FILES=manifest
	I_OPTION=true
}

function OPTION_WORK {
	if ${W_OPTION}; then
		DISPLAY_MESSAGE "Work directory already specified using '-w' or '--work-directory' option."
		FORCED_EXIT
	fi
 	WORK_DIRECTORY="${WORK_DIRECTORY## }"
 	WORK_DIRECTORY="${WORK_DIRECTORY%% }"
	if [[ "${WORK_DIRECTORY}" =~ " " ]]; then
		DISPLAY_MESSAGE "Work directory '${WORK_DIRECTORY}' must not include a space in the name."
		FORCED_EXIT
	fi
	if [ ! -d ${WORK_DIRECTORY} ]; then
		DISPLAY_MESSAGE "Cannot find work directory '${WORK_DIRECTORY}'."
		FORCED_EXIT
	fi
	sudo rm -rf ${WIP}
	WIP=$(readlink -f ${WORK_DIRECTORY}/isorespinner)
	if [ -f ${WIP} -o -d ${WIP} ]; then
		DISPLAY_MESSAGE "Work directory '${WORK_DIRECTORY}/isorespinner' already exists."
		REMOVE_WIP=false
		FORCED_EXIT
	else
		sudo mkdir ${WIP} > /dev/null 2>&1
	fi
	FREE_SPACE=$(stat -f --format="%a*%S/1024/1024/1024" ${WIP} | bc -l)
	ROUNDED_FREE_SPACE=$(printf "%.0f\n" ${FREE_SPACE})
	DISPLAY_FREE_SPACE=$(printf "%.1f\n" ${FREE_SPACE})
	# assume up to 10% increase after respinning
	POTENTIAL_SIZE_OF_RESPUN_ISO=$(stat --format="%s*1.1/1024/1024/1024+0.5" ${ISO} | bc -l)
	ROUNDED_POTENTIAL_SIZE_OF_RESPUN_ISO=$(printf "%.0f\n" ${POTENTIAL_SIZE_OF_RESPUN_ISO})
	REQUIRED_DISK_SPACE=$(echo $((${REQUIRED_SPACE}+${ROUNDED_POTENTIAL_SIZE_OF_RESPUN_ISO})))
	if [ "${ROUNDED_FREE_SPACE}" -lt ${REQUIRED_DISK_SPACE} ]; then
		DISPLAY_MESSAGE "Insufficient disk space ... there is only ${DISPLAY_FREE_SPACE}GB free and at least ${REQUIRED_DISK_SPACE}GB will be required."
		FORCED_EXIT
	fi
	W_OPTION=true
}

function GET_RELEASE_EOL { for NUMBER in $(seq 0 $((${#RELEASE_VERSION[@]}-1))); do [[ "${1}" == "${RELEASE_VERSION[${NUMBER}]}" ]] && DISTRO_EOL="${RELEASE_EOL[${NUMBER}]}" && return 0; done; DISTRO_EOL="" && return 1; }

function CODENAME_TO_RELEASE { for NAME in $(seq 0 $((${#RELEASE_CODENAME[@]}-1))); do [[ "${1}" == "${RELEASE_CODENAME[${NAME}]}" ]] && DISTRO_RELEASE="${RELEASE_VERSION[${NAME}]}" && return 0; done; DISTRO_RELEASE="" && return 1; }

function EXTRACT_ISO_DIRECTORY_STRUCTURE {
	DISPLAY_PROGRESS "Extracting ISO ..."
	cd ${WIP}
	# mount iso
	sudo losetup -f > /dev/null 2>&1 || DISPLAY_MESSAGE "No free loop devices."
	sudo losetup -f > /dev/null 2>&1 || FORCED_EXIT
	LOOP_ISO=$(sudo losetup -f)
	sudo losetup ${LOOP_ISO} ${ISO}
	sudo mkdir iso
	sudo mount ${LOOP_ISO} iso 2> /dev/null
	SUCCESSFULLY_MOUNTED=$?
	if [ ${SUCCESSFULLY_MOUNTED} != 0 ]; then
		DISPLAY_MESSAGE "Cannot mount ISO '${ISO}'."
		FORCED_EXIT
	# include specific exception for Ubuntu-Unity ISO
	elif [ ! -d iso/.disk -o ! -d iso/${ISO_SQUASHFS_DIRECTORY} -o ! iso/EFI -o ! -d iso/boot/grub -o ! -d iso/dists -o ! -d iso/pool -o \( ! -d iso/preseed -a "${ISO_DISTRO}" != "Ubuntu-Unity" \) ]; then
		DISPLAY_MESSAGE "ISO structure not compatible with an Ubuntu, Ubuntu Unity, Kubuntu, Lubuntu, Ubuntu Budgie, Ubuntu GNOME, Ubuntu MATE, Xubuntu or Linux Mint desktop ISO."
		FORCED_EXIT
	elif ! $(sudo grep -sqm1 amd64 iso/.disk/info); then
		DISPLAY_MESSAGE "ISO '${ISO}' is not a 64-bit (amd64 or x86_64) ISO."
		FORCED_EXIT
	elif [ ! -f iso/${ISO_SQUASHFS_DIRECTORY}/filesystem.squashfs -a ! -f iso/${ISO_SQUASHFS_DIRECTORY}/$(sed -n '/^menuentry ".*Ubuntu" {/,/^}/p' iso/boot/grub/grub.cfg | grep layerfs-path= | sed 's/.*layerfs-path=\([^ ]*\).*/\1/') -a ! -f iso/${ISO_SQUASHFS_DIRECTORY}/minimal.squashfs -a ! -f iso/${ISO_SQUASHFS_DIRECTORY}/minimal.standard.squashfs -a ! -f iso/${ISO_SQUASHFS_DIRECTORY}/minimal.standard.live.squashfs ]; then
		DISPLAY_MESSAGE "ISO '${ISO}' does not contain a 'squashfs' file system."
		FORCED_EXIT
	fi
	# extract iso directory structure from iso
	sudo rm -rf iso-directory-structure
	sudo rm -f .rsync.log
	sudo rsync -a iso/ iso-directory-structure 2> /dev/null | sudo tee .rsync.log > /dev/null
	if [ -s .rsync.log ]; then
		DISPLAY_MESSAGE "The following issues were encountered: "
		sudo cat .rsync.log | tee -a ${ISORESPINNER_LOGFILE}
		FORCED_EXIT
	fi
	sudo rm -f .rsync.log
	DISTRO_CODENAME=$(basename "$(find ${WIP}/iso-directory-structure/dists -maxdepth 1 -type d 2> /dev/null | sed 1d)")
	if [ -z "${DISTRO_CODENAME}" ]; then
		DISPLAY_MESSAGE "Cannot determine distro codename."
		FORCED_EXIT
	fi
	CODENAME_TO_RELEASE ${DISTRO_CODENAME} # returns DISTRO_RELEASE
	if ! GET_RELEASE_EOL ${DISTRO_RELEASE}; then
		DISPLAY_MESSAGE "Cannot determine EOL for ISO."
		FORCED_EXIT
	fi
	DISTRO_RELEASE_NUMBER=$(echo "${DISTRO_RELEASE}" | tr -d '.')
	if [ "${DISTRO_RELEASE_NUMBER}" -ge 2010 ]; then NEW_UBUNTU_LAYOUT=true; fi
	if [[ $((($(date -d "${DISTRO_EOL}" +%s)-$(date +%s))/60/60/24)) -lt 0 ]]; then
		DISPLAY_WARNING "Ubuntu ${DISTRO_RELEASE} is EOL; continuing with archived packages."
	fi
	# Initramfs compression changed to zstd starting with Ubuntu 21.10.
	if [ "${DISTRO_RELEASE_NUMBER}" -ge 2110 ]; then
		[ ! $(sudo bash -c "command -v zstd") ] && echo "$(basename ${0}): Please ensure package 'zstd' or equivalent for your distro is installed." && FORCED_EXIT
		CPIO_COMPRESSION="zstd"
		UPDATE_INITRAMFS_ENVIRONMENT="CASPER_GENERATE_UUID=1"
	elif [ "${DISTRO_RELEASE_NUMBER}" -ge 2004 ]; then
		[ ! $(sudo bash -c "command -v lz4") ] && echo "$(basename ${0}): Please ensure package 'liblz4-tool' or equivalent for your distro is installed." && FORCED_EXIT
		CPIO_COMPRESSION="lz4"
		UPDATE_INITRAMFS_ENVIRONMENT="CASPER_GENERATE_UUID=1"
	fi
	ISO_VMLINUZ=$(find iso-directory-structure/${ISO_SQUASHFS_DIRECTORY} -maxdepth 1 -name vmlinuz* -type f)
	if [ -n "${ISO_VMLINUZ}" ]; then
		ISO_VMLINUZ=$(basename $(ls -t ${ISO_VMLINUZ} | head -1))
	else
		DISPLAY_MESSAGE "Cannot find ISO kernel."
		FORCED_EXIT
	fi
	ISO_INITRD=$(find iso-directory-structure/${ISO_SQUASHFS_DIRECTORY} -maxdepth 1 -name initrd* -type f)
	if [ -n "${ISO_INITRD}" ]; then
		ISO_INITRD=$(basename $(ls -t ${ISO_INITRD} | head -1))
	else
		DISPLAY_MESSAGE "Cannot find ISO initramfs."
		FORCED_EXIT
	fi
	if [ -f "iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/filesystem.${FILESYSTEM_FILES}" ]; then
		sudo cp iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/filesystem.${FILESYSTEM_FILES} pre-filesystem.${FILESYSTEM_FILES}
	else
		sudo touch pre-filesystem.${FILESYSTEM_FILES}
	fi
	if [ "${DISTRO_RELEASE}" == "22.10" ]; then
		DISPLAY_WARNING "Support for 22.10 ISOs is still experimental ..."
	fi
	echo "ISO '${ISO}' respun ..." >> ${ISORESPINNER_LOGFILE}
}

function CREATE_AND_MOUNT_ISORESPINNER_PARTITION {
	cd ${WIP}
	ISORESPINNER_PARTITION=isorespins-${1,,}
	ISORESPINNER_FILESYSTEM=${ISORESPINNER_PARTITION}.ext4
	sudo rm -rf ${ISORESPINNER_PARTITION} ${ISORESPINNER_FILESYSTEM}
	sudo truncate -s 5G ${ISORESPINNER_FILESYSTEM}
	COMMAND_SUCCESSFUL=$?
	if [ ${COMMAND_SUCCESSFUL} != 0 ]; then
		DISPLAY_MESSAGE "Cannot create isorespinner filesystem '${ISORESPINNER_FILESYSTEM}'."
		FORCED_EXIT
	fi
	sudo mkfs.ext4 ${ISORESPINNER_FILESYSTEM} -L ${ISORESPINNER_PARTITION} > /dev/null 2>&1
	COMMAND_SUCCESSFUL=$?
	if [ ${COMMAND_SUCCESSFUL} != 0 ]; then
		DISPLAY_MESSAGE "Cannot make isorespinner filesystem '${ISORESPINNER_FILESYSTEM}'."
		FORCED_EXIT
	fi
	sudo mkdir ${ISORESPINNER_PARTITION}
	MOUNT_ISORESPINNER_PARTITION
	sudo rm -rf ${ISORESPINNER_PARTITION}/lost+found
	sudo mkdir ${ISORESPINNER_PARTITION}/upper ${ISORESPINNER_PARTITION}/work
}

function MOUNT_ISORESPINNER_PARTITION {
	cd ${WIP}
	sudo losetup -f > /dev/null 2>&1 || DISPLAY_MESSAGE "No free loop devices."
	sudo losetup -f > /dev/null 2>&1 || FORCED_EXIT
	LOOP_ISORESPINNER=$(sudo losetup -f)
	sudo losetup ${LOOP_ISORESPINNER} ${ISORESPINNER_FILESYSTEM}
	sudo mount ${LOOP_ISORESPINNER} ${ISORESPINNER_PARTITION} 2> /dev/null
	COMMAND_SUCCESSFUL=$?
	if [ ${COMMAND_SUCCESSFUL} != 0 ]; then
		DISPLAY_MESSAGE "Can not mount ${LOOP_ISORESPINNER} on ${ISORESPINNER_PARTITION}"
		FORCED_EXIT
	fi
}

function MOUNT_SQUASHFS {
	cd ${WIP}
	MOUNTED_SQUASHFS=""
	MULTI_LAYER_FILESYSTEM=false
	LOOP_SQUASH=""
	# the following code c/o scripts/casper
	LAYERFS_PATH=$(sed -n '/^menuentry ".*Ubuntu" {/,/^}/p' iso/boot/grub/grub.cfg | grep layerfs-path= | sed 's/.*layerfs-path=\([^ ]*\).*/\1/')
	NEW_CASPER_LAYOUT=false
	if [ -z "${LAYERFS_PATH}" ] && [ -f "iso/${ISO_SQUASHFS_DIRECTORY}/minimal.squashfs" ] && [ -f "iso/${ISO_SQUASHFS_DIRECTORY}/minimal.standard.squashfs" ] && [ -f "iso/${ISO_SQUASHFS_DIRECTORY}/minimal.standard.live.squashfs" ]; then
		LAYERFS_PATH="minimal.standard.live.squashfs"
		NEW_CASPER_LAYOUT=true
	fi
	if [ -n "${LAYERFS_PATH}" ]; then
		# multi-layer filesystem
		MULTI_LAYER_FILESYSTEM=true
		NOT_DISPLAYED=true
		LAYERFS_PATH="iso/${ISO_SQUASHFS_DIRECTORY}/${LAYERFS_PATH}"
		LAYER_DIR=${LAYERFS_PATH%/*}
		LAYER_NAME=$(basename ${LAYERFS_PATH%.*})
		LAYER_EXT=${LAYERFS_PATH##*.}
		if [ "${LAYER_EXT}" != "squashfs" ]; then
			DISPLAY_MESSAGE "Only 'squashfs' file systemis supported."
			FORCED_EXIT
		fi
		LAYER_ERR=""
		LAYERS=""
		# compute list of depending layers
		while :; do
			LAYER_CUR="${LAYER_DIR}/${LAYER_NAME}.${LAYER_EXT}"
			if [ ! -f "${LAYER_CUR}" ]; then
				LAYER_ERR="${LAYER_ERR} '${LAYER_CUR}'"
			fi
			LAYERS="${LAYER_DIR}/${LAYER_NAME} ${LAYERS}"
			PARENT_LAYER_NAME=${LAYER_NAME%.*}
			if [ "${PARENT_LAYER_NAME}" = "${LAYER_NAME}" ]; then
				break
			fi
			LAYER_NAME=${PARENT_LAYER_NAME}
		done
		# exit with error if a layer is missing
		if [ -n "${LAYER_ERR}" ]; then
			DISPLAY_MESSAGE "File system layers are missing:${LAYER_ERR})"
			FORCED_EXIT
		fi
		LAYERS="${LAYERS% }"
		for IMAGE in ${LAYERS}; do
			IMAGE="${IMAGE}.${LAYER_EXT}"
			IMAGENAME=$(basename "${IMAGE}")
			sudo losetup -f > /dev/null 2>&1 || DISPLAY_MESSAGE "No free loop devices."
			sudo losetup -f > /dev/null 2>&1 || FORCED_EXIT
			LOOP_DEVICE=$(sudo losetup -f)
			LOOP_SQUASH="${LOOP_SQUASH} ${LOOP_DEVICE}"
			sudo losetup ${LOOP_DEVICE} "${IMAGE}"
			FSTYPE=$(sudo blkid -s TYPE -o value ${LOOP_DEVICE} 2>/dev/null)
			if [ "${FSTYPE}" != "squashfs" ]; then
				DISPLAY_MESSAGE "Unknown file system type for '${IMAGENAME}'."
				FORCED_EXIT
			fi
			sudo mkdir -p "${IMAGENAME}"
			sudo mount -t "${FSTYPE}" -o ro,noatime "${LOOP_DEVICE}" "${IMAGENAME}" 2> /dev/null
			COMMAND_SUCCESSFUL=$?
			if [ ${COMMAND_SUCCESSFUL} != 0 ]; then
				DISPLAY_MESSAGE "Can not mount ${LOOP_DEVICE} on ${IMAGENAME}"
				FORCED_EXIT
			fi
			MOUNTED_SQUASHFS="${IMAGENAME} ${MOUNTED_SQUASHFS}"
		done
		MOUNTABLE_SQUASHFS_FOR_LIVE="${MOUNTED_SQUASHFS% }"
		if ${NEW_CASPER_LAYOUT}; then
			SQUASHFS_TYPE="LIVE"
			SQUASHFS_FOR_LIVE=${MOUNTABLE_SQUASHFS_FOR_LIVE%% *}
		else
		LANGUAGE_CODE=${LANG%%_*}
		if [ -z "${LANGUAGE_CODE}" -o "${LANGUAGE_CODE}" == "C.UTF-8" ]; then
			LANGUAGE_CODE=en
		fi
		if ${ALL_LAYERS}; then
			if ${INTERACTIVE}; then
				DISPLAY_MESSAGE "ISO uses multi-layer filesystems but using '--interactive' to process '--all' layers is not supported."
				FORCED_EXIT
			fi
			SQUASHFS_LANGUAGE_CODES=$(ls -C1 iso/${ISO_SQUASHFS_DIRECTORY}/minimal\.??[\.-]*squashfs | sed 's/[^\.]*.\([^\.]*\)*.*/\1/' | xargs)
			DISPLAY_PROGRESS "ISO uses multi-layer filesystems so processing all '${SQUASHFS_LANGUAGE_CODES}' language and 'live' layers ..."
			echo "All multi-layer '${SQUASHFS_LANGUAGE_CODES}' language and 'live' filesystems layers processed ..." >> ${ISORESPINNER_LOGFILE} 2> /dev/null
		else
			if ! [[ $(ls iso/${ISO_SQUASHFS_DIRECTORY}/*\.??\.* | sed -n 's/.*\.\(..\)\..*/\1/p' | sort --u) =~ (^|[[:space:]])${LANGUAGE_CODE}($|[[:space:]]) ]]; then
				DISPLAY_MESSAGE "ISO uses multi-layer filesystems but does not include '${LANGUAGE_CODE}' language support."
				FORCED_EXIT
			fi
			SQUASHFS_LANGUAGE_CODES=${LANGUAGE_CODE}
			DISPLAY_PROGRESS "ISO uses multi-layer filesystems but processing only '${SQUASHFS_LANGUAGE_CODES}' language and 'live' layers ..."
			echo "Only multi-layer '${SQUASHFS_LANGUAGE_CODES}' language and 'live' filesystems layers processed ..." >> ${ISORESPINNER_LOGFILE} 2> /dev/null
		fi
		SQUASHFS_TYPE=""
		SQUASHFS_FOR_LIVE=${MOUNTABLE_SQUASHFS_FOR_LIVE%% *}
		for LANGUAGE_CODE in ${SQUASHFS_LANGUAGE_CODES}
		do 
			LAYER_NAME=${LANGUAGE_CODE^^}
			LAYER_NAME=${LAYER_NAME/-/_}
			SQUASHFS_TYPE="${LAYER_NAME} ${SQUASHFS_TYPE}"
			declare -g SQUASHFS_FOR_${LAYER_NAME}="${SQUASHFS_FOR_LIVE/%.live.${LAYER_EXT}/.${LANGUAGE_CODE}.${LAYER_EXT}}"
			SQUASHFS_FOR_LAYER=SQUASHFS_FOR_${LAYER_NAME}
			IMAGE="iso/${ISO_SQUASHFS_DIRECTORY}/${!SQUASHFS_FOR_LAYER}"
			if ! [ -f "${IMAGE}" ]; then
				DISPLAY_MESSAGE "Cannot locate squashfs file '${!SQUASHFS_FOR_LAYER}'"
				FORCED_EXIT
			fi
			declare -g MOUNTABLE_SQUASHFS_FOR_${LAYER_NAME}="${MOUNTABLE_SQUASHFS_FOR_LIVE/${SQUASHFS_FOR_LIVE}/${!SQUASHFS_FOR_LAYER}}"
			MOUNTABLE_SQUASHFS_FOR_LAYER=MOUNTABLE_SQUASHFS_FOR_${LAYER_NAME}
			sudo losetup -f > /dev/null 2>&1 || DISPLAY_MESSAGE "No free loop devices."
			sudo losetup -f > /dev/null 2>&1 || FORCED_EXIT
			LOOP_DEVICE=$(sudo losetup -f)
			LOOP_SQUASH="${LOOP_SQUASH} ${LOOP_DEVICE}"
			sudo losetup ${LOOP_DEVICE} "${IMAGE}"
			FSTYPE=$(sudo blkid -s TYPE -o value ${LOOP_DEVICE} 2>/dev/null)
			if [ "${FSTYPE}" != "squashfs" ]; then
				DISPLAY_MESSAGE "Unknown file system type for '${!SQUASHFS_FOR_LAYER}'."
				FORCED_EXIT
			fi
			sudo mkdir -p "${!SQUASHFS_FOR_LAYER}"
			sudo mount -t "${FSTYPE}" -o ro,noatime "${LOOP_DEVICE}" "${!SQUASHFS_FOR_LAYER}" 2> /dev/null
			COMMAND_SUCCESSFUL=$?
			if [ ${COMMAND_SUCCESSFUL} != 0 ]; then
				DISPLAY_MESSAGE "Can not mount ${LOOP_DEVICE} on ${!SQUASHFS_FOR_LAYER}"
				FORCED_EXIT
			fi
			MOUNTED_SQUASHFS="${!SQUASHFS_FOR_LAYER} ${MOUNTED_SQUASHFS}"
			MOUNTED_SQUASHFS="${MOUNTED_SQUASHFS% }"
		done
		SQUASHFS_TYPE="${SQUASHFS_TYPE}LIVE"
		fi
	else
		# non multi-layer filesystem
		if ${ALL_LAYERS}; then
			DISPLAY_MESSAGE "Cannot specify '--all' as this is not a multi-layer filesystem ISO."
			FORCED_EXIT
		fi
		SQUASHFS_FOR_LIVE=filesystem.squashfs
		IMAGE="iso/${ISO_SQUASHFS_DIRECTORY}/${SQUASHFS_FOR_LIVE}"
		sudo losetup -f > /dev/null 2>&1 || DISPLAY_MESSAGE "No free loop devices."
		sudo losetup -f > /dev/null 2>&1 || FORCED_EXIT
		LOOP_DEVICE=$(sudo losetup -f)
		LOOP_SQUASH="${LOOP_SQUASH} ${LOOP_DEVICE}"
		sudo losetup ${LOOP_DEVICE} "${IMAGE}"
		FSTYPE=$(sudo blkid -s TYPE -o value ${LOOP_DEVICE} 2>/dev/null)
		if [ "${FSTYPE}" != "squashfs" ]; then
			DISPLAY_MESSAGE "Unknown file system type for '${SQUASHFS_FOR_LIVE}."
			FORCED_EXIT
		fi
		sudo mkdir -p "${SQUASHFS_FOR_LIVE}"
		sudo mount -t "${FSTYPE}" -o ro,noatime "${LOOP_DEVICE}" "${SQUASHFS_FOR_LIVE}" 2> /dev/null
		COMMAND_SUCCESSFUL=$?
		if [ ${COMMAND_SUCCESSFUL} != 0 ]; then
			DISPLAY_MESSAGE "Can not mount ${LOOP_DEVICE} on ${SQUASHFS_FOR_LIVE}"
			FORCED_EXIT
		fi
		MOUNTED_SQUASHFS="${SQUASHFS_FOR_LIVE}"
		SQUASHFS_TYPE="LIVE"
		SQUASHFS_FOR_LIVE=${MOUNTED_SQUASHFS}
		MOUNTABLE_SQUASHFS_FOR_LIVE=${MOUNTED_SQUASHFS}
	fi
}

function MOUNT_ISO_CHROOT {
	cd ${WIP}
	ISO_CHROOT_MOUNTED_SQUASHFS=MOUNTABLE_SQUASHFS_FOR_${1}
	ISO_CHROOT=${!ISO_CHROOT_MOUNTED_SQUASHFS}
	sudo rm -rf squashfs-root iso-chroot
	sudo mkdir iso-chroot
	MOUNTS=""
	for MOUNT in ${ISO_CHROOT}
	do
		MOUNTS="${MOUNTS}:${MOUNT}"
	done
	MOUNTS="${MOUNTS#:}"
	sudo mount -t overlay -o "upperdir=${ISORESPINNER_PARTITION}/upper,lowerdir=${MOUNTS},workdir=${ISORESPINNER_PARTITION}/work" "${ISORESPINNER_PARTITION}" iso-chroot
	COMMAND_SUCCESSFUL=$?
	if [ ${COMMAND_SUCCESSFUL} != 0 ]; then
		DISPLAY_MESSAGE "Can not mount ISO filesystem."
		FORCED_EXIT
	fi
	if ! [ -d iso-chroot/boot -a -d iso-chroot/etc/apt -a -d iso-chroot/etc/default -a -d iso-chroot/usr/src -a -d iso-chroot/lib/modules -a -d iso-chroot/root ]; then
		DISPLAY_MESSAGE "ISO structure not compatible with an Ubuntu, Ubuntu Unity, Kubuntu, Lubuntu, Ubuntu Budgie, Ubuntu GNOME, Ubuntu MATE, Xubuntu or Linux Mint desktop ISO."
		FORCED_EXIT
	fi
	PRESERVE_KEY_ISO_FILES
}

function CHECK_FOR_SYSTEMD {
	# check iso compatibility with options which is different for 22.10 ISOs and up
 	if ([ "${DISTRO_RELEASE_NUMBER}" -ge 2210 ] && (! sudo chroot iso-chroot dpkg -S systemd 2> /dev/null | grep -sq '/lib/systemd/systemd$')) || ([ "${DISTRO_RELEASE_NUMBER}" -lt 2210 ] && (! sudo chroot iso-chroot dpkg -S systemd 2> /dev/null | grep -sq linuxx64.efi.stub)); then
		DISPLAY_MESSAGE "Respinning is only compatible with an ISO that uses 'systemd'."
		FORCED_EXIT
	fi
	SYSTEMD_CHECKED=true
}

function EXTRACT_ISORESPINNER_FILES {
	DISPLAY_PROGRESS "Loading isorespinner assets ..."
	cd "${WIP}"
	ASSET_DIRECTORY="$(dirname "${ISORESPINNER_SCRIPT}")/assets"
	if [ ! -d "${ASSET_DIRECTORY}/grub/i386-efi" ] || [ ! -s "${ASSET_DIRECTORY}/grub/bootia32.efi" ] || [ ! -s "${ASSET_DIRECTORY}/grub_bootia32.efi" ] || [ ! -s "${ASSET_DIRECTORY}/efi_bootia32.efi" ]; then
		DISPLAY_MESSAGE "Cannot find complete assets folder '${ASSET_DIRECTORY}'."
		FORCED_EXIT
	fi
	sudo cp -a "${ASSET_DIRECTORY}/." .
}

function FETCH_MAINLINE_DEBS {
	DISPLAY_PROGRESS "Fetching mainline kernel packages ..."
	cd ${WIP}
	sudo rm -f index.html
	sudo wget --timeout=10 ${MAINLINE_URL}/${MAINLINE_BRANCH}${CURRENT} -qO index.html
	if [ ! -f index.html ]; then
		DISPLAY_MESSAGE "Failed to fetch mainline kernel index."
		FORCED_EXIT
	fi
	FETCH_FILE=$(sed -n '/href=/{/all/{/headers/s/\(^.*href="\)\([^"]\+\)\(".*\)/\2/p;};}' index.html | tail -1)
	sudo wget --timeout=10 -q ${MAINLINE_URL}/${MAINLINE_BRANCH}${CURRENT}/${FETCH_FILE}
	# starting with v5.8-rc1, v5.7.2, v5.6.18 and v5.4.46 etc (2020-07-15) and with exceptions (v5.7) the build process changed and now includes an architecture directory (amd64)
	if [ ! -f "${FETCH_FILE#amd64/}" ]; then
		DISPLAY_MESSAGE "Failed to fetch '${MAINLINE_BRANCH}' header file."
		FORCED_EXIT
	fi
	FETCH_FILE=$(sed -n "/href=/{/${KERNEL_TYPE}/{/"amd64'/{/headers/s/\(^.*href="\)\([^"]\+\)\(".*\)/\2/p;};};}' index.html | tail -1)
	sudo wget --timeout=10 -q ${MAINLINE_URL}/${MAINLINE_BRANCH}${CURRENT}/${FETCH_FILE}
	if [ ! -f "${FETCH_FILE#amd64/}" ]; then
		DISPLAY_MESSAGE "Failed to fetch '${MAINLINE_BRANCH}' kernel header file."
		FORCED_EXIT
	fi
	FETCH_FILE=$(sed -n "/href=/{/${KERNEL_TYPE}/{/"amd64'/{/image/s/\(^.*href="\)\([^"]\+\)\(".*\)/\2/p;};};}' index.html | tail -1)
	sudo wget --timeout=10 -q ${MAINLINE_URL}/${MAINLINE_BRANCH}${CURRENT}/${FETCH_FILE}
	if [ ! -f "${FETCH_FILE#amd64/}" ]; then
		DISPLAY_MESSAGE "Failed to fetch '${MAINLINE_BRANCH}' kernel image file."
		FORCED_EXIT
	fi
	# support for separate kernel modules binary
	FETCH_FILE=$(sed -n "/href=/{/${KERNEL_TYPE}/{/"amd64'/{/modules/s/\(^.*href="\)\([^"]\+\)\(".*\)/\2/p;};};}' index.html | tail -1)
	if [ -n "${FETCH_FILE#amd64/}" ]; then
		LINUX_MODULES=true
		sudo wget --timeout=10 -q ${MAINLINE_URL}/${MAINLINE_BRANCH}${CURRENT}/${FETCH_FILE}
		if [ ! -f "${FETCH_FILE#amd64/}" ]; then
			DISPLAY_MESSAGE "Failed to fetch '${MAINLINE_BRANCH}' kernel modules file."
			FORCED_EXIT
		fi
	else
		LINUX_MODULES=false
	fi
	NEED_TO_FETCH_MAINLINE_DEBS=false
	sudo rm -f index.html
}

function PRESERVE_KEY_ISO_FILES {
	cd ${WIP}
	if [ -f iso-chroot/.isorespinner.$$.do_not_touch -o -d iso-chroot/.isorespinner.$$.do_not_touch ]; then
		DISPLAY_MESSAGE "Cannot create temporary isorespinner directory."
		FORCED_EXIT
	else
		sudo mkdir iso-chroot/.isorespinner.$$.do_not_touch
	fi
	sudo mkdir iso-chroot/.isorespinner.$$.do_not_touch/etc
	if [ -e "iso-chroot/etc/mtab" -o -h "iso-chroot/etc/mtab" ]; then
		REMOVE_ETC_MTAB=false
		RESTORE_ETC_MTAB=true
		sudo mv iso-chroot/etc/mtab iso-chroot/.isorespinner.$$.do_not_touch/etc/mtab
		sudo cp -Pa iso-chroot/.isorespinner.$$.do_not_touch/etc/mtab iso-chroot/etc/mtab
	else
		REMOVE_ETC_MTAB=true
		RESTORE_ETC_MTAB=false
	fi
	if [ -f iso-chroot/etc/resolv.conf -o -h iso-chroot/etc/resolv.conf ]; then
		sudo mv iso-chroot/etc/resolv.conf iso-chroot/.isorespinner.$$.do_not_touch/etc/resolv.conf
	fi
	# dev media mnt opt proc run snap srv sys tmp
	for DIRECTORY in proc dev run tmp
	do
		sudo mv iso-chroot/${DIRECTORY} iso-chroot/.isorespinner.$$.do_not_touch/${DIRECTORY}
		sudo cp -a iso-chroot/.isorespinner.$$.do_not_touch/${DIRECTORY} iso-chroot/${DIRECTORY}
	done
	sudo cp /etc/resolv.conf iso-chroot/etc/
	if ! ${ADD_REPOSITORY} && [ -f iso-chroot/etc/apt/sources.list ]; then
		sudo mkdir iso-chroot/.isorespinner.$$.do_not_touch/etc/apt
		sudo mv iso-chroot/etc/apt/sources.list iso-chroot/.isorespinner.$$.do_not_touch/etc/apt/sources.list
		if $(grep -sqm1 "universe multiverse" iso-chroot/.isorespinner.$$.do_not_touch/etc/apt/sources.list); then
			sudo cp iso-chroot/.isorespinner.$$.do_not_touch/etc/apt/sources.list iso-chroot/etc/apt/sources.list
		else
			sudo sed 's/\(deb http.*\)$/\1 universe multiverse/' iso-chroot/.isorespinner.$$.do_not_touch/etc/apt/sources.list | sudo tee iso-chroot/etc/apt/sources.list > /dev/null
		fi
	fi
	sudo mount -t proc none iso-chroot/proc
	sudo mount -t sysfs none iso-chroot/sys
	sudo mount --bind /dev/ iso-chroot/dev
	sudo mount -t devpts none iso-chroot/dev/pts
	if [[ $((($(date -d "${DISTRO_EOL}" +%s)-$(date +%s))/60/60/24)) -lt 0 ]]; then
		sudo find iso-chroot/etc/apt -type f \( -name '*.list' -o -name '*.sources' \) -exec sed -i -E 's#https?://([[:alnum:]-]+\.)?(archive|security)\.ubuntu\.com/ubuntu#https://old-releases.ubuntu.com/ubuntu#g' {} +
	fi
	sudo chroot iso-chroot apt-get -o Acquire::Check-Valid-Until=false update --allow-insecure-repositories > /dev/null 2>&1
}

function GET_LATEST_INITRD_AND_LATEST_VMLINUZ {
	cd ${WIP}
	LATEST_INITRD=""
	LATEST_VMLINUZ=""
	INITRD_RELEASE=""
	VMLINUZ_RELEASE=""
	LATEST_INITRD=$(find iso-chroot/boot -maxdepth 1 -name initrd* -type f)
	if [ -n "${LATEST_INITRD}" ]; then
		LATEST_INITRD=$(ls -tC1 ${LATEST_INITRD} | head -1)
	else
		LATEST_INITRD=$(ls -la iso-chroot/boot/initrd.img 2> /dev/null | sed 's/.* -> .*\///' | sed 's/.* -> //')
		if [ -n "${LATEST_INITRD}" ]; then
			LATEST_INITRD="iso-chroot/boot/${LATEST_INITRD}"
		else
			LATEST_INITRD=""
		fi
	fi
	INITRD_RELEASE=${LATEST_INITRD#iso-chroot/boot/initrd.img-}
	if [ -z "${INITRD_RELEASE}" ]; then
		INITRD_RELEASE=$(find iso-chroot/lib/modules -mindepth 1 -maxdepth 1 -type d)
		if [ -n "${INITRD_RELEASE}" ]; then
			INITRD_RELEASE=$(ls -tC1d iso-chroot/lib/modules/* | head -1)
			INITRD_RELEASE=${INITRD_RELEASE#iso-chroot/lib/modules/}
		else
			INITRD_RELEASE=""
		fi
	fi
	if [ -d "iso-chroot/lib/modules/${INITRD_RELEASE}" ]; then
		LATEST_VMLINUZ=$(find iso-chroot/boot -maxdepth 1 -name vmlinuz-${INITRD_RELEASE}.efi.signed -type f)
		if [ -n "${LATEST_VMLINUZ}" ]; then
			LATEST_VMLINUZ=$(ls -tC1 ${LATEST_VMLINUZ} | head -1)
		else
			LATEST_VMLINUZ=$(find iso-chroot/boot -maxdepth 1 -name vmlinuz-${INITRD_RELEASE} -type f)
			if [ -n "${LATEST_VMLINUZ}" ]; then
				LATEST_VMLINUZ=$(ls -tC1 ${LATEST_VMLINUZ} | head -1)
			else
				LATEST_VMLINUZ=$(ls -la iso-chroot/boot/vmlinuz 2> /dev/null | sed 's/.* -> .*\///' | sed 's/.* -> //')
				if [ -n "${LATEST_VMLINUZ}" ]; then
					LATEST_VMLINUZ="iso-chroot/boot/${LATEST_VMLINUZ}"
				else
					LATEST_VMLINUZ=""
				fi
			fi
		fi
		if [ -f "${LATEST_VMLINUZ}" ]; then
			VMLINUZ_RELEASE=$(sudo file ${LATEST_VMLINUZ} | sed 's/^.*version \([^ ]*\).*/\1/')
		else
			VMLINUZ_RELEASE=${LATEST_VMLINUZ#iso-chroot/boot/vmlinuz-}
			if [ -z "${VMLINUZ_RELEASE}" ]; then
				VMLINUZ_RELEASE=${INITRD_RELEASE}
			fi
		fi
	else
		LATEST_VMLINUZ=""
		VMLINUZ_RELEASE=${INITRD_RELEASE}
	fi
}

function RESTORE_KEY_ISO_FILES {
	cd ${WIP}
	if [ -f iso-chroot/etc/initramfs-tools/modules ]; then
		if (! grep -sq '^overlay$' iso-chroot/etc/initramfs-tools/modules); then echo overlay | sudo tee -a iso-chroot/etc/initramfs-tools/modules > /dev/null; UPDATE_INITRAMFS=true; fi
		if (! grep -sq '^pwm-lpss$' iso-chroot/etc/initramfs-tools/modules); then echo pwm-lpss | sudo tee -a iso-chroot/etc/initramfs-tools/modules > /dev/null; UPDATE_INITRAMFS=true; fi
		if (! grep -sq '^pwm-lpss-platform$' iso-chroot/etc/initramfs-tools/modules); then echo pwm-lpss-platform | sudo tee -a iso-chroot/etc/initramfs-tools/modules > /dev/null; UPDATE_INITRAMFS=true; fi
	fi
	if ${UPDATE_KERNEL} || ${PURGE_PACKAGE} || ${ADD_PACKAGE} || ${ADD_LOCAL_PACKAGE}; then UPDATE_INITRAMFS=true; fi
	if ${UPDATE_INITRAMFS}; then
		sudo chroot iso-chroot bash -c "${UPDATE_INITRAMFS_ENVIRONMENT} update-initramfs -u" > /dev/null 2>&1
		GET_LATEST_INITRD_AND_LATEST_VMLINUZ
		sudo chroot iso-chroot depmod -a ${VMLINUZ_RELEASE} > /dev/null 2>&1
	fi
	sudo chroot iso-chroot apt-get -y autoremove --purge > /dev/null 2>&1
	sudo chroot iso-chroot apt-get -y clean > /dev/null 2>&1
	sudo sync
	sudo sync
	UMOUNT iso-chroot/dev/pts
	UMOUNT iso-chroot/dev
	UMOUNT iso-chroot/sys
	UMOUNT iso-chroot/proc
	if ! ${ADD_REPOSITORY} && [ -f iso-chroot/.isorespinner.$$.do_not_touch/etc/apt/sources.list ]; then
		sudo mv iso-chroot/.isorespinner.$$.do_not_touch/etc/apt/sources.list iso-chroot/etc/apt/sources.list
		sudo rmdir iso-chroot/.isorespinner.$$.do_not_touch/etc/apt
	fi
	if [ -f iso-chroot/.isorespinner.$$.do_not_touch/etc/resolv.conf -o -h iso-chroot/.isorespinner.$$.do_not_touch/etc/resolv.conf ]; then
		sudo mv iso-chroot/.isorespinner.$$.do_not_touch/etc/resolv.conf iso-chroot/etc/resolv.conf
	fi
	if ${REMOVE_ETC_MTAB}; then
		sudo rm -rf iso-chroot/etc/mtab
	elif ${RESTORE_ETC_MTAB}; then
		sudo rm -rf iso-chroot/etc/mtab
		sudo mv iso-chroot/.isorespinner.$$.do_not_touch/etc/mtab iso-chroot/etc/mtab
	fi
	sudo rmdir iso-chroot/.isorespinner.$$.do_not_touch/etc
	for DIRECTORY in proc dev run tmp
	do
		sudo rm -rf iso-chroot/${DIRECTORY}
		sudo mv iso-chroot/.isorespinner.$$.do_not_touch/${DIRECTORY} iso-chroot/${DIRECTORY}
	done
	sudo rmdir iso-chroot/.isorespinner.$$.do_not_touch
	sudo rm -f iso-chroot/var/lib/dpkg/status-old
	sudo rm -f iso-chroot/boot/grub/grub.cfg
	sudo rm -f iso-chroot/root/.bash_history
}

function UPDATE_ISO_KERNEL_AND_INITRAMFS {
	cd ${WIP}
	GET_LATEST_INITRD_AND_LATEST_VMLINUZ
	if [ "${LATEST_INITRD}" -nt "iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/${ISO_INITRD}" ]; then
		if [ -f "${LATEST_INITRD}" ]; then
			sudo cp ${LATEST_INITRD} iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/${ISO_INITRD}
		fi
		if [ "$(sudo file iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/${ISO_VMLINUZ} | sed 's/^.*version \([^ ]*\).*/\1/')" != "${INITRD_RELEASE}" ]; then
			if [ -f "${LATEST_VMLINUZ}" ]; then
				sudo cp ${LATEST_VMLINUZ} iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/${ISO_VMLINUZ}
			fi
		fi
	fi
	if [ "${LATEST_VMLINUZ}" -nt "iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/${ISO_VMLINUZ}" ]; then
		if [ -f "${LATEST_VMLINUZ}" ]; then
			sudo cp ${LATEST_VMLINUZ} iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/${ISO_VMLINUZ}
		fi
	fi
}

function INTERACTION {
	cd ${WIP}
	if ${MULTI_LAYER_FILESYSTEM}; then
		${NOT_DISPLAYED} && DISPLAY_MESSAGE "The first interaction will be for the '${SQUASH_LAYERS,,}' language layer and the second will be for the 'live' layer ..." && NOT_DISPLAYED=false
		if [ ${SQUASH_LAYERS} == "LIVE" ]; then
			DISPLAY_WARNING "The following changes are only to the 'live' layer and will not be available after installation of the respun ISO."
			INTERACTION_USAGE="with the distro's 'live' layer"
		else
			DISPLAY_WARNING "The following changes are only to the '${SQUASH_LAYERS,,}' language layer and will not be available during live usage of the respun ISO."
			INTERACTION_USAGE="with the distro's '${SQUASH_LAYERS,,}' language layer"
		fi
	else
		INTERACTION_USAGE="with distro"
	fi
	sudo grep '^snap:' pre-filesystem.${FILESYSTEM_FILES} | sudo tee snaps.${FILESYSTEM_FILES} > /dev/null
	sudo chroot iso-chroot dpkg-query -W | sudo tee pre-filesystem-${SQUASH_LAYERS,,}.${FILESYSTEM_FILES} > /dev/null
	sudo cat snaps.${FILESYSTEM_FILES} | sudo tee -a pre-filesystem-${SQUASH_LAYERS,,}.${FILESYSTEM_FILES} > /dev/null
	DISPLAY_PROGRESS "Starting interaction ${INTERACTION_USAGE} ..."
	sudo script -qc "sudo HOME=/root LC_ALL=C chroot iso-chroot /bin/bash" interactive-${SQUASH_LAYERS,,}.log
	DISPLAY_PROGRESS "Finishing interaction ${INTERACTION_USAGE} ..."
	echo "Starting interaction ${INTERACTION_USAGE} ..." >> ${ISORESPINNER_LOGFILE}
	if ${DEBUG}; then
		sudo cat interactive-${SQUASH_LAYERS,,}.log | sed '1d' | sed 'N;$!P;$!D;$d' >> ${ISORESPINNER_LOGFILE}
	else
		while read -r
		do
			if [ -n "${REPLY}" ]; then
				echo "Command '${REPLY}' ran ..." >> ${ISORESPINNER_LOGFILE}
			fi
		done <<< $(sudo sed 's/\x1B\]0;/\n/' interactive-${SQUASH_LAYERS,,}.log | tr -d '\r' | grep "^[^@]*@$(hostname -s)" | sed 's/^[^ ]* [^ ]* //')
	fi
	echo "Finishing interaction ${INTERACTION_USAGE} ..." >> ${ISORESPINNER_LOGFILE}
	sudo chroot iso-chroot dpkg-query -W | sudo tee post-filesystem-${SQUASH_LAYERS,,}.${FILESYSTEM_FILES} > /dev/null
	sudo cat snaps.${FILESYSTEM_FILES} | sudo tee -a post-filesystem-${SQUASH_LAYERS,,}.${FILESYSTEM_FILES} > /dev/null
	sudo rm -f snaps.${FILESYSTEM_FILES}
}

function UPGRADE_DISTRO {
	DISPLAY_PROGRESS "Upgrading distro ..."
	cd ${WIP}
	sudo rm -f iso-chroot/usr/src/.upgrade.log iso-chroot/usr/src/.upgrade.error
	sudo chroot iso-chroot /bin/bash > /dev/null 2>&1 <<+
export HOME=/root
export LC_ALL=C
trap '' SIGHUP SIGINT SIGTERM
cd /usr/src
if ${DEBUG}; then echo "Upgrading distro ..." > .upgrade.log; fi
DEBIAN_FRONTEND=noninteractive apt-get -f -y ${UPGRADE_COMMAND} >> .upgrade.log 2>&1
UPGRADED=\$?
if [ \${UPGRADED} != 0 ]; then
	touch .upgrade.error
fi
+
	if ${DEBUG}; then sudo cat iso-chroot/usr/src/.upgrade.log >> ${ISORESPINNER_LOGFILE}; fi
	if [ -f iso-chroot/usr/src/.upgrade.error ]; then
		sudo cat iso-chroot/usr/src/.upgrade.log
		DISPLAY_MESSAGE "Distro upgrade failed."
		sudo rm -f iso-chroot/usr/src/.upgrade.error iso-chroot/usr/src/.upgrade.log
		FORCED_EXIT
	else
		${PROCESSING_LIVE_SQUASH_LAYERS} && echo "Distro upgraded ..." >> ${ISORESPINNER_LOGFILE}
		sudo rm -f iso-chroot/usr/src/.upgrade.log
	fi
}

function INSTALL_MAINLINE_KERNEL {
	${NEED_TO_FETCH_MAINLINE_DEBS} && FETCH_MAINLINE_DEBS
	DISPLAY_PROGRESS "Installing mainline kernel packages ..."
	cd ${WIP}
	sudo cp linux-headers*.deb iso-chroot/usr/src/
	sudo cp linux-image*.deb iso-chroot/usr/src/
	if ${LINUX_MODULES}; then
		sudo cp linux-modules*.deb iso-chroot/usr/src/
	fi
	MAINLINE_KERNEL_IMAGE=$(find iso-chroot/usr/src -maxdepth 1 -name linux-image-* -type f)
	if [ -n "${MAINLINE_KERNEL_IMAGE}" ]; then
		MAINLINE_KERNEL_IMAGE=$(ls -t ${MAINLINE_KERNEL_IMAGE} | head -1)
	fi
	if ${LINUX_MODULES}; then
		MAINLINE_KERNEL_RELEASE=${MAINLINE_KERNEL_IMAGE#iso-chroot/usr/src/linux-image-unsigned-}
	else
		MAINLINE_KERNEL_RELEASE=${MAINLINE_KERNEL_IMAGE#iso-chroot/usr/src/linux-image-}
	fi
	MAINLINE_KERNEL_RELEASE=${MAINLINE_KERNEL_RELEASE%%_*}
	sudo rm -f iso-chroot/usr/src/.kernel.log iso-chroot/usr/src/.kernel.error
	sudo chroot iso-chroot /bin/bash > /dev/null 2>&1 <<+
export HOME=/root
export LC_ALL=C
trap '' SIGHUP SIGINT SIGTERM
cd /usr/src
if ${DEBUG}; then echo "Installing '$(ls linux*.deb)' ..." > .kernel.log; fi
dpkg -i linux*.deb >> .kernel.log 2>&1
SUCCESSFULLY_INSTALLED=\$?
if [ \${SUCCESSFULLY_INSTALLED} != 0 ]; then
	touch .kernel.failed
else
	rm -f linux*.deb
fi
+
	if ${DEBUG}; then sudo cat iso-chroot/usr/src/.kernel.log >> ${ISORESPINNER_LOGFILE}; fi
	if [ -f iso-chroot/usr/src/.kernel.failed ]; then
		sudo cat iso-chroot/usr/src/.kernel.log
		DISPLAY_MESSAGE "Updating kernel to '${MAINLINE_KERNEL_RELEASE}' failed."
		sudo rm -f iso-chroot/usr/src/.kernel.error iso-chroot/usr/src/.kernel.log
		FORCED_EXIT
	else
		sudo rm -f iso-chroot/usr/src/.kernel.log
	fi
	if ${PROCESSING_LIVE_SQUASH_LAYERS}; then
		sudo rm -f linux-headers*.deb
		sudo rm -f linux-image*.deb
		sudo rm -f linux-modules*.deb
		echo "Kernel updated with mainline kernel version '${MAINLINE_KERNEL_RELEASE}' ..." >> ${ISORESPINNER_LOGFILE}
	fi
}

function ADD_KEYS {
	DISPLAY_PROGRESS "Adding keys ..."
	cd ${WIP}
	sudo rm -f iso-chroot/usr/src/.key.error iso-chroot/usr/src/.key.log
	for KEY_ARRAY in $(seq 0 $((${#KEYS[@]}-1)))
	do
		KEY_TO_ADD=${KEYS[${KEY_ARRAY}]}
		sudo chroot iso-chroot /bin/bash > /dev/null 2>&1 <<+
export HOME=/root
export LC_ALL=C
trap '' SIGHUP SIGINT SIGTERM
cd /usr/src
if ${DEBUG}; then echo "Adding key '${KEY_TO_ADD}' ..." > .key.log; fi
DEBIAN_FRONTEND=noninteractive apt-key ${KEY_TO_ADD} >> .key.log 2>&1
KEY_ADDED=\$?
if [ \${KEY_ADDED} != 0 ]; then
	touch .key.error
else
	apt-get update --allow-insecure-repositories
fi
+
		if ${DEBUG}; then sudo cat iso-chroot/usr/src/.key.log >> ${ISORESPINNER_LOGFILE}; fi
		if [ -f iso-chroot/usr/src/.key.error ]; then
			sudo cat iso-chroot/usr/src/.key.log
			DISPLAY_MESSAGE "Adding key '${KEY_TO_ADD}' failed."
			sudo rm -f iso-chroot/usr/src/.key.error iso-chroot/usr/src/.key.log
			FORCED_EXIT
		else
			${PROCESSING_LIVE_SQUASH_LAYERS} && echo "Key '${KEY_TO_ADD}' added ..." >> ${ISORESPINNER_LOGFILE}
			sudo rm -f iso-chroot/usr/src/.key.log
		fi
	done
}

function ADD_REPOSITORIES {
	DISPLAY_PROGRESS "Processing repositories ..."
	cd ${WIP}
	sudo rm -f iso-chroot/usr/src/.repository.log iso-chroot/usr/src/.repository.error iso-chroot/usr/src/.software-properties-common.added
	for REPOSITORY_ARRAY in $(seq 0 $((${#REPOSITORIES[@]}-1)))
	do
		REPOSITORY_TO_ADD=${REPOSITORIES[${REPOSITORY_ARRAY}]}
		sudo chroot iso-chroot /bin/bash > /dev/null 2>&1 <<+
export HOME=/root
export LC_ALL=C
trap '' SIGHUP SIGINT SIGTERM
cd /usr/src
if ! \$(command -v add-apt-repository > /dev/null 2>&1); then
	echo "Missing 'add-apt-repository' so installing package 'software-properties-common' ..." > .repository.log
	touch .software-properties-common.added
	DEBIAN_FRONTEND=noninteractive apt-get install -y software-properties-common >> .repository.log 2>&1
	REPOSITORY_ADDED=\$?
	if [ \${REPOSITORY_ADDED} != 0 ]; then
		touch .repository.error
		echo "Package 'software-properties-common' failed to install correctly." >> .repository.log
	else
		echo "Package 'software-properties-common' added ..." >> .repository.log
	fi
fi
if [ ! -f .repository.error ]; then
 	if [ "${REPOSITORY_TO_ADD:0:9}" == "--remove " ]; then
 		if ${DEBUG}; then echo "Removing repository '${REPOSITORY_TO_ADD:9}' ..." >> .repository.log; fi
 		add-apt-repository -y --remove "${REPOSITORY_TO_ADD:9}" >> .repository.log 2>&1
 	else
 		if ${DEBUG}; then echo "Adding repository '${REPOSITORY_TO_ADD}' ..." >> .repository.log; fi
 		add-apt-repository -y "${REPOSITORY_TO_ADD}" >> .repository.log 2>&1
 	fi
	REPOSITORY_ADDED=\$?
	if [ \${REPOSITORY_ADDED} != 0 ]; then
		touch .repository.error
	else
		apt-get update --allow-insecure-repositories
	fi
fi
+
		if ${DEBUG}; then sudo cat iso-chroot/usr/src/.repository.log >> ${ISORESPINNER_LOGFILE}; fi
		if [ -f iso-chroot/usr/src/.repository.error ]; then
			sudo cat iso-chroot/usr/src/.repository.log
			if [ "${REPOSITORY_TO_ADD:0:9}" == "--remove " ]; then
				DISPLAY_MESSAGE "Removing repository '${REPOSITORY_TO_ADD:9}' failed."
			else
				DISPLAY_MESSAGE "Adding repository '${REPOSITORY_TO_ADD}' failed."
			fi
			sudo rm -f iso-chroot/usr/src/.repository.error iso-chroot/usr/src/.repository.log
			FORCED_EXIT
		else
			if ${PROCESSING_LIVE_SQUASH_LAYERS}; then
				if [ "${REPOSITORY_TO_ADD:0:9}" == "--remove " ]; then
					echo "Repository '${REPOSITORY_TO_ADD:9}' removed ..." >> ${ISORESPINNER_LOGFILE}
				else
					echo "Repository '${REPOSITORY_TO_ADD}' added ..." >> ${ISORESPINNER_LOGFILE}
				fi
			fi
			sudo rm -f iso-chroot/usr/src/.repository.log
		fi
	done
	if [ -f iso-chroot/usr/src/.software-properties-common.added ]; then
		SOFTWARE_PROPERTIES_COMMON_ADDED=true
		sudo rm -f iso-chroot/usr/src/.software-properties-common.added
	else
		SOFTWARE_PROPERTIES_COMMON_ADDED=false
	fi
}

function PURGE_PACKAGES {
	DISPLAY_PROGRESS "Purging packages ..."
	cd ${WIP}
	sudo rm -f iso-chroot/usr/src/.package.log iso-chroot/usr/src/.package.error
	for PACKAGE_ARRAY in $(seq 0 $((${#PURGE_PACKAGES[@]}-1)))
	do
		PACKAGES_TO_PURGE=${PURGE_PACKAGES[${PACKAGE_ARRAY}]}
		sudo chroot iso-chroot /bin/bash > /dev/null 2>&1 <<+
export HOME=/root
export LC_ALL=C
trap '' SIGHUP SIGINT SIGTERM
cd /usr/src
if ${DEBUG}; then echo "Purging '${PACKAGES_TO_PURGE}' ..." > .package.log; fi
for PACKAGE in ${PACKAGES_TO_PURGE}
do
	if (! apt-cache show \${PACKAGE} > /dev/null 2>&1); then
		echo "Unable to locate package \${PACKAGE}" >> .package.log
		echo "\${PACKAGE}" > .package.error
		break
	fi
done
if [ ! -f .package.error ]; then
	DEBIAN_FRONTEND=noninteractive apt-get purge -y ${APT_PURGE_OPTION} ${PACKAGES_TO_PURGE} >> .package.log 2>&1
	PACKAGE_PURGED=\$?
	if [ \${PACKAGE_PURGED} != 0 ]; then
		echo "${PACKAGES_TO_PURGE}" > .package.error
	fi
fi
+
		if ${DEBUG}; then sudo cat iso-chroot/usr/src/.package.log >> ${ISORESPINNER_LOGFILE}; fi
		if [ -f iso-chroot/usr/src/.package.error ]; then
			PACKAGE=$(sudo cat iso-chroot/usr/src/.package.error)
			sudo cat iso-chroot/usr/src/.package.log
			DISPLAY_MESSAGE "'${PACKAGE}' failed to purge correctly."
			sudo rm -f iso-chroot/usr/src/.package.error iso-chroot/usr/src/.package.log
			FORCED_EXIT
		else
			${PROCESSING_LIVE_SQUASH_LAYERS} && echo "Package '${PACKAGES_TO_PURGE}' purged ..." >> ${ISORESPINNER_LOGFILE}
			sudo rm -f iso-chroot/usr/src/.package.log
		fi
	done
}

function INSTALL_PACKAGES {
	DISPLAY_PROGRESS "Installing packages ..."
	cd ${WIP}
	sudo rm -f iso-chroot/usr/src/.package.log iso-chroot/usr/src/.package.error
	NEED_TO_REMOVE_DBUS=false
	for PACKAGE_ARRAY in $(seq 0 $((${#PACKAGES[@]}-1)))
	do
		PACKAGES_TO_INSTALL=${PACKAGES[${PACKAGE_ARRAY}]}
		if [ "${PACKAGES_TO_INSTALL}" == "cinnamon-desktop-environment" ]; then
			if [ ! -d iso-chroot/run/dbus ]; then
				sudo mkdir iso-chroot/run/dbus
				NEED_TO_REMOVE_DBUS=true
			fi
			sudo mount --bind /run/dbus iso-chroot/run/dbus
		fi
		sudo chroot iso-chroot /bin/bash > /dev/null 2>&1 <<+
export HOME=/root
export LC_ALL=C
trap '' SIGHUP SIGINT SIGTERM
cd /usr/src
if ${DEBUG}; then echo "Installing '${PACKAGES_TO_INSTALL}' ..." > .package.log; fi
for PACKAGE in ${PACKAGES_TO_INSTALL}
do
	if (! apt-cache show \${PACKAGE} > /dev/null 2>&1); then
		echo "Unable to locate package \${PACKAGE}" >> .package.log
		echo "\${PACKAGE}" > .package.error
		break
	fi
done
if [ ! -f .package.error ]; then
	DEBIAN_FRONTEND=noninteractive apt-get install -y ${PACKAGES_TO_INSTALL} >> .package.log 2>&1
	PACKAGE_INSTALLED=\$?
	if [ \${PACKAGE_INSTALLED} != 0 ]; then
		echo "${PACKAGES_TO_INSTALL}" > .package.error
	fi
fi
+
		if [ "${PACKAGES_TO_INSTALL}" == "cinnamon-desktop-environment" ]; then
			sudo umount iso-chroot/run/dbus
			if ${NEED_TO_REMOVE_DBUS}; then
				sudo rm -rf iso-chroot/run/dbus
				NEED_TO_REMOVE_DBUS=false
			fi
		fi
		if ${DEBUG}; then sudo cat iso-chroot/usr/src/.package.log >> ${ISORESPINNER_LOGFILE}; fi
		if [ -f iso-chroot/usr/src/.package.error ]; then
			PACKAGE=$(sudo cat iso-chroot/usr/src/.package.error)
			sudo cat iso-chroot/usr/src/.package.log
			DISPLAY_MESSAGE "'${PACKAGE}' failed to install correctly."
			sudo rm -f iso-chroot/usr/src/.package.error iso-chroot/usr/src/.package.log
			FORCED_EXIT
		else
			${PROCESSING_LIVE_SQUASH_LAYERS} && echo "Package '${PACKAGES_TO_INSTALL}' added ..." >> ${ISORESPINNER_LOGFILE}
			sudo rm -f iso-chroot/usr/src/.package.log
		fi
	done
}

function INSTALL_LOCAL_PACKAGES {
	DISPLAY_PROGRESS "Installing local packages ..."
	cd ${WIP}
	for LOCAL_PACKAGE_ARRAY in $(seq 0 $((${#FULLNAME_LOCAL_PACKAGES[@]}-1)))
	do
		for PACKAGE in ${FULLNAME_LOCAL_PACKAGES[${LOCAL_PACKAGE_ARRAY}]}
		do
			sudo cp ${PACKAGE} iso-chroot/usr/src
		done
	done
	sudo rm -f iso-chroot/usr/src/.package.log iso-chroot/usr/src/.package.error
	for LOCAL_PACKAGE_ARRAY in $(seq 0 $((${#BASENAME_LOCAL_PACKAGES[@]}-1)))
	do
		PACKAGES_TO_INSTALL=${BASENAME_LOCAL_PACKAGES[${LOCAL_PACKAGE_ARRAY}]}
		sudo chroot iso-chroot /bin/bash > /dev/null 2>&1 <<+
export HOME=/root
export LC_ALL=C
trap '' SIGHUP SIGINT SIGTERM
cd /usr/src
if ${DEBUG}; then echo "Installing package '${PACKAGES_TO_INSTALL}' ..." > .package.log; fi
DEBIAN_FRONTEND=noninteractive apt-get -y install ${PACKAGES_TO_INSTALL} >> .package.log 2>&1
PACKAGE_INSTALLED=\$?
if [ \${PACKAGE_INSTALLED} != 0 ]; then
	touch .package.error
else
	rm -f ${PACKAGES_TO_INSTALL}
fi
+
		if ${DEBUG}; then sudo cat iso-chroot/usr/src/.package.log >> ${ISORESPINNER_LOGFILE}; fi
		if [ -f iso-chroot/usr/src/.package.error ]; then
			sudo cat iso-chroot/usr/src/.package.log
			DISPLAY_MESSAGE "'${FULLNAME_LOCAL_PACKAGES[${LOCAL_PACKAGE_ARRAY}]}' failed to install correctly."
			sudo rm -f iso-chroot/usr/src/.package.error iso-chroot/usr/src/.package.log
			FORCED_EXIT
		else
			${PROCESSING_LIVE_SQUASH_LAYERS} && echo "Local package '${FULLNAME_LOCAL_PACKAGES[${LOCAL_PACKAGE_ARRAY}]}' added ..." >> ${ISORESPINNER_LOGFILE}
			sudo rm -f iso-chroot/usr/src/.package.log
		fi
	done
}

function ADD_FILES {
	DISPLAY_PROGRESS "Adding files/directories ..."
	cd ${WIP}
	sudo mkdir -p iso-chroot/usr/local/bin
	for FILE_ARRAY in $(seq 0 $((${#FULLNAME_ADDITIONAL_FILES[@]}-1)))
	do
		for FILES_TO_ADD in ${FULLNAME_ADDITIONAL_FILES[${FILE_ARRAY}]}
		do
			for ADDITIONAL_FILE in ${FILES_TO_ADD}
			do
				if [ -f ${ADDITIONAL_FILE} ]; then
					sudo cp ${ADDITIONAL_FILE} iso-chroot/usr/local/bin
					${PROCESSING_LIVE_SQUASH_LAYERS} && echo "File '${ADDITIONAL_FILE}' added ..." >> ${ISORESPINNER_LOGFILE}
				else
					sudo cp -a ${ADDITIONAL_FILE} iso-chroot/usr/local/bin
					${PROCESSING_LIVE_SQUASH_LAYERS} && echo "Directory '${ADDITIONAL_FILE}' added ..." >> ${ISORESPINNER_LOGFILE}
				fi
			done
		done
	done
}

function RUN_COMMANDS {
	DISPLAY_PROGRESS "Running commands ..."
	cd ${WIP}
	sudo rm -f iso-chroot/root/.command.log iso-chroot/root/.command.error
	for COMMAND_ARRAY in $(seq 0 $((${#COMMANDS[@]}-1)))
	do
		COMMAND="${COMMANDS[${COMMAND_ARRAY}]}"
		sudo chroot iso-chroot /bin/bash > /dev/null 2>&1 <<+
export HOME=/root
export LC_ALL=C
trap '' SIGHUP SIGINT SIGTERM
[[ \$PATH =~ .*/usr/local/bin:.* ]] || export PATH=/usr/local/bin:\$PATH
cd /root
if ${DEBUG}; then echo "Running '${COMMAND}' ..." > .command.log; fi
bash -c "${COMMAND}" >> .command.log 2>&1
COMMAND_SUCCESSFUL=\$?
if [ \${COMMAND_SUCCESSFUL} != 0 ]; then
	touch .command.error
fi
+
		if ${DEBUG}; then sudo cat iso-chroot/root/.command.log >> ${ISORESPINNER_LOGFILE}; fi
		if sudo -s test -f iso-chroot/root/.command.error; then
			sudo cat iso-chroot/root/.command.log
			DISPLAY_MESSAGE "'${COMMAND}' failed to run correctly."
			sudo rm -f iso-chroot/root/.command.error iso-chroot/root/.command.log
			FORCED_EXIT
		else
			${PROCESSING_LIVE_SQUASH_LAYERS} && echo "Command '${COMMAND}' ran ..." >> ${ISORESPINNER_LOGFILE}
			sudo rm -f iso-chroot/root/.command.log
		fi
	done
	for COMMAND_ARRAY in $(seq 0 $((${#COMMANDS[@]}-1)))
	do
		COMMAND="${COMMANDS[${COMMAND_ARRAY}]}"
		if [ "${COMMAND:0:16}" == "update-initramfs" -o "${COMMAND:0:39}" == "CASPER_GENERATE_UUID=1 update-initramfs" ]; then
			if ${PROCESSING_LIVE_SQUASH_LAYERS}; then
				UPDATE_INITRAMFS=true
				GET_LATEST_INITRD_AND_LATEST_VMLINUZ
				if [ -n "${LATEST_INITRD}" ]; then echo "ISO initramfs updated with '$(basename ${LATEST_INITRD})'." >> ${ISORESPINNER_LOGFILE}; fi
				if [ -n "${LATEST_VMLINUZ}" ]; then echo "ISO kernel updated with '$(basename ${LATEST_VMLINUZ})'." >> ${ISORESPINNER_LOGFILE}; fi
			fi
		fi
	done
}

function UPDATE_KERNEL_PARAMETERS {
	cd ${WIP}
	${PROCESSING_LIVE_SQUASH_LAYERS} && sudo cp iso-chroot/etc/default/grub iso-chroot/etc/default/grub.orig
	CURRENT_KERNEL_BOOT_PARAMETER=$(grep -m1 "^GRUB_CMDLINE_LINUX_DEFAULT=" iso-chroot/etc/default/grub)
	CURRENT_KERNEL_BOOT_PARAMETER=${CURRENT_KERNEL_BOOT_PARAMETER#GRUB_CMDLINE_LINUX_DEFAULT=}
	CURRENT_KERNEL_BOOT_PARAMETER=${CURRENT_KERNEL_BOOT_PARAMETER//\"/}
	if [ -n "${CURRENT_KERNEL_BOOT_PARAMETER}" ]; then
		if ${ADD_KERNEL_BOOT_PARAMETER}; then
			${PROCESSING_LIVE_SQUASH_LAYERS} && sudo sed -i "s/${CURRENT_KERNEL_BOOT_PARAMETER}/${CURRENT_KERNEL_BOOT_PARAMETER} ${KERNEL_BOOT_PARAMETER}/" iso-directory-structure/boot/grub/grub.cfg
			sudo sed -i "s/${CURRENT_KERNEL_BOOT_PARAMETER}/${CURRENT_KERNEL_BOOT_PARAMETER} ${KERNEL_BOOT_PARAMETER}/" iso-chroot/etc/default/grub
			${PROCESSING_LIVE_SQUASH_LAYERS} && echo "Kernel boot parameters '${KERNEL_BOOT_PARAMETER}' added ..." >> ${ISORESPINNER_LOGFILE}
		fi
		if ${DELETE_KERNEL_BOOT_PARAMETERS}; then
			${PROCESSING_LIVE_SQUASH_LAYERS} && sudo sed -i "s/ ${CURRENT_KERNEL_BOOT_PARAMETER}//" iso-directory-structure/boot/grub/grub.cfg
			if ${ADD_KERNEL_BOOT_PARAMETER}; then
				sudo sed -i "s/${CURRENT_KERNEL_BOOT_PARAMETER} //" iso-chroot/etc/default/grub
			else
				sudo sed -i "s/${CURRENT_KERNEL_BOOT_PARAMETER}//" iso-chroot/etc/default/grub
			fi
			${PROCESSING_LIVE_SQUASH_LAYERS} && echo "Initial kernel boot parameters '${CURRENT_KERNEL_BOOT_PARAMETER}' deleted ..." >> ${ISORESPINNER_LOGFILE}
		fi
	else
		if ${ADD_KERNEL_BOOT_PARAMETER}; then
			if ${PROCESSING_LIVE_SQUASH_LAYERS}; then
				if ${BOOT_CASPER}; then
					sudo sed -i "s/boot=casper/boot=casper ${KERNEL_BOOT_PARAMETER}/" iso-directory-structure/boot/grub/grub.cfg
				else
					if (! grep -sq ${PRESEED_SEED} iso-directory-structure/boot/grub/grub.cfg); then
						sudo sed -i "s/linux\(\s*\)\/casper\/\(\S*\)\(\s*\)/linux\1\/casper\/\2\3file=\/cdrom\/preseed\/${PRESEED_SEED}\3/" iso-directory-structure/boot/grub/grub.cfg
					fi
					sudo sed -i "s/${PRESEED_SEED}/${PRESEED_SEED} ${KERNEL_BOOT_PARAMETER}/" iso-directory-structure/boot/grub/grub.cfg
				fi
			fi
			sudo sed -i "s/^GRUB_CMDLINE_LINUX_DEFAULT=\"\"/GRUB_CMDLINE_LINUX_DEFAULT=\"${KERNEL_BOOT_PARAMETER}\"/" iso-chroot/etc/default/grub
			${PROCESSING_LIVE_SQUASH_LAYERS} && echo "Kernel boot parameters '${KERNEL_BOOT_PARAMETER}' added ..." >> ${ISORESPINNER_LOGFILE}
		fi
		if ${DELETE_KERNEL_BOOT_PARAMETERS}; then
			${PROCESSING_LIVE_SQUASH_LAYERS} && echo "No initial kernel boot parameters found for deletion ..." >> ${ISORESPINNER_LOGFILE}
		fi
	fi
}

function UPDATE_BOOTLOADER {
	DISPLAY_PROGRESS "Processing bootloader ..."
	cd ${WIP}
	# 20.04 and up no longer uses 'boot=casper' in 'grub.cfg' and now uses 'maybe-ubiquity'
	if $(grep -sqm1 "boot=casper" iso-directory-structure/boot/grub/grub.cfg); then
		BOOT_CASPER=true
	else
		BOOT_CASPER=false
	fi
	# check installer as Lubuntu started using 'calamares' instead of 'ubiquity' since 18.10
	if $(sudo chroot iso-chroot dpkg-query -W -f='${Status}\n' ubiquity 2> /dev/null | grep -sq ^install); then
		INSTALLER_IS_UBIQUITY=true
		INSTALLER_IS_CALAMARES=false
		INSTALLER_IS_SNAP=false
	elif $(sudo chroot iso-chroot dpkg-query -W -f='${Status}\n' calamares 2> /dev/null | grep -sq ^install); then 
		INSTALLER_IS_CALAMARES=true
		INSTALLER_IS_UBIQUITY=false
		INSTALLER_IS_SNAP=false
		if [ ! -d iso-chroot/etc/calamares ]; then
			DISPLAY_MESSAGE "ISO structure not compatible with Calamares installer."
			FORCED_EXIT
		else
			sudo sed -i 's/apt-cdrom add \(.*\)/apt-cdrom add \1 || exit 0/' iso-chroot/etc/calamares/modules/before_bootloader_context.conf
			sudo sed -i 's/apt-get update/apt-get update --allow-insecure-repositories/' iso-chroot/etc/calamares/modules/before_bootloader_context.conf
			sudo sed -i 's/apt install/apt install -o Acquire::AllowInsecureRepositories=true -o APT::Get::AllowUnauthenticated=true -o APT::Get::allow-remove-essential=true/' iso-chroot/etc/calamares/modules/before_bootloader_context.conf
			if ${GRUB_32}; then
				sudo sed -i '/shim-signed/,+1d' iso-chroot/etc/calamares/modules/before_bootloader_context.conf
			fi
		fi
	elif [ -f iso-chroot/var/lib/snapd/seed/assertions/ubuntu-desktop-installer_[0-9]*.assert ]; then
		INSTALLER_IS_UBIQUITY=false
		INSTALLER_IS_CALAMARES=false
		INSTALLER_IS_SNAP=true
	else
		DISPLAY_MESSAGE "Cannot determine installer used in ISO."
		FORCED_EXIT
	fi
	if ${ADD_KERNEL_BOOT_PARAMETER} || ${DELETE_KERNEL_BOOT_PARAMETERS}; then
		# use preseed file if missing from distro grub.cfg
		if (! grep -sq ${PRESEED_SEED} iso-directory-structure/boot/grub/grub.cfg); then
			if ${BOOT_CASPER}; then
				sudo sed -i "s/boot=casper/file=\/cdrom\/preseed\/${PRESEED_SEED} boot=casper/" iso-directory-structure/boot/grub/grub.cfg
			else
				sudo sed -i "s/linux\(\s*\)\/casper\/\(\S*\)\(\s*\)/linux\1\/casper\/\2\3file=\/cdrom\/preseed\/${PRESEED_SEED}\3/" iso-directory-structure/boot/grub/grub.cfg
			fi
		fi
		# and for completeness
		if [ -f iso-directory-structure/boot/grub/loopback.cfg ] && (! grep -sq ${PRESEED_SEED} iso-directory-structure/boot/grub/loopback.cfg); then
			if ${BOOT_CASPER}; then
				sudo sed -i "s/boot=casper/file=\/cdrom\/preseed\/${PRESEED_SEED} boot=casper/" iso-directory-structure/boot/grub/loopback.cfg
			else
				sudo sed -i "s/linux\(\s*\)\/casper\/\(\S*\)\(\s*\)/linux\1\/casper\/\2\3file=\/cdrom\/preseed\/${PRESEED_SEED}\3/" iso-directory-structure/boot/grub/loopback.cfg
			fi
		fi
		if ! ${INSTALLER_IS_SNAP}; then
			sudo cp iso-chroot/etc/default/grub iso-chroot/etc/default/grub.isorespinner
		fi
		# add preseed if missing from distro
		sudo mkdir -p iso-directory-structure/preseed && sudo chmod 555 iso-directory-structure/preseed && sudo touch iso-directory-structure/preseed/${PRESEED_SEED} && sudo chmod 444 iso-directory-structure/preseed/${PRESEED_SEED}
		if ! $(diff iso-chroot/etc/default/grub.orig iso-chroot/etc/default/grub > /dev/null 2>&1); then
			# create generic preseed file
			sudo cat <<+ | sudo tee -a iso-directory-structure/preseed/${PRESEED_SEED} > /dev/null
# Linuxium 'isorespinner.sh' isorespinner: Begin
# ubiquity	ubiquity/success_command string \\
# TARGET=MOUNT_POINT; \\
# mv \${TARGET}/etc/default/grub.isorespinner \${TARGET}/etc/default/grub
# Linuxium 'isorespinner.sh' isorespinner: End
+
			if ${INSTALLER_IS_UBIQUITY}; then
				sudo sed -i '/^# Linuxium.*Begin/,/^# Linuxium.*End/s/^# //' iso-directory-structure/preseed/${PRESEED_SEED}
				sudo sed -i 's/^Linuxium/# Linuxium/' iso-directory-structure/preseed/${PRESEED_SEED}
				sudo sed -i 's/TARGET=MOUNT_POINT/TARGET=\/target/' iso-directory-structure/preseed/${PRESEED_SEED}
			fi
			if ${INSTALLER_IS_CALAMARES}; then
				sudo sed '/^# Linuxium.*Begin/,/^# Linuxium.*End/!d;//d;s/# //;s/; \\$//;s/MOUNT_POINT/$1/;/^ubiquity/c #!/bin/sh' iso-directory-structure/preseed/${PRESEED_SEED} | sudo tee iso-chroot/etc/calamares/modules/isorespinner > /dev/null
				sudo sed -i '/^# Linuxium.*Begin/,/^# Linuxium.*End/d' iso-directory-structure/preseed/${PRESEED_SEED}
				sudo chmod 700 iso-chroot/etc/calamares/modules/isorespinner
				sudo sed -i "/id: logs/i - id: isorespinner\n\\ \\ module: shellprocess\n\\ \\ config: shellprocess_isorespinner.conf" iso-chroot/etc/calamares/settings.conf
				sudo sed -i "/packages/i \\ \\ - shellprocess@isorespinner" iso-chroot/etc/calamares/settings.conf
				sudo cat <<+ | sudo tee iso-chroot/etc/calamares/modules/shellprocess_isorespinner.conf > /dev/null
---
dontChroot: true
timeout: 10
script:
    - /etc/calamares/modules/isorespinner @@ROOT@@
    - rm -f @@ROOT@@/etc/calamares/modules/isorespinner @@ROOT@@/etc/calamares/modules/shellprocess_isorespinner.conf
+
			fi
			if ${INSTALLER_IS_SNAP}; then
				sudo sed -i '/^# Linuxium.*Begin/,/^# Linuxium.*End/d' iso-directory-structure/preseed/${PRESEED_SEED}
			fi
		fi
	fi
	sudo rm -f iso-chroot/etc/default/grub.orig
	if ${NEW_UBUNTU_LAYOUT}; then
		CD_BOOT_IMAGES=cd-boot-images-amd64
		CANDIDATE_CD_BOOT_IMAGES=$(sudo chroot iso-chroot apt-cache policy ${CD_BOOT_IMAGES} | grep -m1 Candidate)
		CANDIDATE_CD_BOOT_IMAGES=${CANDIDATE_CD_BOOT_IMAGES##  Candidate: }
		sudo wget --timeout=10 https://launchpad.net/ubuntu/${DISTRO_CODENAME}/amd64/${CD_BOOT_IMAGES}/${CANDIDATE_CD_BOOT_IMAGES}/+index -qO .index.html
		if [ -s .index.html ]; then
			CD_BOOT_IMAGES_PACKAGE=$(grep ${CD_BOOT_IMAGES}_${CANDIDATE_CD_BOOT_IMAGES} .index.html | sed 's/^.*href="//' | sed 's/">.*//')
			sudo rm -f .index.html
			if [ -n "${CD_BOOT_IMAGES_PACKAGE}" ]; then
				sudo wget --timeout=10 -q ${CD_BOOT_IMAGES_PACKAGE}
			fi
		fi
		if [ -s cd-boot-images-amd64*.deb ]; then
			sudo ar x cd-boot-images-amd64_*_all.deb
			# new compression used in packaging for 21.10 and up
			if [ "${DISTRO_RELEASE_NUMBER}" -ge 2110 ]; then
				sudo tar -I zstd -xf data.tar.zst
			else
				sudo tar xf data.tar.xz
			fi
			sudo dd if=usr/share/cd-boot-images-amd64/images/boot/grub/i386-pc/boot_hybrid.img bs=1 count=446 of=iso.mbr > /dev/null 2>&1
			sudo mv usr/share/cd-boot-images-amd64/images/boot/grub/efi.img iso.efi
			sudo rm -rf usr cd-boot-images-amd64_*_all.deb control.tar.* data.tar.* debian-binary
		else
			sudo dd if=${ISO} bs=1 count=446 of=iso.mbr > /dev/null 2>&1
			if [ ! -s iso.mbr ]; then
				DISPLAY_MESSAGE "Cannot extract MBR from ISO '${ISO}'"
				FORCED_EXIT
			fi
			sudo dd if=${ISO} skip=$(fdisk -l ${ISO} | fgrep '.iso2' | awk '{print $2}') count=$(fdisk -l ${ISO} | fgrep '.iso2 ' | awk '{print $4}') of=iso.efi > /dev/null 2>&1
			if [ ! -s iso.efi ]; then
				DISPLAY_MESSAGE "Cannot extract EFI from ISO '${ISO}'"
				FORCED_EXIT
			fi
		fi
	else
		sudo dd if=${ISO} bs=1 count=446 of=iso.mbr > /dev/null 2>&1
		if [ ! -s iso.mbr ]; then
			DISPLAY_MESSAGE "Cannot extract MBR from ISO '${ISO}'"
			FORCED_EXIT
		fi
		if [ -s iso-directory-structure/boot/grub/efi.img ]; then
			sudo cp iso-directory-structure/boot/grub/efi.img iso.efi
		else
			sudo dd if=${ISO} skip=$(fdisk -l ${ISO} | fgrep '.iso2' | awk '{print $2}') count=$(fdisk -l ${ISO} | fgrep '.iso2 ' | awk '{print $4}') of=iso.efi > /dev/null 2>&1
			if [ ! -s iso.efi ]; then
				DISPLAY_MESSAGE "Cannot extract EFI from ISO '${ISO}'"
				FORCED_EXIT
			fi
		fi
	fi
	if ${GRUB_32}; then
		if [ ! -f iso-directory-structure/dists/${DISTRO_CODENAME}/main/binary-amd64/${DISTRO_PACKAGES} ]; then
			DISPLAY_MESSAGE "Cannot add 32-bit GRUB packages."
			FORCED_EXIT
		else
			DISPLAY_PROGRESS "Adding 32-bit GRUB bootloader ..."
		fi
		if ${INSTALLER_IS_SNAP}; then
			INSTALLED_LINUX_PACKAGES=$(sudo chroot iso-chroot apt-cache policy linux-generic* | grep -B1 'Installed:' | sed '/^--$/d' | paste - - | grep -v '(none)' | sed 's/:.*//')
			if [ -z "${INSTALLED_LINUX_PACKAGES}" ]; then
				LINUX_PACKAGE="linux-generic"
			else
				for LINUX_PACKAGE in ${INSTALLED_LINUX_PACKAGES}
				do
					if [ "${LINUX_PACKAGE}" == "linux-generic" ]; then
						break
					fi
				done
			fi
		fi
		GRUB_EFI_IA32=grub-efi-ia32
		CANDIDATE_GRUB_EFI_IA32=$(sudo chroot iso-chroot apt-cache policy ${GRUB_EFI_IA32} | grep -m1 Candidate)
		CANDIDATE_GRUB_EFI_IA32=${CANDIDATE_GRUB_EFI_IA32##  Candidate: }
		GRUB_EFI_IA32_BIN=grub-efi-ia32-bin
		CANDIDATE_GRUB_EFI_IA32_BIN=$(sudo chroot iso-chroot apt-cache policy ${GRUB_EFI_IA32_BIN} | grep -m1 Candidate)
		CANDIDATE_GRUB_EFI_IA32_BIN=${CANDIDATE_GRUB_EFI_IA32_BIN##  Candidate: }
		sudo wget --timeout=10 https://launchpad.net/ubuntu/${DISTRO_CODENAME}/amd64/${GRUB_EFI_IA32}/${CANDIDATE_GRUB_EFI_IA32}/+index -qO .index.html
		if [ -s .index.html ]; then
			GRUB_EFI_PACKAGE_TO_DOWNLOAD=$(grep ${GRUB_EFI_IA32}_${CANDIDATE_GRUB_EFI_IA32} .index.html | sed 's/^.*href="//' | sed 's/">.*//')
			sudo rm -f .index.html
			if [ -n "${GRUB_EFI_PACKAGE_TO_DOWNLOAD}" ]; then
				sudo wget --timeout=10 -q ${GRUB_EFI_PACKAGE_TO_DOWNLOAD}
			fi
		fi
		if [ -s grub-efi-ia32*.deb ]; then
			sudo wget --timeout=10 https://launchpad.net/ubuntu/${DISTRO_CODENAME}/amd64/${GRUB_EFI_IA32_BIN}/${CANDIDATE_GRUB_EFI_IA32_BIN}/+index -qO .index.html
			if [ -s .index.html ]; then
				GRUB_EFI_PACKAGE_TO_DOWNLOAD=$(grep ${GRUB_EFI_IA32_BIN}_${CANDIDATE_GRUB_EFI_IA32_BIN} .index.html | sed 's/^.*href="//' | sed 's/">.*//')
				sudo rm -f .index.html
				if [ -n "${GRUB_EFI_PACKAGE_TO_DOWNLOAD}" ]; then
					sudo wget --timeout=10 -q ${GRUB_EFI_PACKAGE_TO_DOWNLOAD}
				fi
			fi
			if [ -s grub-efi-ia32-bin*.deb ]; then
				if ${NEW_UBUNTU_LAYOUT}; then
					if [ -d iso-directory-structure/pool/main ]; then
						if [ ! -d iso-directory-structure/pool/main/g/grub2 ]; then
							sudo mkdir -p iso-directory-structure/pool/main/g/grub2
							sudo chmod 555 iso-directory-structure/pool/main/g iso-directory-structure/pool/main/g/grub2
						fi
					else
						DISPLAY_MESSAGE "Could not add 32-bit GRUB packages."
						FORCED_EXIT
					fi
				fi
				sudo rm -f iso-directory-structure/pool/main/g/grub2/grub-efi-ia32*.deb
				GRUB_PACKAGES=$(ls -C1 grub-efi-ia32*.deb | xargs)
				sudo mv grub-efi-ia32*.deb iso-directory-structure/pool/main/g/grub2
				sudo chmod 444 iso-directory-structure/pool/main/g/grub2/grub-efi-ia32*.deb
				if ${DEBUG}; then echo "Adding 32-bit GRUB packages '${GRUB_PACKAGES}' ..." >> ${ISORESPINNER_LOGFILE}; fi
			else
				DISPLAY_WARNING "Failed to add 32-bit GRUB packages ..."
 				sudo rm -f grub-efi-ia32*.deb
			fi
		else
			DISPLAY_WARNING "Failed to add 32-bit GRUB packages ..."
 			sudo rm -f grub-efi-ia32*.deb
		fi
		EFI_CURRENT_SIZE=$(du -sxb iso.efi | awk '{print $1}')
		EFI_GRUB_SIZE=$(du -sxb grub_bootia32.efi | awk '{print $1}')
		EFI_REQUIRED_SIZE=$((EFI_CURRENT_SIZE+EFI_GRUB_SIZE))
		sudo mkdir mnt
		sudo mount iso.efi mnt
		EFI_DIRECTORY=$(ls mnt | grep -i "^efi$")
		sudo cp -a mnt/${EFI_DIRECTORY} .
		sudo umount mnt
		sudo rm -f iso.efi
		sudo dd if=/dev/zero of=iso.efi bs=1 count=${EFI_REQUIRED_SIZE} > /dev/null 2>&1
		sudo mkdosfs iso.efi > /dev/null 2>&1
		sudo mount iso.efi mnt
		sudo cp -a ${EFI_DIRECTORY} mnt
		sudo cp grub_bootia32.efi mnt/${EFI_DIRECTORY}/boot/bootia32.efi
		sudo umount mnt
		if ${NEW_UBUNTU_LAYOUT}; then
			# add preseed if missing from distro
			sudo mkdir -p iso-directory-structure/preseed && sudo chmod 555 iso-directory-structure/preseed && sudo touch iso-directory-structure/preseed/${PRESEED_SEED} && sudo chmod 444 iso-directory-structure/preseed/${PRESEED_SEED}
			if (sudo grep -sq '^# Linuxium' iso-directory-structure/preseed/${PRESEED_SEED}); then
				sudo sed -i '$d' iso-directory-structure/preseed/${PRESEED_SEED}
				sudo sed -i '$ s/$/; \\/' iso-directory-structure/preseed/${PRESEED_SEED}
			else
				sudo cat <<+ | sudo tee -a iso-directory-structure/preseed/${PRESEED_SEED} > /dev/null
# Linuxium 'isorespinner.sh' isorespinner: Begin
# ubiquity	ubiquity/success_command string \\
+
			fi
			sudo cat <<+ | sudo tee -a iso-directory-structure/preseed/${PRESEED_SEED} > /dev/null
# TARGET=MOUNT_POINT; \\
# if [ \$(cat /sys/firmware/efi/fw_platform_size) = 32 ]; then \\
# mount --bind /proc \${TARGET}/proc; \\
# mount --bind /sys \${TARGET}/sys; \\
# mount --bind /dev \${TARGET}/dev; \\
# mount --bind /dev/pts \${TARGET}/dev/pts; \\
# mount --bind /run \${TARGET}/run; \\
# mount --bind /sys/firmware/efi/efivars \${TARGET}/sys/firmware/efi/efivars; \\
# cp /cdrom/pool/main/g/grub2/grub-efi-ia32_*.deb \${TARGET}/usr/src/grub-efi-ia32.deb; \\
# cp /cdrom/pool/main/g/grub2/grub-efi-ia32-bin_*.deb \${TARGET}/usr/src/grub-efi-ia32-bin.deb; \\
# echo "$(basename ${0}): Installing 32-bit grub bootloader"; \\
# for PACKAGE in \$(dpkg -l shim-signed 2> /dev/null | grep '^ii' | awk '{print \$2}'); do \\
# chroot \${TARGET} apt -y purge --allow-remove-essential \${PACKAGE} > /dev/null 2>&1; done; \\
# for PACKAGE in \$(dpkg -l grub-efi-amd64* 2> /dev/null | grep '^ii' | awk '{print \$2}'); do \\
# chroot \${TARGET} apt -y purge --allow-remove-essential \${PACKAGE} > /dev/null 2>&1; done; \\
# if chroot \${TARGET} apt -y install --allow-remove-essential /usr/src/grub-efi-ia32.deb /usr/src/grub-efi-ia32-bin.deb > \${TARGET}/usr/src/.package.log 2>&1; then \\
# INSTALL_DEVICE=/dev/\$(lsblk -no pkname \$(mount | grep \${TARGET}/boot/efi | awk '{print \$1}')); \\
# echo "$(basename ${0}): Running chroot \${TARGET} grub-install --force --target=i386-efi \\"\${INSTALL_DEVICE}\\""; \\
# chroot \${TARGET} grub-install --force --target=i386-efi \${INSTALL_DEVICE}; \\
# else echo "$(basename ${0}): Failed to install:"; cat \${TARGET}/usr/src/.package.log; fi; \\
# rm -f \${TARGET}/usr/src/.package.log \${TARGET}/usr/src/grub-efi-ia32.deb \${TARGET}/usr/src/grub-efi-ia32-bin.deb; \\
# umount -f \${TARGET}/sys/firmware/efi/efivars; \\
# umount -f \${TARGET}/run; \\
# umount -f \${TARGET}/dev/pts; \\
# umount -f \${TARGET}/dev; \\
# umount -f \${TARGET}/sys; \\
# umount -f \${TARGET}/proc; \\
# cp -a /var/log/syslog \${TARGET}/var/log/installer/syslog; \\
# fi
# Linuxium 'isorespinner.sh' isorespinner: End
+
			if ${INSTALLER_IS_UBIQUITY}; then
				sudo sed -i '/^# Linuxium.*Begin/,/^# Linuxium.*End/s/^# //' iso-directory-structure/preseed/${PRESEED_SEED}
				sudo sed -i 's/^Linuxium/# Linuxium/' iso-directory-structure/preseed/${PRESEED_SEED}
				sudo sed -i 's/TARGET=MOUNT_POINT/TARGET=\/target/' iso-directory-structure/preseed/${PRESEED_SEED}
			fi
			if ${INSTALLER_IS_CALAMARES}; then
				sudo sed -i '/^# Linuxium.*Begin/,/^# Linuxium.*End/d' iso-directory-structure/preseed/${PRESEED_SEED}
			fi
			if ${INSTALLER_IS_SNAP}; then
				sudo sed -i '/^# Linuxium.*Begin/,/^# Linuxium.*End/d' iso-directory-structure/preseed/${PRESEED_SEED}
			fi
		fi
		sudo rmdir mnt
		sudo rm -rf ${EFI_DIRECTORY}
		sudo cp -a grub/i386-efi iso-directory-structure/boot/grub
		EFI_DIRECTORY=$(ls iso-directory-structure | grep -i "^efi$")
		BOOT_DIRECTORY=$(ls iso-directory-structure/${EFI_DIRECTORY} | grep -i "^boot$")
		sudo cp efi_bootia32.efi iso-directory-structure/EFI/${BOOT_DIRECTORY}/bootia32.efi
		if ! ${NEW_UBUNTU_LAYOUT}; then
			sudo rm -f iso-directory-structure/boot/grub/efi.img
			sudo cp iso.efi iso-directory-structure/boot/grub/efi.img
			# as 20.10 and up no longer contains this grub.cfg file
			sudo cp iso-directory-structure/boot/grub/x86_64-efi/grub.cfg iso-directory-structure/boot/grub/i386-efi
		fi
		echo "32-bit GRUB bootloader added ..." >> ${ISORESPINNER_LOGFILE}
	fi
}

function UPDATE_GRUB_PACKAGES {
	cd ${WIP}
	sudo rm -f iso-chroot/usr/src/.grub_packages iso-chroot/usr/src/.grub_packages.log iso-chroot/usr/src/.grub_packages.error
	sudo chroot iso-chroot /bin/bash > /dev/null 2>&1 <<+
export HOME=/root
export LC_ALL=C
trap '' SIGHUP SIGINT SIGTERM
cd /usr/src
GRUB_PACKAGES=\$(dpkg -l | grep grub | grep ^ii | awk '{print \$2}' | xargs)
echo "\${GRUB_PACKAGES}" > .grub_packages
if ${DEBUG}; then echo "Updating GRUB packages '\${GRUB_PACKAGES}' ..." > .grub_packages.log; fi
DEBIAN_FRONTEND=noninteractive apt-get install -y -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" \${GRUB_PACKAGES} >> .grub_packages.log 2>&1
PACKAGE_INSTALLED=\$?
if [ \${PACKAGE_INSTALLED} != 0 ]; then
	touch .grub_packages.error
fi
+
	GRUB_PACKAGES=$(sudo cat iso-chroot/usr/src/.grub_packages)
	if ${DEBUG}; then sudo cat iso-chroot/usr/src/.grub_packages.log >> ${ISORESPINNER_LOGFILE}; fi
	if [ -f iso-chroot/usr/src/.grub_packages.error ]; then
		sudo cat iso-chroot/usr/src/.grub_packages.log
		DISPLAY_MESSAGE "GRUB packages '${GRUB_PACKAGES}' failed to update correctly."
		sudo rm -f iso-chroot/usr/src/.grub_packages iso-chroot/usr/src/.grub_packages.log iso-chroot/usr/src/.grub_packages.error
		FORCED_EXIT
	else
		${PROCESSING_LIVE_SQUASH_LAYERS} && echo "GRUB packages updated ..." >> ${ISORESPINNER_LOGFILE}
		sudo rm -f iso-chroot/usr/src/.grub_packages iso-chroot/usr/src/.grub_packages.log
	fi
}

function UPDATE_ISO_POOL_PACKAGES {
	DISPLAY_PROGRESS "Updating ISO repositories ..."
	cd ${WIP}
	if [ -d "${WIP}/iso-directory-structure/pool" ]; then
		sudo mkdir iso-chroot/usr/src/.isorespinner.$$.pool
		cd iso-chroot/usr/src/.isorespinner.$$.pool
		for POOL_PACKAGE in $(find ${WIP}/iso-directory-structure/pool -name \*.deb)
		do
			POOL_PACKAGE_PATH=$(dirname ${POOL_PACKAGE})
			DEBIAN_FILE=$(basename ${POOL_PACKAGE})
			PACKAGE=${DEBIAN_FILE%%_*}
			ARCHITECTURE=${DEBIAN_FILE##*_}
			ARCHITECTURE=${ARCHITECTURE%.deb}
			PACKAGE_CANDIDATE=$(sudo chroot ${WIP}/iso-chroot apt-cache policy ${PACKAGE} | grep -m1 Candidate)
			PACKAGE_CANDIDATE=${PACKAGE_CANDIDATE##  Candidate: }
			if [[ ${PACKAGE_CANDIDATE} =~ ":" ]]; then
				PACKAGE_CANDIDATE=${PACKAGE_CANDIDATE//:/_}
			fi
			POOL_CANDIDATE=${DEBIAN_FILE#*_}
			POOL_CANDIDATE=${POOL_CANDIDATE%_*}
			if [ "${ARCHITECTURE}" == "i386" ]; then
				if ${DEBUG}; then echo "ISO pool package '${PACKAGE}' skipped for architecture '${ARCHITECTURE}' ..." >> ${ISORESPINNER_LOGFILE}; fi
			else
				if [ "${POOL_CANDIDATE}" != "${PACKAGE_CANDIDATE}" ]; then
					sudo chroot ${WIP}/iso-chroot bash -c "cd /usr/src/.isorespinner.$$.pool; apt-get download -y ${PACKAGE}" > /dev/null 2>&1
					if [ -f ${PACKAGE}_*.deb ]; then
						sudo rm -f ${POOL_PACKAGE}
						sudo mv $(ls ${PACKAGE}*.deb) ${POOL_PACKAGE_PATH}/$(ls ${PACKAGE}*.deb | sed 's/%3a/_/g')
						if ${DEBUG}; then echo "ISO pool package '${PACKAGE}' updated ..." >> ${ISORESPINNER_LOGFILE}; fi
					fi
				fi
			fi
		done
		cd ${WIP}
		sudo rm -rf iso-chroot/usr/src/.isorespinner.$$.pool
		sudo mkdir dpkg-dev
		if ! $(command -v dpkg-scanpackages > /dev/null 2>&1); then
			sudo apt-get download -y dpkg-dev > /dev/null 2>&1
			sudo dpkg-deb -x dpkg-dev_*.deb dpkg-dev
			sudo rm -f dpkg-dev_*.deb
			DPKG_DEV_PATH="../dpkg-dev/usr/bin"
		else
			DPKG_DEV_PATH=$(dirname $(type dpkg-scanpackages | awk '{print $3}'))
		fi
		if [ ! -f iso-directory-structure/dists/${DISTRO_CODENAME}/main/binary-amd64/${DISTRO_PACKAGES} ]; then
			DISPLAY_MESSAGE "Cannot update ISO pool packages."
			FORCED_EXIT
		fi
		cd iso-directory-structure
		for POOL_REPOSITORIES in pool/*
		do
			POOL_REPOSITORY=${POOL_REPOSITORIES#pool/}
			if [ ! -d "dists/${DISTRO_CODENAME}/${POOL_REPOSITORY}" ]; then
				continue
			fi
			COMPRESSED_PACKAGES_OLD_MD5SUM=$(md5sum dists/${DISTRO_CODENAME}/${POOL_REPOSITORY}/binary-amd64/${DISTRO_PACKAGES} | awk '{print $1}')
			COMPRESSED_PACKAGES_OLD_SHA1SUM=$(sha1sum dists/${DISTRO_CODENAME}/${POOL_REPOSITORY}/binary-amd64/${DISTRO_PACKAGES} | awk '{print $1}')
			COMPRESSED_PACKAGES_OLD_SHA256SUM=$(sha256sum dists/${DISTRO_CODENAME}/${POOL_REPOSITORY}/binary-amd64/${DISTRO_PACKAGES} | awk '{print $1}')
			COMPRESSED_PACKAGES_OLD_SIZE=$(stat -c %s dists/${DISTRO_CODENAME}/${POOL_REPOSITORY}/binary-amd64/${DISTRO_PACKAGES})
			sudo rm -f dists/${DISTRO_CODENAME}/${POOL_REPOSITORY}/binary-amd64/Packages
			sudo ${ZIP_COMMAND} -d -c dists/${DISTRO_CODENAME}/${POOL_REPOSITORY}/binary-amd64/${DISTRO_PACKAGES} | sudo tee dists/${DISTRO_CODENAME}/${POOL_REPOSITORY}/binary-amd64/Packages > /dev/null
			PACKAGES_OLD_MD5SUM=$(md5sum dists/${DISTRO_CODENAME}/${POOL_REPOSITORY}/binary-amd64/Packages | awk '{print $1}')
			PACKAGES_OLD_SHA1SUM=$(sha1sum dists/${DISTRO_CODENAME}/${POOL_REPOSITORY}/binary-amd64/Packages | awk '{print $1}')
			PACKAGES_OLD_SHA256SUM=$(sha256sum dists/${DISTRO_CODENAME}/${POOL_REPOSITORY}/binary-amd64/Packages | awk '{print $1}')
			PACKAGES_OLD_SIZE=$(stat -c %s dists/${DISTRO_CODENAME}/${POOL_REPOSITORY}/binary-amd64/Packages)
			sudo rm -f dists/${DISTRO_CODENAME}/${POOL_REPOSITORY}/binary-amd64/Packages
			sudo ${DPKG_DEV_PATH}/dpkg-scanpackages ${POOL_REPOSITORIES} 2> /dev/null | sudo tee dists/${DISTRO_CODENAME}/${POOL_REPOSITORY}/binary-amd64/Packages > /dev/null
			PACKAGES_NEW_MD5SUM=$(md5sum dists/${DISTRO_CODENAME}/${POOL_REPOSITORY}/binary-amd64/Packages | awk '{print $1}')
			PACKAGES_NEW_SHA1SUM=$(sha1sum dists/${DISTRO_CODENAME}/${POOL_REPOSITORY}/binary-amd64/Packages | awk '{print $1}')
			PACKAGES_NEW_SHA256SUM=$(sha256sum dists/${DISTRO_CODENAME}/${POOL_REPOSITORY}/binary-amd64/Packages | awk '{print $1}')
			PACKAGES_NEW_SIZE=$(stat -c %s dists/${DISTRO_CODENAME}/${POOL_REPOSITORY}/binary-amd64/Packages)
			sudo rm -f dists/${DISTRO_CODENAME}/${POOL_REPOSITORY}/binary-amd64/${DISTRO_PACKAGES}
			sudo ${ZIP_COMMAND} -c dists/${DISTRO_CODENAME}/${POOL_REPOSITORY}/binary-amd64/Packages | sudo tee dists/${DISTRO_CODENAME}/${POOL_REPOSITORY}/binary-amd64/${DISTRO_PACKAGES} > /dev/null
			COMPRESSED_PACKAGES_NEW_MD5SUM=$(md5sum dists/${DISTRO_CODENAME}/${POOL_REPOSITORY}/binary-amd64/${DISTRO_PACKAGES} | awk '{print $1}')
			COMPRESSED_PACKAGES_NEW_SHA1SUM=$(sha1sum dists/${DISTRO_CODENAME}/${POOL_REPOSITORY}/binary-amd64/${DISTRO_PACKAGES} | awk '{print $1}')
			COMPRESSED_PACKAGES_NEW_SHA256SUM=$(sha256sum dists/${DISTRO_CODENAME}/${POOL_REPOSITORY}/binary-amd64/${DISTRO_PACKAGES} | awk '{print $1}')
			COMPRESSED_PACKAGES_NEW_SIZE=$(stat -c %s dists/${DISTRO_CODENAME}/${POOL_REPOSITORY}/binary-amd64/${DISTRO_PACKAGES})
			sudo rm -f dists/${DISTRO_CODENAME}/${POOL_REPOSITORY}/binary-amd64/Packages
			OLD_LINE=$(echo ${PACKAGES_OLD_MD5SUM} ${PACKAGES_OLD_SIZE} ${POOL_REPOSITORY}/binary-amd64/Packages | awk '{printf "%33s%9s %s\n", $1, $2, $3}')
			NEW_LINE=$(echo ${PACKAGES_NEW_MD5SUM} ${PACKAGES_NEW_SIZE} ${POOL_REPOSITORY}/binary-amd64/Packages | awk '{printf "%33s%9s %s\n", $1, $2, $3}')
			sudo sed -i "s?${OLD_LINE}?${NEW_LINE}?" dists/${DISTRO_CODENAME}/Release
			OLD_LINE=$(echo ${PACKAGES_OLD_SHA1SUM} ${PACKAGES_OLD_SIZE} ${POOL_REPOSITORY}/binary-amd64/Packages | awk '{printf "%41s%9s %s\n", $1, $2, $3}')
			NEW_LINE=$(echo ${PACKAGES_NEW_SHA1SUM} ${PACKAGES_NEW_SIZE} ${POOL_REPOSITORY}/binary-amd64/Packages | awk '{printf "%41s%9s %s\n", $1, $2, $3}')
			sudo sed -i "s?${OLD_LINE}?${NEW_LINE}?" dists/${DISTRO_CODENAME}/Release
			OLD_LINE=$(echo ${PACKAGES_OLD_SHA256SUM} ${PACKAGES_OLD_SIZE} ${POOL_REPOSITORY}/binary-amd64/Packages | awk '{printf "%65s%9s %s\n", $1, $2, $3}')
			NEW_LINE=$(echo ${PACKAGES_NEW_SHA256SUM} ${PACKAGES_NEW_SIZE} ${POOL_REPOSITORY}/binary-amd64/Packages | awk '{printf "%65s%9s %s\n", $1, $2, $3}')
			sudo sed -i "s?${OLD_LINE}?${NEW_LINE}?" dists/${DISTRO_CODENAME}/Release
			OLD_LINE=$(echo ${COMPRESSED_PACKAGES_OLD_MD5SUM} ${COMPRESSED_PACKAGES_OLD_SIZE} ${POOL_REPOSITORY}/binary-amd64/${DISTRO_PACKAGES} | awk '{printf "%33s%9s %s\n", $1, $2, $3}')
			NEW_LINE=$(echo ${COMPRESSED_PACKAGES_NEW_MD5SUM} ${COMPRESSED_PACKAGES_NEW_SIZE} ${POOL_REPOSITORY}/binary-amd64/${DISTRO_PACKAGES} | awk '{printf "%33s%9s %s\n", $1, $2, $3}')
			sudo sed -i "s?${OLD_LINE}?${NEW_LINE}?" dists/${DISTRO_CODENAME}/Release
			OLD_LINE=$(echo ${COMPRESSED_PACKAGES_OLD_SHA1SUM} ${COMPRESSED_PACKAGES_OLD_SIZE} ${POOL_REPOSITORY}/binary-amd64/${DISTRO_PACKAGES} | awk '{printf "%41s%9s %s\n", $1, $2, $3}')
			NEW_LINE=$(echo ${COMPRESSED_PACKAGES_NEW_SHA1SUM} ${COMPRESSED_PACKAGES_NEW_SIZE} ${POOL_REPOSITORY}/binary-amd64/${DISTRO_PACKAGES} | awk '{printf "%41s%9s %s\n", $1, $2, $3}')
			sudo sed -i "s?${OLD_LINE}?${NEW_LINE}?" dists/${DISTRO_CODENAME}/Release
			OLD_LINE=$(echo ${COMPRESSED_PACKAGES_OLD_SHA256SUM} ${COMPRESSED_PACKAGES_OLD_SIZE} ${POOL_REPOSITORY}/binary-amd64/${DISTRO_PACKAGES} | awk '{printf "%65s%9s %s\n", $1, $2, $3}')
			NEW_LINE=$(echo ${COMPRESSED_PACKAGES_NEW_SHA256SUM} ${COMPRESSED_PACKAGES_NEW_SIZE} ${POOL_REPOSITORY}/binary-amd64/${DISTRO_PACKAGES} | awk '{printf "%65s%9s %s\n", $1, $2, $3}')
			sudo sed -i "s?${OLD_LINE}?${NEW_LINE}?" dists/${DISTRO_CODENAME}/Release
		done
		# and because 'Release' has now been modified ...
		# sudo rm -f dists/${DISTRO_CODENAME}/Release.gpg
		cd ..
		sudo rm -rf dpkg-dev
	fi
	echo "ISO repositories updated ..." >> ${ISORESPINNER_LOGFILE}
}

function UPDATE_FILESYSTEM_MANIFEST_SIZE {
	DISPLAY_PROGRESS "Updating filesystem manifest ..."
	cd ${WIP}
	if ${NEW_CASPER_LAYOUT}; then
		SQUASH_NAME=$(basename "${SQUASHFS%.squashfs}")
		PARENT_SQUASH_NAME=${SQUASH_NAME%.*}
		MANIFEST_FULL="iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/${SQUASH_NAME}.manifest.full"
		PARENT_MANIFEST_FULL="iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/${PARENT_SQUASH_NAME}.manifest.full"
		sudo chroot iso-chroot dpkg-query -W | sudo tee "${MANIFEST_FULL}" > /dev/null
		diff -U 3 --label "${PARENT_SQUASH_NAME}.manifest.full" --label "${SQUASH_NAME}.manifest.full" "${PARENT_MANIFEST_FULL}" "${MANIFEST_FULL}" | sudo tee "iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/${SQUASH_NAME}.manifest" > /dev/null || true
		LAYER_TYPE=${SQUASHFS_TYPE,,}
		diff --changed-group-format='%>' --unchanged-group-format='' "${PARENT_MANIFEST_FULL}" "${MANIFEST_FULL}" | sudo tee packages.${LAYER_TYPE}.added > /dev/null
		diff --changed-group-format='%<' --unchanged-group-format='' "${PARENT_MANIFEST_FULL}" "${MANIFEST_FULL}" | sudo tee packages.${LAYER_TYPE}.removed > /dev/null
		SQUASHFS_SIZE=$(sudo du -sb --exclude=${SQUASHFS}/proc --exclude=${SQUASHFS}/dev --exclude=${SQUASHFS}/run --exclude=${SQUASHFS}/tmp ${SQUASHFS} | cut -f1)
		echo ${SQUASHFS_SIZE} | sudo tee "iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/${SQUASH_NAME}.size" > /dev/null
		sudo chmod 444 "${MANIFEST_FULL}" "iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/${SQUASH_NAME}.manifest" "iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/${SQUASH_NAME}.size"
		sudo rm -f pre-filesystem.${FILESYSTEM_FILES}
		return
	fi
	# recreate filesystem.manifest
	sudo grep '^snap:' pre-filesystem.${FILESYSTEM_FILES} | sudo tee snaps.${FILESYSTEM_FILES} > /dev/null
	sudo rm -f iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/filesystem.${FILESYSTEM_FILES}
	sudo chroot iso-chroot dpkg-query -W | sudo tee iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/filesystem.${FILESYSTEM_FILES} > /dev/null
	sudo cat snaps.${FILESYSTEM_FILES} | sudo tee -a iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/filesystem.${FILESYSTEM_FILES} > /dev/null
	sudo chmod 444 iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/filesystem.${FILESYSTEM_FILES}
	sudo rm -f snaps.${FILESYSTEM_FILES}
	# packages changed in the filesystem
	LAYER_TYPE=${SQUASHFS_TYPE,,}
	for LAYERS in ${LAYER_TYPE}
	do
		if ${INTERACTIVE}; then
			diff --changed-group-format='%>' --unchanged-group-format='' pre-filesystem-${LAYERS}.${FILESYSTEM_FILES} post-filesystem-${LAYERS}.${FILESYSTEM_FILES} | sudo tee packages.${LAYERS}.added > /dev/null
			diff --changed-group-format='%<' --unchanged-group-format='' pre-filesystem-${LAYERS}.${FILESYSTEM_FILES} post-filesystem-${LAYERS}.${FILESYSTEM_FILES} | sudo tee packages.${LAYERS}.removed > /dev/null
			sudo rm -f pre-filesystem-${LAYERS}.${FILESYSTEM_FILES} post-filesystem-${LAYERS}.${FILESYSTEM_FILES}
		else
			diff --changed-group-format='%>' --unchanged-group-format='' pre-filesystem.${FILESYSTEM_FILES} iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/filesystem.${FILESYSTEM_FILES} | sudo tee packages.${LAYERS}.added > /dev/null
			diff --changed-group-format='%<' --unchanged-group-format='' pre-filesystem.${FILESYSTEM_FILES} iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/filesystem.${FILESYSTEM_FILES} | sudo tee packages.${LAYERS}.removed > /dev/null
		fi
	done
	sudo rm -f pre-filesystem.${FILESYSTEM_FILES}
	if ${INTERACTIVE}; then
		if ! $(diff packages.${LAYER_TYPE##* }.added packages.${LAYER_TYPE%% *}.added > /dev/null 2>&1) || ! $(diff packages.${LAYER_TYPE##* }.removed packages.${LAYER_TYPE%% *}.removed > /dev/null 2>&1); then
			DISPLAY_WARNING "Integrity of the respun ISO could be compromised as the '--interactive' option resulted in the 'live' layer with different packages to the '${LAYER_TYPE%% *}' language layer."
		fi
	fi
	# recreate filesystem.size
	sudo rm -f iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/filesystem.size
	ISO_CHROOT_SIZE=$(sudo du -sb --exclude=iso-chroot/proc --exclude=iso-chroot/dev --exclude=iso-chroot/run --exclude=iso-chroot/tmp iso-chroot | cut -f1)
	echo ${ISO_CHROOT_SIZE} | sudo tee iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/filesystem.size > /dev/null
	sudo chmod 444 iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/filesystem.size
}

function UNMOUNT_ISORESPINNER_PARTITION {
	cd ${WIP}
	UMOUNT ${ISORESPINNER_PARTITION}
	sudo losetup -d ${LOOP_ISORESPINNER} > /dev/null 2>&1
	LOOP_ISORESPINNER=""
}

function UNMOUNT_ISO_CHROOT {
	cd ${WIP}
	RESTORE_KEY_ISO_FILES
	${PROCESSING_LIVE_SQUASH_LAYERS} && UPDATE_ISO_KERNEL_AND_INITRAMFS
	UMOUNT iso-chroot
	sudo rm -rf iso-chroot
}

function UNMOUNT_SQUASHFS {
	cd ${WIP}
	for SQUASHFS in ${MOUNTED_SQUASHFS}
	do
		UMOUNT ${SQUASHFS}
		sudo rm -rf ${SQUASHFS}
	done
	for LOOP_DEVICE in ${LOOP_SQUASH}
	do
		sudo losetup -d ${LOOP_DEVICE} > /dev/null 2>&1
	done
	LOOP_SQUASH=""
	for LAYERS in ${SQUASHFS_TYPE}
	do
		MOUNTED_SQUASHFS=SQUASHFS_FOR_${LAYERS}
		for SQUASHFS in ${!MOUNTED_SQUASHFS}
		do
			sudo unsquashfs -d ${SQUASHFS} iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/${SQUASHFS} > /dev/null 2>&1
		done
	done
}

function UNMOUNT_ISO {
	cd ${WIP}
	UMOUNT iso
	sudo rm -rf iso
	sudo losetup -d ${LOOP_ISO} > /dev/null 2>&1
	LOOP_ISO=""
}

function APPLYING_ISORESPINS {
	DISPLAY_PROGRESS "Updating filesystem layers ..."
	for SQUASH_LAYERS in ${SQUASHFS_TYPE}
	do
		cd ${WIP}
		MOUNTED_SQUASHFS=SQUASHFS_FOR_${SQUASH_LAYERS}
		SQUASHFS=${!MOUNTED_SQUASHFS}
		ISORESPINNER_PARTITION=isorespins-${SQUASH_LAYERS,,}
		ISORESPINNER_FILESYSTEM=${ISORESPINNER_PARTITION}.ext4
		MOUNT_ISORESPINNER_PARTITION
		for DIRECTORY in proc dev run tmp
		do
			sudo rm -rf ${ISORESPINNER_PARTITION}/upper/${DIRECTORY}
		done
		for DELETION in $(sudo find ${ISORESPINNER_PARTITION}/upper -type c)
		do
			if [ "$(sudo stat -c '%a' ${DELETION})" == 0 ]; then
				sudo rm -rf ${DELETION}
				RSYNC_DELETION=${DELETION##${ISORESPINNER_PARTITION}/upper/}
				sudo rm -rf ${SQUASHFS}/${RSYNC_DELETION}
			fi
		done
		sudo rm -f .rsync.log
		sudo rsync -aXHASx ${ISORESPINNER_PARTITION}/upper/ ${SQUASHFS} 2> /dev/null | sudo tee .rsync.log > /dev/null
		if [ -s .rsync.log ]; then
			if ${MULTI_LAYER_FILESYSTEM}; then
				${PROCESSING_LIVE_SQUASH_LAYERS} && DISPLAY_WARNING "The following issues were encountered updating the '${SQUASH_LAYERS,,}' filesystem layer:" || DISPLAY_WARNING "The following issues were encountered updating the '${SQUASH_LAYERS,,}' language filesystem layer:"
			else
				DISPLAY_WARNING "The following issues were encountered updating the filesystem: "
			fi
			sudo cat .rsync.log | tee -a ${ISORESPINNER_LOGFILE}
			sudo rm -f .rsync.log
		fi
		sudo rm -f .rsync.log
		if [ "${SQUASH_LAYERS}" == "LIVE" ]; then
			if ${INSTALLER_IS_UBIQUITY}; then
				if [ -s ${SQUASHFS}/usr/lib/ubiquity/apt-setup/generators/40cdrom ]; then
					sudo sed -i 's/^\tbail_out/\t: # bail_out/' ${SQUASHFS}/usr/lib/ubiquity/apt-setup/generators/40cdrom
				fi
			fi
			if ${INSTALLER_IS_SNAP}; then
				for SNAP_SQUASHFS in $(sudo find ${SQUASHFS} -type f -name ubuntu-desktop-installer\*snap)
				do
					sudo unsquashfs -d ubuntu-desktop-installer.squashfs ${SNAP_SQUASHFS} > /dev/null 2>&1
					sudo sed -i 's/"update"/"update", "--allow-insecure-repositories"/' ubuntu-desktop-installer.squashfs/bin/subiquity/subiquity/server/apt.py
					sudo sed -i "s/\('apt-get', '--quiet',\)/\1 '--allow-insecure-repositories', '--allow-unauthenticated',/" ubuntu-desktop-installer.squashfs/lib/python3.8/site-packages/curtin/distro.py
					sudo sed -i "s/\('--quiet', '--assume-yes',\)/\1 '--option=Acquire::AllowInsecureRepositories=true', '--option=APT::Get::AllowUnauthenticated=true',/" ubuntu-desktop-installer.squashfs/lib/python3.8/site-packages/curtin/distro.py
					if ${GRUB_32}; then
						sudo sed -i "/if arch == 'i386':/i \
\            bootloader_arch, _ = util.subp(['cat', '/sys/firmware/efi/fw_platform_size'], capture=True)\n\
\            bootloader_arch = bootloader_arch.strip()\n\
\            if bootloader_arch == '32':\n\
\                LOG.debug('isorespinner.sh: Selecting 32-bit grub packages')\n\
\                arch = 'ia32'" ubuntu-desktop-installer.squashfs/lib/python3.8/site-packages/curtin/commands/curthooks.py
						sudo sed -i "/if distro.has_pkg_available(\"shim-signed\"):/i \
\            if bootloader_arch == '32':\n\
\                arch = distro.get_architecture()" ubuntu-desktop-installer.squashfs/lib/python3.8/site-packages/curtin/commands/curthooks.py
						sudo sed -i "s/if \(distro.has_pkg_available(\"shim-signed\"):\)/elif \1/" ubuntu-desktop-installer.squashfs/lib/python3.8/site-packages/curtin/commands/curthooks.py
						sudo sed -i "/if target_arch == 'amd64':/a \
\            bootloader_arch, _ = util.subp(['cat', '/sys/firmware/efi/fw_platform_size'], capture=True)\n\
\            bootloader_arch = bootloader_arch.strip()\n\
\            LOG.debug('isorespinner.sh: Selecting %s-bit grub packages', bootloader_arch)\n\
\            if bootloader_arch == '32':\n\
\                grub_name = 'grub-efi-ia32'\n\
\                grub_target = 'i386-efi'\n\
\            else:" ubuntu-desktop-installer.squashfs/lib/python3.8/site-packages/curtin/commands/install_grub.py
						sudo sed -i "0,/\(grub_name = 'grub-efi-%s' % target_arch\)/{s//\    \1/}" ubuntu-desktop-installer.squashfs/lib/python3.8/site-packages/curtin/commands/install_grub.py
						sudo sed -i '0,/\(grub_target = "x86_64-efi"\)/{s//\    \1/}' ubuntu-desktop-installer.squashfs/lib/python3.8/site-packages/curtin/commands/install_grub.py
						# kludge to get 32-bit GRUB packages to install
						sudo sed -i "s/self.model.metapkg_name = 'linux-generic'/self.model.metapkg_name = '${LINUX_PACKAGE}'/" ubuntu-desktop-installer.squashfs/bin/subiquity/subiquity/server/controllers/kernel.py
						sudo sed -i "s/package = 'linux-generic'/package = '${LINUX_PACKAGE}'/" ubuntu-desktop-installer.squashfs/bin/subiquity/subiquity/server/controllers/kernel.py
					fi
					sudo rm -rf ${SNAP_SQUASHFS}
					sudo mksquashfs ubuntu-desktop-installer.squashfs ${SNAP_SQUASHFS} > /dev/null 2>&1
					sudo rm -rf ubuntu-desktop-installer.squashfs
				done
			fi
		fi
		sudo rm -f iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/${SQUASHFS}
		sudo mksquashfs ${SQUASHFS} iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/${SQUASHFS} > /dev/null 2>&1
		if ${MULTI_LAYER_FILESYSTEM}; then
			# recreate ${SQUASH_NAME}.size and ${SQUASH_NAME}.manifest
			SQUASH_NAME=$(basename ${SQUASHFS%.squashfs})
			SQUASHFS_SIZE=$(sudo du -sb --exclude=${SQUASHFS}/proc --exclude=${SQUASHFS}/dev --exclude=${SQUASHFS}/run --exclude=${SQUASHFS}/tmp ${SQUASHFS} | cut -f1)
			sudo rm -f iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/${SQUASH_NAME}.size
			echo ${SQUASHFS_SIZE} | sudo tee iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/${SQUASH_NAME}.size > /dev/null
			sudo chmod 444 iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/${SQUASH_NAME}.size
			if [ -s packages.${SQUASH_LAYERS,,}.added ]; then
				while read PACKAGE
				do
					PACKAGE_NAME=${PACKAGE%%[[:space:]]*}
					if (grep -qsP "^\+${PACKAGE_NAME}\t" iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/${SQUASH_NAME}.${FILESYSTEM_FILES}); then
						TMP_PACKAGE=$(grep -P "^\+${PACKAGE_NAME}\t" iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/${SQUASH_NAME}.${FILESYSTEM_FILES})
						sudo sed -i "/^+${PACKAGE_NAME}\t/c$(echo +${PACKAGE} | sed 's/ /\t/g')" iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/${SQUASH_NAME}.${FILESYSTEM_FILES}
					else
						if [ "${SQUASH_NAME}" != "minimal.standard" ]; then
							echo +${PACKAGE} | sed 's/ /\t/g' | sudo tee -a iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/${SQUASH_NAME}.${FILESYSTEM_FILES} > /dev/null
						fi
					fi
				done <<< $(cat packages.${SQUASH_LAYERS,,}.added)
			fi
			if [ -s packages.${SQUASH_LAYERS,,}.removed ]; then
				while read PACKAGE
				do
					PACKAGE_NAME=${PACKAGE%%[[:space:]]*}
					if (grep -qsP "^\+${PACKAGE_NAME}\t" iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/${SQUASH_NAME}.${FILESYSTEM_FILES}); then
						sudo sed -i "/^+${PACKAGE_NAME}\t/d" iso-directory-structure/${ISO_SQUASHFS_DIRECTORY}/${SQUASH_NAME}.${FILESYSTEM_FILES}
					fi
				done <<< $(cat packages.${SQUASH_LAYERS,,}.removed)
			fi
		fi
		sudo rm -rf ${SQUASHFS}
		UNMOUNT_ISORESPINNER_PARTITION
		sudo rm -rf ${ISORESPINNER_PARTITION} ${ISORESPINNER_FILESYSTEM}
	done
	sudo rm -f packages.*.added packages.*.removed
}

function SPIN_ISO {
	DISPLAY_PROGRESS "Spinning ISO ..."
	cd ${WIP}
	cd iso-directory-structure
	sudo rm -f README.isorespinner
	for README_ARRAY in $(seq 0 $((${#README[@]}-1)))
	do
		if [ "${README[${README_ARRAY}]}" == "--update " ]; then
			echo "${README[${README_ARRAY}]}(${MAINLINE_BRANCH})"
		elif [ "${README[${README_ARRAY}]}" == "--${ROLLING} " ]; then
			echo "${README[${README_ARRAY}]}(v${ROLLING_KERNEL_VERSION})"
		elif [ "${README[${README_ARRAY}]:0:13}" == "--repository " ]; then
			echo "${README[${README_ARRAY}]}"
			if ${SOFTWARE_PROPERTIES_COMMON_ADDED}; then
				echo -e "\\t(-p software-properties-common)"
				SOFTWARE_PROPERTIES_COMMON_ADDED=false
			fi
		elif [ "${README[${README_ARRAY}]:0:7}" == "--boot " ]; then
			echo "${README[${README_ARRAY}]}"
		elif [ "${README[${README_ARRAY}]}" == "--interactive " ]; then
			if ${MULTI_LAYER_FILESYSTEM}; then
				for LAYERS in ${SQUASHFS_TYPE,,}
				do
					echo "--interactive (${LAYERS})"
					while read -r
					do
						if [ -n "${REPLY}" ]; then
							echo -e "\\t(${REPLY})"
						fi
					done <<< $(sudo sed 's/\x1B\]0;/\n/' ../interactive-${LAYERS}.log | tr -d '\r' | grep "^[^@]*@$(hostname -s)" | sed 's/^[^ ]* [^ ]* //')
					sudo rm -f ../interactive-${LAYERS}.log
				done
			else
				echo "--interactive"
				while read -r
				do
					if [ -n "${REPLY}" ]; then
						echo -e "\\t(${REPLY})"
					fi
				done <<< $(sudo sed 's/\x1B\]0;/\n/' ../interactive-${SQUASH_LAYERS,,}.log | tr -d '\r' | grep "^[^@]*@$(hostname -s)" | sed 's/^[^ ]* [^ ]* //')
				sudo rm -f ../interactive-${SQUASH_LAYERS,,}.log
			fi
		elif [ "${README[${README_ARRAY}]}" == "--debug " ]; then
			continue
		else
			echo "${README[${README_ARRAY}]}"
		fi
	done | sudo tee README.isorespinner > /dev/null
	cd ..
	# create the iso
	cd iso-directory-structure
	sudo rm -f md5sum.txt
	# new layout for respinning 20.04 ISOs and up
	if ${NEW_UBUNTU_LAYOUT}; then
		echo $((sudo cpio -i; sudo cpio -i; ${CPIO_COMPRESSION} -d | sudo cpio -id conf/uuid.conf; sudo rm -r kernel; cat conf/uuid.conf; sudo rm -r conf) < ${ISO_SQUASHFS_DIRECTORY}/${ISO_INITRD} 2>/dev/null) | sudo tee .disk/casper-uuid-${KERNEL_TYPE} > /dev/null
		find \( -path ./boot.catalog -o \
			-path ./boot/grub/fonts -o \
			-path ./boot/grub/i386-efi -o \
			-path ./boot/grub/i386-pc -o \
			-path ./boot/grub/x86_64-efi -o \
			-path ./EFI -o \
			-path ./README.isorespinner \) -prune -o -type f -print0 | sudo xargs -0 md5sum | sudo tee md5sum.txt > /dev/null
	elif [ "${DISTRO_RELEASE}" == "20.04" ]; then
		echo $((sudo cpio -i; sudo cpio -i; ${CPIO_COMPRESSION} -d | sudo cpio -id conf/uuid.conf; sudo rm -r kernel; cat conf/uuid.conf; sudo rm -r conf) < ${ISO_SQUASHFS_DIRECTORY}/${ISO_INITRD} 2>/dev/null) | sudo tee .disk/casper-uuid-${KERNEL_TYPE} > /dev/null
		find \( -path ./isolinux -o \
			-path ./README.isorespinner \) -prune -o -type f -print0 | sudo xargs -0 md5sum | sudo tee md5sum.txt > /dev/null
	fi
	sudo rm -f ../.xorriso.log
 	# new approach for respinning 20.10 ISOs and up
	if ${NEW_UBUNTU_LAYOUT}; then
		sudo bash -c "xorriso -as mkisofs -J -joliet-long -l \
			-iso-level 3 \
			-V \"${ISO_VOLID}\" \
			--grub2-mbr ../iso.mbr \
			--protective-msdos-label \
			-partition_offset 16 \
			--mbr-force-bootable \
			-append_partition 2 0xef ../iso.efi \
			-appended_part_as_gpt \
			-c '/boot.catalog' \
			-b '/boot/grub/i386-pc/eltorito.img' \
			-no-emul-boot \
			-boot-load-size 4 \
			-boot-info-table \
			--grub2-boot-info \
			-eltorito-alt-boot \
			-e '--interval:appended_partition_2:all::' \
			-no-emul-boot \
			-o ../../${LINUXIUM_ISO} . > ../.xorriso.log 2>&1"
	else
		sudo bash -c "xorriso -as mkisofs -J \
			-iso-level 3 \
			-V \"${ISO_VOLID}\" \
			-isohybrid-mbr ../iso.mbr \
			-partition_offset 0 \
			--mbr-force-bootable \
			-iso_mbr_part_type 0x00 \
			-c '/isolinux/boot.cat' \
			-b '/isolinux/isolinux.bin' \
			-no-emul-boot \
			-boot-load-size 4 \
			-boot-info-table \
			-eltorito-alt-boot \
			-e '/boot/grub/efi.img' \
			-no-emul-boot \
			-isohybrid-gpt-basdat \
			-isohybrid-apm-hfsplus \
			-o ../../${LINUXIUM_ISO} . > ../.xorriso.log 2>&1"
	fi
	COMMAND_SUCCESSFUL=$?
	if [ ${COMMAND_SUCCESSFUL} != 0 ]; then
	        DISPLAY_MESSAGE "Failed to create respun ISO as the following issues were encountered: "
	        sudo cat ../.xorriso.log | tee -a ${ISORESPINNER_LOGFILE}
	        FORCED_EXIT
	fi
	sudo rm -f ../.xorriso.log
	cd ..
	sudo rm -f iso.mbr iso.efi
	sudo chown $(stat -c '%u' ${ISO}):$(stat -c '%g' ${ISO}) ../${LINUXIUM_ISO}
	sudo rm -f grub_bootia32.efi efi_bootia32.efi
	sudo rm -rf grub
	sudo rm -rf iso-directory-structure
	cd ${CWD}
	sudo mv ${WIP}/output/* ${WIP}/output/.* ${WIP} > /dev/null 2>&1
	sudo rm -rf ${WIP}/output
	sudo rm -f ${CWD}/.isorespinner.sh.lock
	UMOUNT ${WIP}
	sudo rm -rf ${WIP}
	if [ -z "${WORK_DIRECTORY}" ]; then
		echo "$(basename ${0}): Respun ISO created as '${LINUXIUM_ISO}' ... see logfile '$(basename ${ISORESPINNER_LOGFILE})' for details."
		echo "Respun ISO created as '${LINUXIUM_ISO}'." >> ${ISORESPINNER_LOGFILE} 2> /dev/null
	else
		echo "$(basename ${0}): Respun ISO created as '${WORK_DIRECTORY}/${LINUXIUM_ISO}' ... see logfile '$(basename ${ISORESPINNER_LOGFILE})' for details."
		echo "Respun ISO created as '${WORK_DIRECTORY}/${LINUXIUM_ISO}'." >> ${ISORESPINNER_LOGFILE} 2> /dev/null
	fi
}

# isorespinner
CHECK_PACKAGE_DEPENDENCIES
CHECK_FOR_EXCLUSIVITY
NUMBER_OF_ARGUMENTS=${#}
if [ "${NUMBER_OF_ARGUMENTS}" == 0 ]; then
	OPTION_HELP
	FORCED_EXIT
else
	for QUOTED_OPTION in "$@"
	do
		if (expr index "${QUOTED_OPTION}" " " > /dev/null 2>&1); then
			QUOTED_CMDLINE+='"'"${QUOTED_OPTION}"'" '
		elif [ -n "${QUOTED_OPTION}" ]; then
			QUOTED_CMDLINE+="${QUOTED_OPTION} "
		else
			QUOTED_CMDLINE+='"" '
		fi
	done
	CHECK_CMDLINE ${QUOTED_CMDLINE}
fi
${W_OPTION} || CHECK_FOR_SPACE
CHECK_INTERNET_ACCESS
PROCESS_CMDLINE
FORCED_MESSAGE=true
EXTRACT_ISORESPINNER_FILES
EXTRACT_ISO_DIRECTORY_STRUCTURE
MOUNT_SQUASHFS
for SQUASH_LAYERS in ${SQUASHFS_TYPE}
do
	if [ ${SQUASH_LAYERS} == "LIVE" ]; then
		PROCESSING_LIVE_SQUASH_LAYERS=true
	else
		PROCESSING_LIVE_SQUASH_LAYERS=false
	fi
	if ${MULTI_LAYER_FILESYSTEM}; then
		${PROCESSING_LIVE_SQUASH_LAYERS} && DISPLAY_PROGRESS "Processing '${SQUASH_LAYERS,,}' filesystem layer ..." || DISPLAY_PROGRESS "Processing '${SQUASH_LAYERS,,}' language filesystem layer ..."
		if ${DEBUG}; then echo "Processing '${SQUASH_LAYERS,,}' filesystem layer ..." >> ${ISORESPINNER_LOGFILE}; fi
	fi
	CREATE_AND_MOUNT_ISORESPINNER_PARTITION ${SQUASH_LAYERS}
	MOUNT_ISO_CHROOT ${SQUASH_LAYERS}
	${SYSTEMD_CHECKED} || CHECK_FOR_SYSTEMD
	UPDATE_KERNEL_PARAMETERS
	${PROCESSING_LIVE_SQUASH_LAYERS} && UPDATE_BOOTLOADER
	${UPDATE_KERNEL} && INSTALL_MAINLINE_KERNEL
	${PURGE_PACKAGE} && PURGE_PACKAGES
	${DIST_UPGRADE} && UPGRADE_DISTRO
	${UPGRADE} && UPGRADE_DISTRO
	${ADD_KEY} && ADD_KEYS
	${ADD_REPOSITORY} && ADD_REPOSITORIES
	${ADD_PACKAGE} && INSTALL_PACKAGES
	${ADD_LOCAL_PACKAGE} && INSTALL_LOCAL_PACKAGES
	${ADD_FILE} && ADD_FILES
	${ADD_COMMAND} && RUN_COMMANDS
	${INTERACTIVE} && INTERACTION
	UPDATE_GRUB_PACKAGES
	${PROCESSING_LIVE_SQUASH_LAYERS} && UPDATE_ISO_POOL_PACKAGES
	${PROCESSING_LIVE_SQUASH_LAYERS} && UPDATE_FILESYSTEM_MANIFEST_SIZE
	UNMOUNT_ISO_CHROOT
	UNMOUNT_ISORESPINNER_PARTITION
done
UNMOUNT_SQUASHFS
APPLYING_ISORESPINS
UNMOUNT_ISO
SPIN_ISO
${W_OPTION} || ${USING_MEMORY} && CHECK_USED_MEMORY
exit 0
