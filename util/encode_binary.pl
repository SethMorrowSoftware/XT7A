#!/usr/bin/env perl

use warnings;

# encode_binary.pl - embed a binary file as a C byte array
#
# Usage: encode_binary.pl <source> <dest> <varname>
#
# Writes a .cpp file containing:
#   <varname>[]        - the file contents
#   <varname>_length   - the file size
#
# On ELF platforms (Linux, FreeBSD, Haiku) the data is placed in a named
# ".icon" section so it can be located/extracted via readelf/objcopy.

my $sourceFile	= $ARGV[0];
my $destFile	= $ARGV[1];
my $varName		= $ARGV[2];

# Read in the source file (binary safe)
open INPUT, "<$sourceFile"
	or die "Could not open source file \"$sourceFile\": $!";
binmode INPUT;
local $/;
my $input = <INPUT>;
close INPUT;

# Split into bytes
my @bytes = unpack('C*', $input);

# Convert to a list of uint8_t values appropriate for an array in C
my $cArray = "";
my $index;
my $length = scalar @bytes;
for ($index = 0; $index < $length; $index++)
{
	$cArray .= sprintf("0x%02x, ", $bytes[$index]);
	if ($index % 16 == 15)
	{
		$cArray .= "\n\t";
	}
}

# Tidy up the output
if ($index % 16 == 0)
{
	substr($cArray, -4) = "";
}
else
{
	substr($cArray, -2) = "";
}

# Write to the output file
open OUTPUT, ">$destFile"
	or die "Could not open output file \"$destFile\": $!";
print OUTPUT "#if defined(_LINUX) || defined(__FreeBSD__) || defined(__HAIKU__)\n";
print OUTPUT "__attribute__((section(\".icon\")))\n";
print OUTPUT "#endif\n";
print OUTPUT "unsigned char ${varName}[] =\n{\n\t$cArray\n};\n";
print OUTPUT "unsigned int ${varName}_length = $length;\n";
close OUTPUT;
