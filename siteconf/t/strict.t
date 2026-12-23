#!perl
#
# t/strict.t - siteconf -g -A: every WANT that
# cannot be had is a failure; and -n, with which nothing is written.

use strict;
use warnings;
use Test::More tests => 55;
use FindBin;
use lib "$FindBin::Bin/lib";
use E2E qw( capture );
use TestPaths qw( script_path perl5lib );

use File::Find qw( find );
use File::Path qw( make_path );
use File::Temp qw( tempdir );
use RdKw::WwW::GenGenLib qw( write_make );

my $script = script_path();
local $ENV{PERL5LIB} = perl5lib();
my $dir = tempdir(CLEANUP => 1);
make_path("$dir/MY", "$dir/html");
sub put {
	my ($name, $text) = @_;
	open my $fh, '>', "$dir/$name" or die $!;
	print $fh $text;
	close $fh or die $!;
}
sub slurp { open my $fh, '<', "$dir/$_[0]" or return ''; local $/; <$fh>; }
put('MANIFEST', <<'M');
MAKE broken
    NEED missing
    NEED partial
    WANT absent
    NEED present
MAKE small
    NEED present
    WANT absent
MAKE other
    NEED other.html
MAKE soft
    NEED soft.html
M
put('Makefile.in', "present other.html partial soft.html: \n\tcp \${a}/\${\@} \${b}/\${\@}\n");
put('html/present', 'present');
put('html/other.html', 'other');
put('html/soft.html', "# WANT: gone\n");
put('html/partial', "# NEED: missing-dependency\n");
write_make("$dir/MY/config.mk", {
	A => '.', B => '.', a => 'html', b => 'site', c => 'site', e => '.ok',
	F => "$dir/MANIFEST", R => "$dir/Makefile.in",
}, prog => 'test');
sub run {
	my $out = capture({ dir => $dir, stderr => 1 }, $^X, $script, @_);
	($? >> 8, $out);
}
# Every file in the project, with its contents
sub snapshot {
	my %file;
	find({ no_chdir => 1, wanted => sub {
		-f $_ or return;
		(my $name = $_) =~ s!\A\Q$dir\E/!!;
		$file{$name} = slurp($name);
	} }, $dir);
	\%file;
}

my ($status, $out) = run('-g', '-t', 'small');
cmp_ok($status, '==', 0, 'without -A, a dropped WANT is no failure') or diag $out;
like($out, qr/^W:.*goal `small' WANTs `absent'/m, '... but a warning');
unlike($out, qr/^E:/m, '... and no error');

# --- -n writes nothing, and has the exit status of a run without it
my $before = snapshot();
($status, $out) = run('-gAn', '-t', 'small');
is($status, 1, '-gAn: a dropped WANT sets the exit status') or diag $out;
like($out, qr/^W:.*goal `small' WANTs `absent'/m, '... and is reported');
like($out, qr/^Would update Makefile$/m, '... as is what would be written');
is_deeply(snapshot(), $before, '... but no file changes');
($status, $out) = run('-gn', '-t', 'small', '-o', 'New.mk');
is($status, 0, '-gn: a dropped WANT is no failure') or diag $out;
like($out, qr/^Would write New\.mk$/m, '... and a new file is reported');
unlike($out, qr/^(?:Would \w+ MY\/MANIFEST|Done!|To build)/m, '... but not one that would stay the same, nor what to run');
is_deeply(snapshot(), $before, '... and no file is made');
($status, $out) = run('-gn', '-t', 'small');
unlike($out, qr/^Would/m, '-gn: nothing to do after the same command');
($status, $out) = run('-gAnq', '-t', 'other');
is("$status$out", '0', '-gAnq: every WANT could be had');

($status, $out) = run('-gA', '-t', 'small');
is($status, 1, '-gA: a dropped WANT sets the exit status');
like($out, qr/^W:.*goal `small' WANTs `absent'/m, '... as an error');
like($out, qr/^W:/m, '... still a warning');
like(slurp('Makefile'), qr/^small: site\/present$/m, 'the build file is still written, without it');
like(slurp('Makefile'), qr/options: -A -t small/, '... recording -A in its header');

($status, $out) = run('-gAqt', 'small');
cmp_ok($status, '!=', 0, '-q does not hide the failure') or diag $out;
like($out, qr/^W:.*goal `small' WANTs `absent'/m, '... nor the warning');
is($status, 1, '... and the exit status is 1');
unlike($out, qr/^E:/m, '... but it hides the reason for it');

($status, $out) = run('-gA', '-t', 'WANT:broken');
cmp_ok($status, '!=', 0, '-A with a WANT: goal');
like($out, qr/^W:.*goal `broken' WANTs `partial'/m, '... reports dropped files');

($status, $out) = run('-gA', '-t', 'other');
is($status, 0, '-A is fine if every WANT could be had') or diag $out;
unlike($out, qr/^[EW]:/m, '... and produces no warnings or errors');
like(slurp('Makefile'), qr/options: -A -t other/, '... recording -A in the header of the build file');

# --- a target that WANTs what is missing
foreach my $mode ('-g', '-gA') {
	($status, $out) = run($mode, '-t', 'soft');
	like($out, qr/^W:   but it is missing\.\nW:   \.\.\. going on without it\. :\($/m, "$mode: we go on without a WANT of a target");
}
foreach my $mode ('-gn', '-gAn') {
	($status, $out) = run($mode, '-t', 'soft');
	like($out, qr/^W: target `soft\.html' WANTs `gone'$/m, "$mode: a WANT of a target is reported");
	unlike($out, qr/going on without it/, '... but we do not go on');
}

# --- a generator that fails
$before = snapshot();
($status, $out) = run('-g', '-t', 'other', '-Scmd.touch=@');
like($out, qr/^E: -Scmd\.touch: no command to run$/m, 'the generator fails');
is_deeply(snapshot(), $before, '... and nothing is written');

# --- the exit status of a NEED that cannot be had, and of other errors
foreach my $case ([ '-g', 1 ], [ '-gn', 1 ], [ '-gq', 1 ], [ '-gA', 2 ], [ '-gAn', 2 ], [ '-gAq', 2 ]) {
	my ($mode, $want) = @$case;
	($status, $out) = run($mode, '-t', 'NEED:broken');
	is($status, $want, "$mode: a NEED that cannot be had") or diag $out;
}
put('Syntax', "MAKE all\n\tNOPE present\n");
put('Syntax.in', "present\n");
put('html/syntax', "# NEED: \${nope}/x\n");
put('Header', "MAKE all\n\tNEED syntax\n");
put('Header.in', "syntax:\n\tcp\n");
foreach my $case ([ 'MANIFEST', '-F', 'Syntax' ], [ 'Makefile.in', '-R', 'Syntax.in' ],
	[ 'a header', '-F', 'Header', '-R', 'Header.in' ])
{
	my ($what, @args) = @$case;
	foreach my $mode ('-g', '-gA') {
		($status, $out) = run($mode, @args);
		is($status, 255, "$mode: a syntax error in $what") or diag $out;
	}
}

for my $mode ('-i', '-l') {
	($status, $out) = run($mode, '-A');
	isnt($status, 0, "-A is not for $mode");
	like($out, qr/-A is not permitted in mode/, '... and it reports the error');
}
foreach my $mode ([ '-l' ], [ '-e', 'x' ]) {
	($status, $out) = run(@$mode, '-n');
	isnt($status, 0, "-n is not for $mode->[0]");
	like($out, qr/-n is not permitted in mode/, '... and it reports the error');
}
