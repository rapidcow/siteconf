#!perl
#
# t/globals.t - global state preservation

use 5.008;
use strict;
use warnings;

use Test::More tests => 12;
use Errno qw( EACCES ENOENT );
use IO::Handle ();
use RdKw::L10N::TextDomain ();

my $input = "one\ntwo\nthree\n";
open my $fh, '<', \$input or die $!;
open my $other, '<', \$input or die $!;

# Simulate a gettext backend reading a catalog and changing globals.
sub disturb
{
	my $line = <$other>;
	$! = ENOENT;
	$@ = 'backend error';
	$? = 256;
	$_ = 'backend topic';
	$/ = undef;
}
{
	local $INC{'Locale/Messages.pm'} = __FILE__;
	local $Locale::Messages::VERSION = '1.17';
	no warnings qw( redefine once );
	local *Locale::Messages::bind_textdomain_codeset = sub { 1; };
	local *Locale::Messages::dgettext = sub { disturb(); $_[1]; };
	local *Locale::Messages::dngettext = sub { disturb(); $_[2]; };
	local *Locale::Messages::dpgettext = sub { disturb(); $_[2]; };
	local *Locale::Messages::dnpgettext = sub { disturb(); $_[3]; };
	RdKw::L10N::TextDomain->import('test');
	my @calls = (
		sub { __('one'); }, sub { __n('one', 'many', 2); },
		sub { __p('ctx', 'three'); }, sub { __np('ctx', 'four', 'fours', 2); },
	);
	my @want = qw( one many three fours );
	$input = join '', map { "$_\n" } 1 .. @calls;
	foreach my $call (@calls) {
		my $line = <$fh>;
		my $nr = $.;
		local $_ = 'caller topic';
		local $/ = "\n";
		$! = EACCES;
		$@ = 'caller error';
		$? = 512;
		my $result = $call->();
		my @state = ($., 0 + $!, $@, $?, $_, $/);
		is_deeply(\@state, [$nr, EACCES, 'caller error', 512, 'caller topic', "\n"],
			'gettext preserves caller globals');
		is($result, $want[$nr - 1], 'gettext returns the message');
		$. = 10 + $nr;
		is($fh->input_line_number, 10 + $nr, 'line number still refers to caller handle');
		$. = $nr;
	}
}
