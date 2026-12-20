{
	'includes':
	[
		'../common.gypi',
	],
	
	'targets':
	[
		{
			'target_name': 'external-revvideograbber',
			'type': 'loadable_module',
			'mac_bundle': 1,
			'product_prefix': '',
			'product_name': 'revvideograbber',
			
			'dependencies':
			[
				'../libcore/libcore.gyp:libcore',
				'../libexternal/libexternal.gyp:libexternal',
			],
			
			'include_dirs':
			[
				'src',
			],
			
			'sources':
			[
				'src/dsvideograbber.h',
				'src/mcivideograbber.h',
				'src/qedit.h',
				'src/qtvideograbber.h',
				'src/qtxvideograbber.h',
				'src/revcapture.h',
				'src/revvideograbber.h',
				'src/videograbber.h',
				
				'src/dsDlgFunc.cpp',
				'src/dsvideograbber.cpp',
				'src/mcivideograbber.cpp',
				'src/qtvideograbber.cpp',
				'src/qtxcapture.mm',
				'src/qtxvideograbber.mm',
				'src/revcapture.mm',
				'src/revvideograbber.cpp',
				'src/rrecapture.m',
			],
			
			'conditions':
			[
				[
					# was OXTB7, now XT7-A: on macOS this external is built on QuickTime and
					# QTKit, which macOS 10.15 removed, so it can neither be
					# built nor loaded there; LiveCode 8 and later also ship
					# it for Windows only
					'OS != "win"',
					{
						'type': 'none',
						'mac_bundle': 0,
					},
					{
						'all_dependent_settings':
						{
							'variables':
							{
								'dist_files': [ '<(PRODUCT_DIR)/<(_product_name)>(ext_bundle_suffix)' ],
							},
						},
					},
				],
				[
					'OS != "win"',
					{
						'sources/':
						[
							['exclude', '^src/(ds|mci).*\\.cpp$'],
						],
					},
				],
				[
					'OS == "win"',
					{
						'sources/':
						[
							['exclude', '^src/.*\\.(mm|m)$'],
						],
					},
				],
				[
					'OS == "win"',
					{
						'include_dirs':
						[
							'<(quicktime_sdk)/CIncludes',
						],
						
						'library_dirs':
						[
							'<(quicktime_sdk)/Libraries',
						],
						
						'libraries':
						[
							'-lgdi32',
							'-luser32',
							'-ladvapi32',
							'-lole32',
							'-loleaut32',
							'-lstrmiids',
							'-lvfw32',
						],
					},
				],
			],
			
			'xcode_settings':
			{
				'INFOPLIST_FILE': 'rsrc/revvideograbber-Info.plist',
				'EXPORTED_SYMBOLS_FILE': 'revvideograbber.exports',
				
				# Gyp adds "-x c++" to the build process, which is a problem as one of the .cpp files
				# contains some Objective-C code. Changing it to .mm would be the obvious solution, but
				# we also need to compile that file on Windows. Force using Objective-C++
				'OTHER_CPLUSPLUSFLAGS': '-x objective-c++',
			},
		},
	],
}
