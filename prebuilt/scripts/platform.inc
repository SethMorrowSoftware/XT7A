# Modern Xcode/SDK auto-detection
# Replaces the old hardcoded Xcode 3.2.6 / MacOSX10.5.sdk paths

# Default macOS deployment target and SDK
OSXMIN="${OSXMIN:-10.7}"
OSXMIN_ARM64="${OSXMIN_ARM64:-11.0}"

# Detect macOS version and host architecture
if [ "$(uname)" == "Darwin" ] ; then
    MACOS_VERSION=$(sw_vers -productVersion 2>/dev/null)
    MACOS_MAJOR=$(echo "${MACOS_VERSION}" | cut -d. -f1)
    HOST_ARCH=$(uname -m)
    XCODE_VERSION=$(xcodebuild -version 2>/dev/null | head -1 | awk '{print $2}')
    XCODE_MAJOR=$(echo "${XCODE_VERSION}" | cut -d. -f1)
fi

# Xcode 11+ (macOS 10.15+) dropped i386 support for macOS.
# Xcode 15+ (macOS 14+) only supports x86_64 and arm64.
# Use the 10.14 (Mojave) machine for i386 builds.
if [ "$(uname)" == "Darwin" ] ; then
    if [ -n "${XCODE_MAJOR}" ] && [ "${XCODE_MAJOR}" -ge 12 ] ; then
        # Xcode 12+ — no i386 support
        CAN_BUILD_I386=0
    else
        CAN_BUILD_I386=1
    fi
    if [ -n "${XCODE_MAJOR}" ] && [ "${XCODE_MAJOR}" -ge 15 ] ; then
        # Xcode 15+ — no PPC, no i386, but has arm64
        CAN_BUILD_ARM64=1
    elif [ "${HOST_ARCH}" == "arm64" ] ; then
        CAN_BUILD_ARM64=1
    else
        # Xcode 12+ on Intel can cross-compile arm64
        CAN_BUILD_ARM64=1
    fi
fi

# Auto-detect Xcode developer directory
if [ -z "${DEVELOPER}" ] ; then
    if [ "$(uname)" == "Darwin" ] ; then
        DEVELOPER=$(xcode-select -p 2>/dev/null)
        if [ -z "${DEVELOPER}" ] ; then
            echo "ERROR: Xcode developer tools not found. Install Xcode and run 'xcode-select --install'."
            exit 1
        fi
    fi
fi

# Auto-detect the best available macOS SDK
if [ -z "${SDK}" ] && [ "$(uname)" == "Darwin" ] ; then
    SDKS=$(xcodebuild -showsdks 2>/dev/null | grep -o 'macosx[0-9]*\.[0-9]*' | sort -V)
    if [ -z "${SDKS}" ] ; then
        if [ -d "${DEVELOPER}/SDKs" ] ; then
            SDKS=$(ls -d "${DEVELOPER}/SDKs/MacOSX"*.sdk 2>/dev/null | sed 's|.*/||;s|\.sdk||')
        fi
    fi
    if [ -n "${SDKS}" ] ; then
        SDK=$(echo "${SDKS}" | tail -1)
    else
        echo "WARNING: No macOS SDK found. Set SDK environment variable manually."
        SDK="macosx10.9"
    fi
fi

# Set SDK path — use xcrun for reliable detection across Xcode versions
if [ -n "${DEVELOPER}" ] && [ -n "${SDK}" ] ; then
    # Try xcrun first (most reliable)
    SDKPATH=$(xcrun --sdk "${SDK}" --show-sdk-path 2>/dev/null)
    if [ -z "${SDKPATH}" ] || [ ! -d "${SDKPATH}" ] ; then
        # Fallback: check common SDK locations
        SDKPATH="${DEVELOPER}/SDKs/${SDK}"
        if [ ! -d "${SDKPATH}" ] ; then
            SDKPATH="${DEVELOPER}/SDKs/${SDK}.sdk"
        fi
        if [ ! -d "${SDKPATH}" ] ; then
            # Try Platforms path (modern Xcode)
            SDK_UPPER=$(echo "${SDK}" | sed 's/macosx/MacOSX/')
            SDKPATH="${DEVELOPER}/Platforms/MacOSX.platform/Developer/SDKs/${SDK_UPPER}.sdk"
        fi
        if [ ! -d "${SDKPATH}" ] ; then
            # Try uppercase MacOSX naming (older Xcode)
            SDK_UPPER=$(echo "${SDK}" | sed 's/macosx/MacOSX/')
            SDKPATH="${DEVELOPER}/SDKs/${SDK_UPPER}.sdk"
        fi
    fi
    if [ ! -d "${SDKPATH}" ] ; then
        echo "WARNING: SDK directory not found for ${SDK}. Build may fail."
        SDKPATH=""
    fi
fi

# Determine compiler — prefer clang (available since Xcode 4.x)
# Modern Xcode puts clang in Toolchains/XcodeDefault.xctoolchain/usr/bin
if [ -z "${OSXGCCVERSION}" ] && [ -n "${DEVELOPER}" ] ; then
    CLANG_PATH=""
    for p in \
        "${DEVELOPER}/Toolchains/XcodeDefault.xctoolchain/usr/bin/clang" \
        "${DEVELOPER}/usr/bin/clang" \
        "$(which clang 2>/dev/null)" ; do
        if [ -x "$p" ] ; then
            CLANG_PATH="$p"
            break
        fi
    done
    if [ -n "${CLANG_PATH}" ] ; then
        OSXCC="${CLANG_PATH}"
        OSXCXX="${CLANG_PATH%clang}clang++"
    else
        OSXGCCVERSION="4.2"
        OSXCC="gcc-${OSXGCCVERSION}"
        OSXCXX="g++-${OSXGCCVERSION}"
    fi
fi

# Generic options
export MAKEFLAGS="${MAKEFLAGS:--j1}"

# Was a platform specified?
if [ -z "${PLATFORM}" ] ; then
	case $(uname) in
		Darwin|Darwin64)
			export PLATFORM="mac"
			;;
		*)
			export PLATFORM="linux"
			;;
	esac
fi

# Which platform are we actually targeting?
case "${PLATFORM}" in
	mac)
		# Auto-select archs based on what this Xcode can build
		if [ -z "${ARCHS}" ] ; then
			if [ "${CAN_BUILD_I386:-0}" == "1" ] ; then
				# Legacy Mac (10.14 / Xcode <=11): build i386 + x86_64
				ARCHS="i386 x86_64"
			else
				# Modern Mac (Xcode 12+): build x86_64 + arm64
				ARCHS="x86_64 arm64"
			fi
		fi
		export ARCHS
		if [ -n "${SDKPATH}" ] ; then
			export CC_BASE="${OSXCC:-clang} -isysroot ${SDKPATH} -mmacosx-version-min=${OSXMIN}"
			export CXX_BASE="${OSXCXX:-clang++} -isysroot ${SDKPATH} -mmacosx-version-min=${OSXMIN}"
		else
			export CC_BASE="${OSXCC:-clang} -mmacosx-version-min=${OSXMIN}"
			export CXX_BASE="${OSXCXX:-clang++} -mmacosx-version-min=${OSXMIN}"
		fi
		;;
	linux)
		export ARCHS="${ARCHS:-i386 x86_64}"
		export CC_BASE="${CC_BASE:-clang}"
		export CXX_BASE="${CXX_BASE:-clang++}"
		;;
	win32)
		export ARCHS="${ARCHS:-i386}"
		export CC_BASE="${CC_BASE:-cl}"
		export CXX_BASE="${CXX_BASE:-cl}"
		;;
esac

# Allow the arch to be set manually
if [ ! -z "${CUSTOM_ARCH}" ] ; then
	export ARCHS="${CUSTOM_ARCH}"
fi

if [ "${PLATFORM}" == "ios" ] ; then
	source "${BASEDIR}/scripts/ios.inc"
fi

if [ "${PLATFORM}" == "android" ] ; then
	source "${BASEDIR}/scripts/android.inc"
fi

function setArchs {
	local SUBPLATFORM_INDEX=$1
	
	export ARCHS=${IOS_ARCHS[$SUBPLATFORM_INDEX]}
}

function setCCForArch {
	local ARCH=$1
	local SUBPLATFORM_INDEX=$2
	
	# Use the custom CC and CXX, if set
	if [ ! -z "${CUSTOM_CC}" -a "${PLATFORM}" != "android" ] ; then
		export CC="${CUSTOM_CC}"
		export CXX="${CUSTOM_CXX}"
		return
	fi
	
	case "${PLATFORM}" in
		win32)
			export CFLAGS="/MT"
			export CXXFLAGS="/MT"
			;;
		mac)
			# ARM64 needs a higher deployment target
			if [ "$1" == "arm64" ] ; then
				export CC="${CC_BASE} -arch $1 -mmacosx-version-min=${OSXMIN_ARM64}"
				export CXX="${CXX_BASE} -arch $1 -mmacosx-version-min=${OSXMIN_ARM64}"
			else
				export CC="${CC_BASE} -arch $1"
				export CXX="${CXX_BASE} -arch $1"
			fi
			;;
		linux)
			case "$1" in
				x86_64)
					export CC="${CC_BASE} -m64"
					export CXX="${CXX_BASE} -m64"
					;;
				i386|x86)
					export CC="${CC_BASE} -m32"
					export CXX="${CXX_BASE} -m32"
					;;
				arm)
					export CC="${CC_BASE:-arm-linux-gnueabihf-gcc} -march=armv6 -mfloat-abi=hard"
					export CXX="${CXX_BASE:-arm-linux-gnueabihf-g++} -march=armv6 -mfloat-abi=hard"
					;;
				arm64|aarch64)
					export CC="${CC_BASE:-aarch64-linux-gnu-gcc}"
					export CXX="${CXX_BASE:-aarch64-linux-gnu-g++}"
					;;
			esac
			;;
		android)
			if [ "$1" == "armv6" ] ; then
				export CC="${ANDROID_CC} ${ANDROID_CFLAGS}"
				export CXX="${ANDROID_CXX} ${ANDROID_CXXFLAGS}"
			else
				export CC="${ANDROID_CC} -march=armv7-a -mfloat-abi=softfp -mfpu=vfpv3-d16 ${ANDROID_CFLAGS}"
				export CXX="${ANDROID_CXX} -march=armv7-a -mfloat-abi=softfp -mfpu=vfpv3-d16 ${ANDROID_CXXFLAGS}"
				EXTRA_LDFLAGS="-march=armv7-a -Wl,--fix-cortex-a8"
			fi
			export LINK="${ANDROID_LINK} ${EXTRA_LDFLAGS} ${ANDROID_LDFLAGS}"
			export LD="${LINK}"
			;;
		ios)
			XCODE=${IOS_XCODE[$SUBPLATFORM_INDEX]}
			SUBPLATFORM=${IOS_SUBPLATFORM[$SUBPLATFORM_INDEX]}
			VERSION=${IOS_VERSION[$SUBPLATFORM_INDEX]}
			
			export CROSS_TOP="${XCODE}/Platforms/${SUBPLATFORM}.platform/Developer"
			export CROSS_SDK="${SUBPLATFORM}${VERSION}.sdk"
			
			if [ "${ARCH}" == "armv7" -o "${ARCH}" == "armv7s" ] ; then
				ARCH_FLAGS="-mthumb"
			else
				ARCH_FLAGS=
			fi
			
			if [ -x "${CROSS_TOP}/usr/bin/gcc" ] ; then
				CCPATH="${CROSS_TOP}/usr/bin"
			else
				CCPATH="${XCODE}/usr/bin"
			fi
			
			export CC="${CCPATH}/gcc -arch ${ARCH} ${ARCH_FLAGS} -isysroot ${CROSS_TOP}/SDKs/${CROSS_SDK} -miphoneos-version-min=6.1"
			export CXX="${CCPATH}/g++ -arch ${ARCH} ${ARCH_FLAGS} -isysroot ${CROSS_TOP}/SDKs/${CROSS_SDK} -miphoneos-version-min=6.1"
			export LDFLAGS="-L${CROSS_TOP}/SDKs/${CROSS_SDK}/usr/lib -isysroot ${CROSS_TOP}/SDKs/${CROSS_SDK} -Wl,-dead_strip"
			;;
	esac
}
