{
	'variables':
	{
		'output_dir': '../freebsd-<(target_arch)-bin',

		# Capture the values of some build tool environment vars
		'objcopy': '<!(echo ${OBJCOPY:-objcopy})',
		'objdump': '<!(echo ${OBJDUMP:-objdump})',
		'strip':   '<!(echo ${STRIP:-strip})',
	},

	'target_defaults':
	{
		'variables':
		{
			'app_bundle_suffix': '',
			'ext_bundle_suffix': '.so',
			'lib_suffix': '.so',
			'ext_suffix': '.so',
			'exe_suffix': '',
			'debug_info_suffix': '.dbg',

			'c++_std': '<!(echo ${CXX_STD:-gnu++03})',

			'silence_warnings': 0,
		},

		'defines':
		[
			'HAVE___THREAD',
			'_FILE_OFFSET_BITS=64',
			# The engine's FreeBSD code is under #if defined(BSD), which
			# <sys/param.h> defines, but only in the files that include it:
			# define it everywhere, as <sys/param.h> does (the same value,
			# so that header's own definition is no redefinition).
			'BSD=199506',
		],

		# We supply some pre-packaged headers for FreeBSD/X11
		# (BSD uses the same X11/fontconfig stack as Linux)
		'include_dirs':
		[
			'../thirdparty/BSD/headers/include',
			'../thirdparty/headers/linux/include',
			'../thirdparty/libcairo/src',			# Required by the GDK headers
			'../thirdparty/libfreetype/include',	# Required by the Pango headers
			# The X11 and OpenGL headers of the FreeBSD packages in the
			# sysroot (tools/freebsd_sysroot.py)
			'<(src_top_dir_abs)/thirdparty/BSD/freebsd-sysroot/usr/local/include',
		],

		# Disable exceptions and RTTI, except where needed
		'cflags_cc':
		[
			'-fno-exceptions',
			'-fno-rtti',
		],

		# Static libraries that are to be included into dynamic libraries
		# need to be compiled with the correct compilation flags
		'target_conditions':
		[
			[
				'_type == "loadable_module" or _type == "shared_library" or (_type == "static_library" and library_for_module != 0)',
				{
					'cflags':
					[
						'-fPIC',
					],
				},
			],
			[
				'server_mode == 0',
				{
					'defines':
					[
						'TARGET_PLATFORM_BSD',
					'TARGET_PLATFORM_LINUX',
						'TARGET_PLATFORM_POSIX',
						'GTKTHEME',
						'LINUX',
						'_LINUX',
						'BSD',
						'X11',
					],
				},
				{
					'defines':
					[
						'_LINUX',
						'_SERVER',
						'_LINUX_SERVER',
					],
				},
			],
			[
				'silence_warnings == 0',
				{
					'cflags':
					[
						'-Wall',
						'-Wextra',
						'-Wno-unused-parameter',	# Just contributes build noise
						'-Werror=return-type',
					],
				},
				{
					'cflags':
					[
						'-w',						# Disable warnings
						'-fpermissive',				# Be more lax with old code
					],

					'cflags_c':
					[
						'-Werror=declaration-after-statement',	# Ensure compliance with C89
					],
				},
			],
		],

		'cflags':
		[
			'-fstrict-aliasing',
		],

		'cflags_c':
		[
			'-std=gnu99',
			'-Wstrict-prototypes',
		],

		'cflags_cc':
		[
			'-std=<(c++_std)',
			'-fno-exceptions',
			'-fno-rtti',
		],

		'configurations':
		{
			'Debug':
			{
				'cflags':
				[
					'-O0',
					'-g3',
					'-Werror=uninitialized',
				],

				'defines':
				[
					'_DEBUG',
				],
			},

			'Release':
			{
				'cflags':
				[
					'-O3',
					'-g3',
				],

				'defines':
				[
					'_RELEASE',
					'NDEBUG',
				],
			},

			'Fast':
			{
				'cflags':
				[
					'-O0',
					'-g0',
					'-Werror=uninitialized',
				],

				'defines':
				[
					'_RELEASE',
					'NDEBUG',
				],
			},
		},
	},
}
