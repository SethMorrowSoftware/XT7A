{
	'includes':
	[
		'../common.gypi',
		'engine-sources.gypi',
		'kernel.gypi',
		'kernel-development.gypi',
		'kernel-installer.gypi',
		'kernel-standalone.gypi',
		'kernel-server.gypi',
	],
	
	'variables':
	{
		# What the Haiku server and installer engines link: the system
		# libraries, Xlibe's X11, the HaikuPorts text and graphics libraries
		# the kernel calls, GNU libiconv and libgcc_s (for ICU's unwinding)
		'haiku_engine_libraries':
		[
			'-lroot', '-lnetwork', '-lbe', '-lX11', '-lXext',
			'-lpango-1.0', '-lpangoft2-1.0', '-lpangocairo-1.0', '-lcairo',
			'-lfreetype', '-lfontconfig', '-lglib-2.0', '-lgobject-2.0',
			'-lgmodule-2.0', '-lgio-2.0', '-lgdk_pixbuf-2.0', '-liconv',
			'-lgcc_s', '-lpthread',
		],
	},
	
	'targets':
	[
		{
			'target_name': 'encode_version',
			'type': 'none',
			
			'actions':
			[
				{
					'action_name': 'encode_version',
					'inputs':
					[
						'../util/encode_version.pl',
						'../version',
						'include/revbuild.h.in',
					],
					'outputs':
					[
						'<(SHARED_INTERMEDIATE_DIR)/include/revbuild.h',
					],
					
					'action':
					[
						'<@(perl)',
						'../util/encode_version.pl',
						'.',
						'<(SHARED_INTERMEDIATE_DIR)',
					],
				},
			],
			
			'direct_dependent_settings':
			{
				'include_dirs':
				[
					'<(SHARED_INTERMEDIATE_DIR)/include',
				],
			},
		},
		
		{
			'target_name': 'encode_errors',
			'type': 'none',
			
			'conditions':
			[
				[
					'OS == "linux" or OS == "android" or OS == "freebsd" or OS == "haiku"',
					{
						'dependencies':
						[
							'../util/perfect/perfect.gyp:perfect#host',
						],
					},
					{
						'dependencies':
						[
							'../util/perfect/perfect.gyp:perfect',
						],
					},
				],
			],
			
			'actions':
			[
				{
					'action_name': 'Encode errors',
					'inputs':
					[
						'../util/encode_errors.pl',
						'src/executionerrors.h',
						'src/parseerrors.h',
					],
					'outputs':
					[
						'<(SHARED_INTERMEDIATE_DIR)/src/encodederrors.cpp',
					],
					'action':
					[
						'<@(perl)',
						'../util/encode_errors.pl',
						'./src',
						'<@(_outputs)',
					],
				},
				{
					'action_name': 'Build keyword hash table',
					'inputs':
					[
						'../util/hash_strings.pl',
					],
					'outputs':
					[
						'<(SHARED_INTERMEDIATE_DIR)/src/hashedstrings.cpp',
					],
					'action':
					[
						'<@(perl)',
						'../util/hash_strings.pl',
						'./src/lextable.cpp',
						'<@(_outputs)',
						'>(perfect_path)',
					],
				},
			],
			
			'direct_dependent_settings':
			{
				'include_dirs':
				[
					'<(SHARED_INTERMEDIATE_DIR)/src',
				],
			},
		},
		
		{
			'target_name': 'quicktime_stubs',
			'type': 'none',
			
			'actions':
			[
				{
					'action_name': 'quicktime_stubs',
					'inputs':
					[
						'../util/weak_stub_maker.pl',
						'src/quicktime.stubs',
					],
					'outputs':
					[
						'<(SHARED_INTERMEDIATE_DIR)/src/quicktimestubs.mac.cpp',
					],
					
					'action':
					[
						'<@(perl)',
						'../util/weak_stub_maker.pl',
						'src/quicktime.stubs',
						'<@(_outputs)',
					],
				},
			],
		},
		
		{
			'target_name': 'encode_environment_stack',
			'type': 'none',

			'actions':
			[
				{
					'action_name': 'encode_environment_stack',
					'inputs':
					[
						'../util/compress_data.pl',
						'src/Environment.rev',
					],
					'outputs':
					[
						'<(SHARED_INTERMEDIATE_DIR)/src/startupstack.cpp',
					],

					'action':
					[
						'<@(perl)',
						'../util/compress_data.pl',
						'src/Environment.rev',
						'<@(_outputs)',
						# Really nasty hack to prevent this from being treated as a path
						'$(this_is_an_undefined_variable)MCstartupstack',
					],
				},
			],
		},

		{
			'target_name': 'encode_app_icon',
			'type': 'none',

			'actions':
			[
				{
					'action_name': 'encode_app_icon',
					'inputs':
					[
						'../util/encode_binary.pl',
						'rsrc/appicon-32.png',
					],
					'outputs':
					[
						'<(SHARED_INTERMEDIATE_DIR)/src/appicon.cpp',
					],

					'action':
					[
						'<@(perl)',
						'../util/encode_binary.pl',
						'rsrc/appicon-32.png',
						'<@(_outputs)',
						# Really nasty hack to prevent this from being treated as a path
						'$(this_is_an_undefined_variable)MCappicon',
					],
				},
			],
		},
		
		{
			'target_name': 'security-community',
			'type': 'static_library',
			
			'dependencies':
			[
				'../thirdparty/libopenssl/libopenssl.gyp:libopenssl',
				
				# Because our headers are so messed up...
				'../libfoundation/libfoundation.gyp:libfoundation',
				'../libgraphics/libgraphics.gyp:libgraphics',
			],
			
			'sources':
			[
				'<@(engine_security_source_files)',
			],
		},
		
		{
			'target_name': 'server',
			'type': 'executable',
			'product_name': 'server-community',
			
			'dependencies':
			[
				'kernel-server',
				
				'../libfoundation/libfoundation.gyp:libfoundation',
				'../libgraphics/libgraphics.gyp:libgraphics',
			],
			
			'sources':
			[
				'<@(engine_security_source_files)',
			],
			
			'conditions':
			[
				[
					'mobile != 0',
					{
						'type': 'none',
						'mac_bundle': 0,
					},
				],
				[
					'OS == "haiku"',
					{
						'libraries':
						[
							'<@(haiku_engine_libraries)',
						],
					},
				],
			],
			
			'msvs_settings':
			{
				'VCLinkerTool':
				{
					'SubSystem': '1',	# /SUBSYSTEM:CONSOLE
				},
			},
			
			'all_dependent_settings':
			{
				'variables':
				{
					'dist_files': [ '<(PRODUCT_DIR)/<(_product_name)>(exe_suffix)' ],
				},
			},
		},
		
		{
			'target_name': 'standalone',
			'product_name': 'standalone-community',
			
			'includes':
			[
				'app-bundle-template.gypi',
			],
			
			'variables':
			{
				'app_plist': 'rsrc/Standalone-Info.plist',
			},
			
			'dependencies':
			[
				'kernel-standalone',
				'security-community',
				'encode_app_icon',
			],

			'sources':
			[
				'src/dummy.cpp',
				'<(SHARED_INTERMEDIATE_DIR)/src/appicon.cpp',
				'rsrc/standalone.rc',
			],
			
			'conditions':
			[
				[
					'OS == "mac"',
					{
						'product_name': 'Standalone-Community',
						'mac_bundle_resources':
						[
							'rsrc/Standalone.icns',
							'rsrc/StandaloneDoc.icns',
						],
					},
				],
				[
					'OS == "haiku"',
					{
						'libraries':
						[
							# Haiku system libraries
							'-lroot',
							'-lnetwork',
							'-lbe',
							# X11 (via Xlibe compatibility layer)
							'-lX11',
							'-lXext',
							# Pango/Cairo/FreeType/fontconfig (from HaikuPorts)
							'-lpango-1.0',
							'-lpangoft2-1.0',
							'-lpangocairo-1.0',
							'-lcairo',
							'-lfreetype',
							'-lfontconfig',
							# GLib/GObject (from HaikuPorts)
							'-lglib-2.0',
							'-lgobject-2.0',
							'-lgmodule-2.0',
							'-lgio-2.0',
							'-lgdk_pixbuf-2.0',
							# GNU libiconv (HaikuPorts), which dsklnx.cpp's
							# <iconv.h> names; libgcc_s for the C++ unwinder
							# the ICU libraries call
							'-liconv',
							'-lgcc_s',
							# GTK2/GDK2 - loaded via weak-linked stubs at runtime (bundled in lib/)
							# pthread
							'-lpthread',
						],
						'ldflags':
						[
							'-Wl,--unresolved-symbols=ignore-all',
							# Bind internal ICU 58.2 calls to the engine's own
							# statically-linked definitions, preventing system
							# ICU 74 (loaded via Xlibe/Pango) from interposing.
							'-Wl,-Bsymbolic-functions',
						],
					},
				],
				[
					'OS == "ios"',
					{
						'product_name': 'standalone-mobile-lib-community',
						'product_prefix': '',
						'product_extension': 'lcext',
						'app_plist': 'rsrc/standalone-mobile-Info.plist',
						
						# Forces all dependencies to be linked properly
						'type': 'shared_library',
						
						'variables':
						{
							'deps_file': '${SRCROOT}/standalone.ios',
						},

						'xcode_settings':
						{
							'DEAD_CODE_STRIPPING': 'NO',
							'DYLIB_COMPATIBILITY_VERSION': '',
							'DYLIB_CURRENT_VERSION': '',
							'MACH_O_TYPE': 'mh_object',
							'OTHER_LDFLAGS':
							[
								'-Wl,-sectcreate,__MISC,__deps,<(deps_file)',
								'-Wl,-exported_symbol,_main',
								'-Wl,-exported_symbol,_load_module',
								'-Wl,-exported_symbol,_resolve_symbol',
								#'-all_load',		# Dead stripping later will remove un-needed symbols
							],
						},
					},
				],
				[
					# Use a linker script to add the project and payload sections to the Linux executable
					'OS == "linux" or OS == "freebsd" or OS == "haiku"',
					{
						'ldflags':
						[
							'-no-pie',
							'-T', '<(src_top_dir_abs)/engine/linux.link',
						],
					},
				],
				[
					# On Android, this needs to be built as a shared library
					'OS == "android"',
					{
						'product_name': 'Standalone-Community',
						'product_prefix': '',
						'product_extension': '',
						'product_dir': '<(PRODUCT_DIR)',	# Shared libraries are not placed in PRODUCT_DIR by default
						'type': 'shared_library',
						
						'ldflags':
						[
							# Helpful for catching build problems
							'-Wl,-no-undefined',
							
							'-Wl,-T,<(src_top_dir_abs)/engine/standalone-armv6-hf.link',
						],
						
						'actions':
						[
							{
								'action_name': 'copy_manifest',
								'message': 'Copying manifest file',
								
								'inputs':
								[
									'rsrc/android-manifest.xml',
								],
								
								'outputs':
								[
									'<(PRODUCT_DIR)/Manifest.xml',
								],
								
								'action':
								[
									'cp', '<@(_inputs)', '<@(_outputs)',
								],
							},
							{
								'action_name': 'copy_inputcontrol',
								'message': 'Copying input control file',
								
								'inputs':
								[
									'rsrc/android-inputcontrol.xml',
								],
								
								'outputs':
								[
									'<(PRODUCT_DIR)/livecode_inputcontrol.xml',
								],
								
								'action':
								[
									'cp', '<@(_inputs)', '<@(_outputs)',
								],
							},
							{
								'action_name': 'copy_notify_icon',
								'message': 'Copying notification icon',
								
								'inputs':
								[
									'rsrc/android-notify-icon.png'
								],
								
								'outputs':
								[
									'<(PRODUCT_DIR)/notify_icon.png',
								],
								
								'action':
								[
									'cp', '<@(_inputs)', '<@(_outputs)',
								],
							},
						],
						
						'all_dependent_settings':
						{
							'variables':
							{
								'dist_aux_files':
								[
									'<(PRODUCT_DIR)/Manifest.xml',
									'<(PRODUCT_DIR)/livecode_inputcontrol.xml',
									'<(PRODUCT_DIR)/notify_icon.png',
								],
							},
						},
					},
				],
				[
					'OS == "win"',
					{
						'all_dependent_settings':
						{
							'variables':
							{
								'dist_aux_files':
								[
									'rsrc/w32-manifest-template.xml',
									'rsrc/w32-manifest-template-dpiaware.xml',
									'rsrc/w32-manifest-template-trustinfo.xml',
								],
							},
						},
					},
				],
				[
					'OS == "ios"',
					{
						'all_dependent_settings':
						{
							'variables':
							{
								'dist_aux_files':
								[
									'rsrc/Default-568h@2x.png',
									'rsrc/fontmap',
									'rsrc/mobile-device-template.plist',
									'rsrc/mobile-remote-notification-template.plist',
									'rsrc/mobile-splashscreen-template.plist',
									'rsrc/mobile-template.plist',
									'rsrc/mobile-url-scheme-template.plist',
									'rsrc/mobile-disable-ats-template.plist',
									'rsrc/template-entitlements.xcent',
									'rsrc/template-store-entitlements.xcent',
									'rsrc/template-beta-report-entitlement.xcent',
									'rsrc/template-remote-notification-entitlements.xcent',
									'rsrc/template-remote-notification-store-entitlements.xcent',
									'rsrc/template-ResourceRules.plist',
								],
							},
						},
					},
				],
			],
			
			'all_dependent_settings':
			{
				'variables':
				{
					'conditions':
					[
						[
							'OS == "android"',
							{
								'dist_files': [ '<(PRODUCT_DIR)/<(_product_name)>(lib_suffix)' ],
							},
						],
						[
							'OS == "ios"',
							{
								'dist_files': [ '<(PRODUCT_DIR)/standalone-mobile-community.ios-engine' ],
							},
						],
						[
							'OS != "android" and OS != "ios"',
							{
								'dist_files': [ '<(PRODUCT_DIR)/<(_product_name)>(app_bundle_suffix)' ],
							}
						],
					],
				},
			},
		},
		
		{
			'target_name': 'installer',
			'product_name': 'installer',
			
			'includes':
			[
				'app-bundle-template.gypi',
			],
			
			'variables':
			{
				'app_plist': 'rsrc/Installer-Info.plist',
			},
			
			'dependencies':
			[
				'kernel-installer',
				'security-community',
				# The Linux window code (lnxstack.cpp) sets the window icon
				# from MCappicon, as in the standalone and development engines.
				'encode_app_icon',
			],
			
			'sources':
			[
				'src/dummy.cpp',
				'<(SHARED_INTERMEDIATE_DIR)/src/appicon.cpp',
				'rsrc/installer.rc',
			],
			
			'conditions':
			[
				[
					'OS == "mac"',
					{
						'product_name': 'Installer',
						'mac_bundle_resources':
						[
							'rsrc/Installer.icns',
						],
					},
				],
				[
					'mobile != 0',
					{
						'type': 'none',
						'mac_bundle': 0,
					},
				],
				[
					# Use a linker script to add the project and payload sections to the Linux executable
					'OS == "linux" or OS == "freebsd" or OS == "haiku"',
					{
						'ldflags':
						[
							'-no-pie',
						'-T', '<(src_top_dir_abs)/engine/linux.link',
						],
					},
				],
				[
					'OS == "haiku"',
					{
						'libraries':
						[
							'<@(haiku_engine_libraries)',
						],
					},
				],
				[
					# On Haiku, bind internal symbol references to the engine's own
					# definitions.  The engine statically links ICU 58.2, but
					# Haiku's system libraries (loaded via Xlibe/Pango) pull in
					# ICU 74.  Without -Bsymbolic-functions the dynamic linker
					# can redirect the engine's ICU calls to the system ICU 74
					# symbols, causing ABI-mismatch crashes (e.g. in
					# BreakIterator).  -Bsymbolic-functions forces all internal
					# function references to resolve to the engine's own
					# statically-linked definitions.
					'OS == "haiku"',
					{
						'ldflags':
						[
							'-Wl,-Bsymbolic-functions',
						],
					},
				],
			],
			
			'msvs_settings':
			{
				'VCManifestTool':
				{
					'AdditionalManifestFiles': '$(ProjectDir)..\\..\\..\\engine\\src\\installer.manifest',
				},
				'VCLinkerTool':
				{
					'AdditionalDependencies': ['version.lib'],
				},
			},
			
			'all_dependent_settings':
			{
				'variables':
				{
					'dist_files': [ '<(PRODUCT_DIR)/<(_product_name)>(app_bundle_suffix)' ],
				},
			},
		},
		
		{
			'target_name': 'development-postprocess',
			'type': 'none',

			'dependencies':
			[
				'development',
				'../thirdparty/libopenssl/libopenssl.gyp:revsecurity',
			],

			'conditions':
			[
				[
					'OS == "mac"',
					{
						'copies':
						[
							{
								'destination': '<(PRODUCT_DIR)/xt7a.app/Contents/MacOS',
								'files':
								[
									'<(PRODUCT_DIR)/revsecurity.dylib',
								],
							},
						],
					},
				],
			],
		},

		{
			'target_name': 'development',
			'product_name': 'xt7a',

			'includes':
			[
				'app-bundle-template.gypi',
			],
			
			'variables':
			{
				'app_plist': 'rsrc/LiveCode-Info.plist',
			},
			
			'dependencies':
			[
				'kernel-development',
				'encode_environment_stack',
				'encode_app_icon',
				'security-community',
			],

			'sources':
			[
				'<(SHARED_INTERMEDIATE_DIR)/src/startupstack.cpp',
				'<(SHARED_INTERMEDIATE_DIR)/src/appicon.cpp',
				'rsrc/development.rc',
			],

			'conditions':
			[
				[
					'OS == "mac"',
					{
						'mac_bundle_resources':
						[
							'rsrc/LiveCode.icns',
							'rsrc/LiveCodeDoc.icns',
						],
					},
				],
				[
					'mobile != 0',
					{
						'type': 'none',
						'mac_bundle': 0,
					},
				],
				[
					'OS == "haiku"',
					{
						'libraries':
						[
							# Haiku system libraries
							'-lroot',
							'-lnetwork',
							'-lbe',
							# X11 (via Xlibe compatibility layer)
							'-lX11',
							'-lXext',
							# Pango/Cairo/FreeType/fontconfig (from HaikuPorts)
							'-lpango-1.0',
							'-lpangoft2-1.0',
							'-lpangocairo-1.0',
							'-lcairo',
							'-lfreetype',
							'-lfontconfig',
							# GLib/GObject (from HaikuPorts)
							'-lglib-2.0',
							'-lgobject-2.0',
							'-lgmodule-2.0',
							'-lgio-2.0',
							'-lgdk_pixbuf-2.0',
							# GNU libiconv (HaikuPorts), which dsklnx.cpp's
							# <iconv.h> names; libgcc_s for the C++ unwinder
							# the ICU libraries call
							'-liconv',
							'-lgcc_s',
							# pthread
							'-lpthread',
						],
						'ldflags':
						[
							'-Wl,--unresolved-symbols=ignore-all',
							'-Wl,-Bsymbolic-functions',
						],
					},
				],
				[
					# Use a linker script to add the project and payload sections to the Linux executable
					'OS == "linux" or OS == "freebsd" or OS == "haiku"',
					{
						'ldflags':
						[
							'-no-pie',
							'-T', '<(src_top_dir_abs)/engine/linux.link',
						],
					},
				],
			],
			
			'msvs_settings':
			{
				'VCManifestTool':
				{
					'AdditionalManifestFiles': '$(ProjectDir)..\\..\\..\\engine\\src\\engine.manifest',
				},
			},
			
			# Visual Studio debugging settings
			'run_as':
			{
				'action': [ '<(PRODUCT_DIR)/<(_product_name).exe' ],
				'environment':
				{
					'REV_TOOLS_PATH' : '$(ProjectDir)..\\..\\..\\ide',
				},
			},
			
			'all_dependent_settings':
			{
				'variables':
				{
					'dist_files': [ '<(PRODUCT_DIR)/<(_product_name)>(app_bundle_suffix)' ],
				},
			},
		},
		
		{
			'target_name': 'ios-standalone-executable',
			'type': 'none',
			
			'dependencies':
			[
				'standalone',
			],
			
			'conditions':
			[
				[
					'OS == "ios"',
					{
						'actions':
						[
							{
								'action_name': 'bind-output',
								'message': 'Bind output',
								
								'inputs':
								[
									'<(PRODUCT_DIR)/standalone-mobile-lib-community.lcext',
								],
								
								'outputs':
								[
									'<(PRODUCT_DIR)/standalone-mobile-community.ios-engine',
								],
								
								'action':
								[
									'./bind-ios-standalone.sh',
									'<@(_inputs)',
									'<@(_outputs)',
								],
							},
						],
					},
				],
			],
		},
	],
	
	'conditions':
	[
		[
			'OS == "linux" or OS == "freebsd" or OS == "haiku"',
			{
				'targets':
				[
					{
						'target_name': 'create_linux_stubs',
						'type': 'none',
												
						'actions':
						[
							{
								'action_name': 'linux_library_stubs',
								'inputs':
								[
									'../util/weak_stub_maker.pl',
									'src/linux.stubs',
								],
								'outputs':
								[
									'<(SHARED_INTERMEDIATE_DIR)/src/linux.stubs.cpp',
								],
								
								'action':
								[
									'<@(perl)',
									'../util/weak_stub_maker.pl',
									'src/linux.stubs',
									'<@(_outputs)',
								],
							},
						],
					},
				],
			}
		],
		[
			'OS == "ios"',
			{
				'targets':
				[
					{
						'target_name': 'standalone-app-bundle',
						'product_name': 'Standalone-Community-App',
			
						'includes':
						[
							'app-bundle-template.gypi',
						],
			
						'variables':
						{
							'app_plist': 'rsrc/standalone-mobile-Info.plist',
						},
			
						'dependencies':
						[
							'kernel-standalone',
							'security-community',
						],
			
						'sources':
						[
							'src/dummy.cpp',
						],
					},
				],
			},
		],
	],
}
