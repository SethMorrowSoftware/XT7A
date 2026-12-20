{
	'includes':
	[
		'../common.gypi',
	],
	
	'targets':
	[
		{
			'target_name': 'libexternalv1',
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
				'include/external.h',
				
				'src/external.c',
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
		},
	],
}
