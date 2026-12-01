#!perl
#
# t/globals.t - global state preservation

use 5.008;
use strict;
use warnings;

use Test::More tests => 6;
use Errno qw( EACCES ENOENT );
use IO::Handle ();
use RdKw::I18N::CodeSets;

my $cs = RdKw::I18N::CodeSets->new(stderr => 'UTF-8');
my $input = "one\ntwo\nthree\n";
open my $fh, '<', \$input or die $!;
open my $other, '<', \$input or die $!;
my $encoding = $cs->can('encoding');
{
	no warnings 'redefine';
	local *RdKw::I18N::CodeSets::encoding = sub {
		my $result = $encoding->(@_);
		my $line = <$other>;
		$! = ENOENT;
		$@ = 'encoding error';
		$? = 256;
		$_ = 'encoding topic';
		$/ = undef;
		$result;
	};
	foreach my $call (sub { $cs->diag('%s', 'one'); },
		sub { $cs->diag_name("it's"); }, sub { $cs->tagmsg('test', 'one'); })
	{
		my $line = <$fh>;
		my $nr = $.;
		local $_ = 'caller topic';
		local $/ = "\n";
		$! = EACCES;
		$@ = 'caller error';
		$? = 512;
		$call->();
		my @state = ($., 0 + $!, $@, $?, $_, $/);
		is_deeply(\@state, [$nr, EACCES, 'caller error', 512, 'caller topic', "\n"],
			'diagnostics preserve caller globals');
		$. = 10 + $nr;
		is($fh->input_line_number, 10 + $nr, 'line number still refers to caller handle');
		$. = $nr;
	}
}
