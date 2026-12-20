{
	'includes':
	[
		'../common.gypi',
	],

	'targets':
	[
		{
			'target_name': 'external-oxtspeak',
			'type': 'loadable_module',
			'mac_bundle': 1,
			'product_prefix': '',
			'product_name': 'oxtSpeak',

			'dependencies':
			[
				'../libexternal/libexternal.gyp:libexternal',
			],

			'include_dirs':
			[
				'src',
			],

			'sources':
			[
				'src/oxtspeak.h',
				'src/oxtspeak.cpp',
				'src/lnxspeech.h',
				'src/lnxspeech.cpp',
				'src/w32speech.h',
				'src/w32speech.cpp',
				'src/osxspeech.mm',
			],

			'conditions':
			[
				[
					'OS != "linux"',
					{
						'sources!': [ 'src/lnxspeech.cpp', 'src/lnxspeech.h' ],
					},
				],
				[
					'OS != "win"',
					{
						'sources!': [ 'src/w32speech.cpp', 'src/w32speech.h' ],
					},
				],
				[
					'OS != "mac"',
					{
						'sources!': [ 'src/osxspeech.mm' ],
					},
				],
				[
					'OS == "linux"',
					{
						'libraries': [ '-lpthread', '-ldl' ],
					},
				],
				[
					'OS == "mac"',
					{
						'libraries':
						[
							'$(SDKROOT)/System/Library/Frameworks/AppKit.framework',
						],
					},
				],
				[
					'OS == "win"',
					{
						'include_dirs':
						[
							'../libcore/include',
						],
						'libraries':
						[
							'-lole32',
							'-ladvapi32',
						],
					},
				],
			],
		},
	],
}
