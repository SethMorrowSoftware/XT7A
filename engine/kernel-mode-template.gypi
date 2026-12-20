{		
	'dependencies':
	[
		'encode_version',
		'encode_errors',
		
		'../libfoundation/libfoundation.gyp:libfoundation',
		'../libgraphics/libgraphics.gyp:libgraphics',
	],

	'conditions':
	[
		[
			# Only the Linux, Android and FreeBSD builds support proper cross-compilation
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

	'include_dirs':
	[
		'<(SHARED_INTERMEDIATE_DIR)/src',
	],

	'sources':
	[
		'<@(engine_mode_dependent_files)',
	],

	'defines':
	[
		'>(mode_macro)',
	],
}

