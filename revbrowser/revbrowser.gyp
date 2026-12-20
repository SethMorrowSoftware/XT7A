{
	'includes':
	[
		'../common.gypi',
	],
	
	'targets':
	[
		{
			'target_name': 'external-revbrowser',
			'type': 'loadable_module',
			'mac_bundle': 1,
			'product_prefix': '',
			'product_name': 'revbrowser',
			
			'dependencies':
			[
				'../libcore/libcore.gyp:libcore',
				'../libexternal/libexternal.gyp:libexternal',
				'../prebuilt/libcef.gyp:libcef',
				'../thirdparty/libcef/libcef.gyp:libcef_library_wrapper',
				'../thirdparty/libcef/libcef.gyp:libcef_stubs',
			],
			
			'include_dirs':
			[
				'src',
			],
			
			'sources':
			[
				'src/cefbrowser.h',
				'src/cefbrowser_msg.h',
				'src/cefshared.h',
				'src/osxbrowser.h',
				'src/revbrowser.h',
				'src/revbrowser.rc.h',
				'src/w32browser.h',
				'src/WebAuthenticationPanel.h',
				
				'src/cefbrowser.cpp',
				'src/cefbrowser_osx.mm',
				'src/cefbrowser_w32.cpp',
				'src/cefshared_osx.cpp',
				'src/cefshared_w32.cpp',
				'src/osxbrowser.mm',
				'src/revbrowser.cpp',
				'src/w32browser.cpp',
				'src/revbrowser.rc',
				'src/WebAuthenticationPanel.m',
			],
			
			'conditions':
			[
				# Only supported on OSX and Windows
				[
					'OS != "mac" and OS != "win"',
					{
						'type': 'none',
					},
				],
				[
					# was OXTB7, now XT7-A: as in LiveCode 8 and later, the macOS browser is
					# WebKit's only. CEF needs its framework, which LiveCode
					# never put among the prebuilt macOS libraries, and the
					# authentication panel was used by the CEF browser alone.
					'OS == "mac"',
					{
						'dependencies!':
						[
							'../prebuilt/libcef.gyp:libcef',
							'../thirdparty/libcef/libcef.gyp:libcef_library_wrapper',
							'../thirdparty/libcef/libcef.gyp:libcef_stubs',
						],

						'sources!':
						[
							'src/cefbrowser.h',
							'src/cefbrowser_msg.h',
							'src/cefshared.h',
							'src/WebAuthenticationPanel.h',
							'src/cefbrowser.cpp',
							'src/cefbrowser_osx.mm',
							'src/cefshared_osx.cpp',
							'src/WebAuthenticationPanel.m',
						],

						'mac_bundle_resources!':
						[
							'src/com_runrev_livecode_WebAuthenticationPanel.nib',
						],

						'libraries':
						[
							'$(SDKROOT)/System/Library/Frameworks/Carbon.framework',
							'$(SDKROOT)/System/Library/Frameworks/Cocoa.framework',
							'$(SDKROOT)/System/Library/Frameworks/WebKit.framework',
						],
						
						'all_dependent_settings':
						{
							'variables':
							{
								'dist_files': [ '<(PRODUCT_DIR)/<(_product_name).bundle' ],
							},
						},
					},
				],
				[
					'OS == "win"',
					{
						'defines':
						[
							'__EXCEPTIONS',
						],
						
						'all_dependent_settings':
						{
							'variables':
							{
								'dist_files': [ '<(PRODUCT_DIR)/<(_product_name).dll' ],
							},
						},
					},
				],
			],
			
			'msvs_settings':
			{
				'VCCLCompilerTool':
				{
					'ExceptionHandling': '1',	# /EHsc
				},	
			},
			
			'mac_bundle_resources':
			[
				'src/com_runrev_livecode_WebAuthenticationPanel.nib',
			],
			
			'xcode_settings':
			{
				'INFOPLIST_FILE': 'rsrc/revbrowser-Info.plist',
				'GCC_ENABLE_CPP_EXCEPTIONS': 'YES',
			},
		},
		
		{
			'target_name': 'revbrowser-cefprocess',
			'type': 'executable',
			'mac_bundle': 1,
			'product_name': 'revbrowser-cefprocess',
			
			# Windows only (XT7-A: macOS has no CEF browser, see above)
			'conditions':
			[
				[
					'OS != "win"',
					{
						'type': 'none',
						'mac_bundle': 0,
					},
				],
				[
					'OS == "win"',
					{
						# Distributing the OSX version is done separately
						'all_dependent_settings':
						{
							'variables':
							{
								'dist_files': [ '<(PRODUCT_DIR)/<(_product_name).exe' ],
							},
						},
					},
				],
			],
			
			'dependencies':
			[
				'../libcore/libcore.gyp:libcore',
				'../libfoundation/libfoundation.gyp:libfoundation',
				'../thirdparty/libcef/libcef.gyp:libcef_library_wrapper',
				'../thirdparty/libcef/libcef.gyp:libcef_stubs',
			],
			
			'sources':
			[
				'src/cefprocess.cpp',
				'src/cefprocess_osx.mm',
				'src/cefprocess_w32.cpp',
				'src/cefshared_osx.cpp',
				'src/cefshared_w32.cpp',
			],
			
			'xcode_settings':
			{
				'INFOPLIST_FILE': 'revbrowser-cefprocess-Info.plist',
			},
		},
	]
}
