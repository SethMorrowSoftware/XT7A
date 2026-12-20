#!/bin/bash

# Abort building if any errors occur
set -e

# Build location
export BASEDIR=$(dirname $0)
export BUILDDIR="`pwd`/build"
export INSTALL_DIR="`pwd`/build/install"
export OUTPUT_DIR="`pwd`"
mkdir -p "${BUILDDIR}"
mkdir -p "${INSTALL_DIR}"
mkdir -p "${OUTPUT_DIR}"

# Target platform and architecture
export PLATFORM=$1
export CUSTOM_ARCH=$2
TARGET_LIB=$3

# Capture the existing CC and CXX variables, if any
export CUSTOM_CC="${CC}"
export CUSTOM_CXX="${CXX}"

# Special behaviour if "all" is specified as the platform
if [ "${PLATFORM}" == "all" ] ; then
	set -e
	"$0" mac
	"$0" android
	"$0" ios
	exit
fi

# Map platform names to the internal names used by platform.inc
case "${PLATFORM}" in
	linux-arm|linux-arm64|linux-x86|linux-x86_64)
		export PLATFORM="linux"
		if [ -z "${CUSTOM_ARCH}" ] ; then
			case "${1}" in
				linux-arm)    CUSTOM_ARCH="arm" ;;
				linux-arm64)  CUSTOM_ARCH="arm64" ;;
				linux-x86)    CUSTOM_ARCH="i386" ;;
				linux-x86_64) CUSTOM_ARCH="x86_64" ;;
			esac
		fi
		;;
	win-x86_64)
		export PLATFORM="win32"
		if [ -z "${CUSTOM_ARCH}" ] ; then
			CUSTOM_ARCH="x86_64"
		fi
		;;
	win-x86)
		export PLATFORM="win32"
		if [ -z "${CUSTOM_ARCH}" ] ; then
			CUSTOM_ARCH="i386"
		fi
		;;
esac

# Build all of the libraries that we depend on (OpenSSL, CURL and ICU) if not specified
if [ -z "${TARGET_LIB}" ] ; then
	$BASEDIR/scripts/build-openssl.sh 
	$BASEDIR/scripts/build-curl.sh
	$BASEDIR/scripts/build-icu.sh
else
	case "${TARGET_LIB}" in
		openssl)
			$BASEDIR/scripts/build-openssl.sh
			;;
		curl)
			$BASEDIR/scripts/build-curl.sh
			;;
		icu)
			$BASEDIR/scripts/build-icu.sh
			;;
	esac
fi

# Rename "i386" output folder to "x86" for win32 platform (matching fetch-libraries.sh)
if [ "${PLATFORM}" == "win32" ] ; then
	if [ -d "${OUTPUT_DIR}/lib/${PLATFORM}/i386" ] ; then
		if [ ! -d "${OUTPUT_DIR}/lib/${PLATFORM}/x86" ] ; then
			mkdir "${OUTPUT_DIR}/lib/${PLATFORM}/x86"
		fi
		cp -R "${OUTPUT_DIR}/lib/${PLATFORM}/i386/"* "${OUTPUT_DIR}/lib/${PLATFORM}/x86/"
		echo "Copied i386 libs to x86 folder"
	fi
fi
