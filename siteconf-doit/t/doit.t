#!perl
#
# t/doit.t - dodo.py: escapes, the options footer, and doit building
# targets with names from plain ASCII up to Unicode and a C0 control

use strict;
use warnings;
use Test::More tests => 31;

use Cwd qw( getcwd );
use File::Spec;
use File::Temp qw( tempdir );
use RdKw::WwW::SiteConf::Builder::Doit;

use FindBin;
use lib "$FindBin::Bin/lib";
use Tools qw( doit_cmd fs_bytes fs_surprise );

my $backend = 'RdKw::WwW::SiteConf::Builder::Doit';
my $doit = doit_cmd();
my $name = "out/\x{8336} \x{1f40d} %'\$\$\n";
my $plan = plan_for($name);
my ($file) = $backend->emit($plan, 'dodo.py');
like($file->[1], qr/\A# -\*- coding: utf-8 -\*-\n/, 'coding cookie');
unlike($file->[1], qr/[^\x00-\x7f]/, 'ASCII only');
like($file->[1], qr/\\u8336.*\\U0001f40d/, 'code point escapes');
is(RdKw::WwW::SiteConf::Builder::Doit::_literal("\a\b\t\n\x0b\f\r\x1b\\n"),
	q{'\a\b\t\n\v\f\r\x1b\\\\n'}, 'short escapes and literal backslash');
unlike($file->[1], qr/^options = /m, 'no footer without options');
for my $case (
	[ { clean => '', mode => 'cmdline', arg_prefix => undef, no_chdir => undef, purge => undef },
	  q(-Smode=cmdline -Sarg_prefix=arg -Sno_chdir=1 -Sclean=clean -Spurge=purge) ],
	[ { mode => 'cmdline', arg_prefix => '', no_chdir => '0' },
	  q(-Smode=cmdline -Sarg_prefix= -Sno_chdir=0) ],
) {
	my ($configured) = $backend->emit({ %$plan, opt => $case->[0] }, 'dodo.py');
	like($configured->[1], qr/^options = '\Q$case->[1]\E'\n\z/m, 'normalized options at EOF');
}
# Each name adds to the one before it what a file system or a code page
# is likelier to refuse, so a failure shows the first step that broke.
my @run = (
	[ 'ASCII', 'plain' ],
	[ 'shell syntax', "a b %'\$\$;&" ],
	[ 'Latin-1', "caf\x{e9}" ],
	[ 'CJK', "caf\x{e9} \x{8336}" ],
	[ 'non-BMP', "caf\x{e9} \x{8336} \x{1f40d}" ],
	[ 'C0 control', "\x{8336} \x{1f40d} %'\$\$\n" ],
);
my $have_doit = system("$doit --version >" . File::Spec->devnull . " 2>&1") == 0;
# doit prints the task name, which Python on Windows writes in the
# ANSI code page unless in UTF-8 mode.
local $ENV{PYTHONUTF8} = 1;
foreach my $case (@run) {
	my ($what, $leaf) = @$case;
	SKIP: {
		$have_doit or skip 'no doit', 4;
		my $bytes = fs_bytes($leaf);
		skip "$what: the ANSI code page cannot represent the name", 4 unless defined $bytes;
		my $why = fs_surprise($bytes, tempdir(CLEANUP => 1));
		skip "$what: the file system: $why", 4 if defined $why;
		my ($dodo) = $backend->emit(plan_for("out/$leaf"), 'dodo.py');
		my $cwd = getcwd();
		chdir tempdir(CLEANUP => 1) or die $!;
		open my $py, '>', 'dodo.py' or die $!;
		print $py $dodo->[1];
		close $py or die $!;
		open my $in, '>', 'input' or die $!;
		print $in "first\n";
		close $in or die $!;
		is(system($doit), 0, "$what: run the recipe");
		ok(-f "out/$bytes", "$what: the shell wrote the declared target");
		open $in, '>>', 'input' or die $!;
		print $in "second\n";
		close $in or die $!;
		is(system($doit), 0, "$what: rebuild after the input changed");
		is(-s "out/$bytes", -s 'input', "$what: the target was rebuilt");
		chdir $cwd or die $!;
	}
}

# One target that first runs commands which fail or move away, then
# writes $name from the file input.
sub plan_for
{
	my ($name) = @_;
	return {
		prog => 'test', dirs => [], order => ['x'],
		goals => [ { name => 'all', files => ['x'] } ],
		node => { x => { bpath => $name, deps => ['input'], recipe => [
			[ [ text => '-false' ] ], [ [ text => 'cd /' ] ],
			[ [ text => 'cat input > ' ], [ word => $name ] ],
		] } },
	};
}
