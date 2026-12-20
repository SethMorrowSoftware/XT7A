{
	'variables':
	{
		'conditions':
		[
			[
				'OS == "linux" or OS == "android" or OS == "freebsd" or OS == "haiku"',
				{
					'src_top_dir_abs': '$(abs_srcdir)',
				},
			],
		],
	},
}
