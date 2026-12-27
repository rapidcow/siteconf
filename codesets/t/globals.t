#!perl
#
# t/globals.t - global state preservation

use 5.008;
use strict;
use warnings;

use Test::More tests => 11;
use Errno qw( EACCES ENOENT );
use IO::Handle ();
use RdKw::I18N::CodeSets;
use RdKw::I18N::CodeSets::Functions qw( qq_unicode tagmsg );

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

{
	local $RdKw::I18N::CodeSets::LOCALE = $cs;
	local $@ = 'caller error';
	is(tagmsg('test', $@), "test: caller error\n", 'tagmsg accepts $@ directly');
	my $line = <$other>;
	my $nr = $.;
	is(tagmsg('test', $.), "test: $nr\n", 'tagmsg accepts $. directly');
	local $^E = EACCES;
	my $error = "$^E";
	is(tagmsg('test', $^E), "test: $error\n", 'tagmsg accepts $^E directly');
	local $? = 512;
	is(RdKw::I18N::CodeSets::qq_unicode($?), '"512"', 'qq_unicode quotes the original $?');
	$? = 512;
	is(qq_unicode($?), '"512"', 'the exported qq_unicode quotes the original $?');
}
