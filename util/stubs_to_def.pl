#!/usr/bin/perl
# Writes revsecurity.def, the exports of the Windows revsecurity.dll, from a
# .stubs file: exactly the functions the engine looks up in it (the weak
# stubs util/weak_stub_maker.pl makes from the same file), so the two cannot
# drift apart when OpenSSL renames a function.
#
#   perl util/stubs_to_def.pl thirdparty/libopenssl/ssl.stubs revsecurity.def
use strict;
use warnings;

my ($in, $out) = @ARGV;
die "usage: stubs_to_def.pl <stubs> <def>\n" unless defined $out;
open(my $fh, '<', $in) or die "$in: $!\n";
my (@names, %seen);
while (my $line = <$fh>) {
	next unless $line =~ /^\s*\??\s*([A-Za-z_][A-Za-z0-9_]*)\s*:/;
	push @names, $1 unless $seen{$1}++;
}
close($fh);
die "$in: no functions\n" unless @names;
open(my $o, '>', $out) or die "$out: $!\n";
binmode($o);
print $o "LIBRARY REVSECURITY\r\nEXPORTS\r\n";
my $n = 0;
print $o "    $_    @" . ++$n . "\r\n" for @names;
close($o) or die "$out: $!\n";
