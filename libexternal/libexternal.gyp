{
	'includes':
	[
		'../common.gypi',
	],
	
	'targets':
	[
		{
			'target_name': 'libexternal',
			'type': 'static_library',

			'variables':
			{
				'library_for_module': 1,
			},

			'include_dirs':
			[
				'include',
				'src',
			],
			
			'sources':
			[
				'include/revolution/external.h',
				'include/revolution/support.h',
				
				'src/external.c',
				'src/osxsupport.cpp',
				'src/unxsupport.cpp',
				'src/w32support.cpp',
			],
			
			'direct_dependent_settings':
			{
				'include_dirs':
				[
					'include',
				],

				# was OXTB7, now XT7-A: external.h wraps each handler in try/catch. GCC
				# accepts that until the template is used; current clang
				# refuses it at once unless exceptions are on. Only for the
				# externals themselves: the server kernel uses this library
				# too, and its nothrow operator new needs exceptions off.
				'target_conditions':
				[
					[
						'_type == "loadable_module"',
						{
							'xcode_settings':
							{
								'GCC_ENABLE_CPP_EXCEPTIONS': 'YES',
							},
						},
					],
				],
			},
			
			'conditions':
			[
				[
					'OS == "mac" or OS == "win"',
					{
						'sources!':
						[
							'src/unxsupport.cpp',
						],
					},
				],
			],
			
			'link_settings':
			{
				'conditions':
				[
					[
						'OS == "mac"',
						{
							'libraries':
							[
								'$(SDKROOT)/System/Library/Frameworks/CoreServices.framework',
							],
						},
					],
				],
			}
		},
		{
			'target_name': 'libexternal-symbol-exports',
			'type': 'none',
			
			'direct_dependent_settings':
			{				
				'variables':
				{
					'ios_external_symbols': 
					[ 
						'_getXtable', 
						'_setExternalInterfaceVersion', 
						'_configureSecurity',
					],
				},
			},
		},
	],
}