#!perl
#
# t/e2e-glob.t - siteconf -g, then GNU make, for a source and a
# target of Makefile.in whose names resemble a dynamic route:
# feed/[year]/index.html.  A glob would match the decoy files too.

use strict;
use warnings;
use Test::More;
use FindBin;
use lib "$FindBin::Bin/lib";
use E2E qw( capture );
use TestPaths qw( script_path perl5lib );
use Tools qw( gmake_since );

use File::Basename qw( dirname );
use File::Path qw( make_path );
use File::Temp qw( tempdir );
use RdKw::WwW::GenGenLib qw( write_make );

my $script = script_path();
$ENV{PERL5LIB} = perl5lib();
# The cp of MSYS2 expands wildcards in its Windows command line, which the
# gmake of MSWin32 writes without the quotes of the recipe: [year] would
# match the decoys.  `noglob' turns that off.
$ENV{MSYS} = join ' ', grep { defined && length } $ENV{MSYS}, 'noglob' if $^O eq 'MSWin32';

my $gmake = gmake_since(0, 0);
plan tests => 10;

sub run
{
	my ($dir, @cmd) = @_;
	my $out = capture({ dir => $dir, stderr => 1 }, @cmd);
	($? >> 8, $out);
}

sub contents { open my $fh, '<', $_[0] or return; local $/; <$fh>; }

# The source, and files that [year] and [id] would match (y, e, a, r; i, d)
sub project
{
	my $dir = tempdir(CLEANUP => 1);
	make_path("$dir/MY");
	my %f = (
		MANIFEST => "MAKE all\n\tNEED feed/2024/index.html\n\tNEED feed/[id].html\n",
		'Makefile.in' =>
			"feed/2024/index.html: \${a}/feed/[year]/index.html\n"
			. "\tcp \${A}/\${a}/\${<:Q} \${B}/\${b}/\${\@:Q}\n"
			. "feed/[id].html: \${a}/feed/[year]/index.html\n"
			. "\tcp \${A}/\${a}/\${<:Q} \${B}/\${b}/\${\@:Q}\n",
		'html/feed/[year]/index.html' => "year\n",
		(map { ("html/feed/$_/index.html" => "decoy $_\n") } qw( y e a r )),
	);
	for my $name (keys %f) {
		make_path(dirname("$dir/$name"));
		open my $fh, '>', "$dir/$name" or die "$name: $!";
		print $fh $f{$name};
		close $fh or die;
	}
	write_make("$dir/MY/config.mk", { A => '.', B => '.', a => 'html', b => 'site', c => 'site',
		R => 'Makefile.in', F => 'MANIFEST', e => '.ok' }, prog => 'test');
	$dir;
}

sub builds
{
	my ($G, $tool, $up_to_date) = @_;
	my $dir = project();
	my ($status, $out) = run($dir, $^X, $script, '-g', '-q', '-G', $G);
	is($status, 0, "siteconf -g -G $G") or return diag $out;
	($status, $out) = run($dir, $tool);
	is($status, 0, "$G builds it") or return diag $out;
	is(contents("$dir/site/feed/2024/index.html"), "year\n", 'the source is [year], not a decoy');
	is(contents("$dir/site/feed/[id].html"), "year\n", 'and a target [id].html is that file');
	ok($up_to_date->($dir), '... and then it is up to date');
	my $t = time + 10;
	utime $t, $t, "$dir/html/feed/$_/index.html" or die $! for qw( y e a r );
	ok($up_to_date->($dir), '... whatever a wildcard would have matched');
	utime $t + 1, $t + 1, "$dir/html/feed/[year]/index.html" or die $!;
	ok(!$up_to_date->($dir), '... and out of date when [year] is newer');
}

SKIP: {
	skip 'no GNU make', 7 unless $gmake;
	builds('gmake', $gmake, sub { !(run($_[0], $gmake, '-q'))[0] });
}
{
	my $dir = project();
	my ($status, $out) = run($dir, $^X, $script, '-g', '-q', '-G', 'make');
	isnt($status, 0, 'POSIX Make rejects a wildcard in a name');
	like($out, qr/make cannot name .*GNU Make can/s, 'rejected by the backend');
	ok(!-e "$dir/Makefile", 'no Makefile written');
}
