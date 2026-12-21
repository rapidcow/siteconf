#!perl
#
# t/general.t - the tem preset: Template Toolkit

use strict;
use warnings;
use Test::More;
use FindBin;
use lib "$FindBin::Bin/lib";
use E2E qw( capture );
use TestPaths qw( project_root script_path perl5lib );

use File::Path qw( make_path );
use File::Spec;
use File::Temp qw( tempdir );

eval { require Template; 1; } or plan skip_all => 'Template is not installed';
my $script = script_path();
plan tests => 53;
# The preset comes from the built share
local $ENV{PERL5LIB} = join ':', project_root() . '/blib/lib', perl5lib();

my $tmp = tempdir(CLEANUP => 1);
chdir $tmp or die $!;
make_path('html');

sub run
{
	my $out = capture({ stderr => 1 }, $^X, @_);
	($? >> 8, $out);
}
sub slurp { open my $fh, '<:encoding(UTF-8)', $_[0] or return ''; local $/; <$fh>; }
sub spew
{
	my ($name, $text) = @_;
	open my $fh, '>:encoding(UTF-8)', $name or die "$name: $!";
	print $fh $text;
	close $fh or die;
}

my ($status, $out) = run($script, 'init', '-q', '-P', 'tem');
is($status, 0, 'init -P tem') or diag $out;
my $configure = slurp('configure');
my $gengenlib_version = qr/0\.01(?:_?00)?/;
unlike($configure, qr/"RdKw::WwW::GenLib"/, 'configure needs no GenLib');
like($configure, qr/use RdKw::WwW::GenGenLib $gengenlib_version(?= )|\[ "RdKw::WwW::GenGenLib", "$gengenlib_version" \]/, '... but GenGenLib 0.01 or 0.01_00');
my $render = slurp('render');
unlike($render, qr/\$target|locate|location|RdKw::WwW::GenLib\b/, 'render has no location to speak of, nor GenLib');
like($render, qr/^use RdKw::WwW::GenGenLib $gengenlib_version /m, '... and uses the GenGenLib it needs');

# GenGenLib before 0.0100 is not written for: by any preset, or none
for my $pin ('0', '0.0003', '0.0099') {
	for my $preset (qw( tem web none )) {
		my ($st, $o) = run($script, 'init', '-q', '-f', '-P', $preset, '-o', '/dev/null',
			"-MRdKw::WwW::GenGenLib=$pin");
		like($o, qr/-MRdKw::WwW::GenGenLib=\Q$pin\E: version $gengenlib_version or later is required/,
			"no -P $preset for GenGenLib $pin");
	}
}
($status, $out) = run($script, 'init', '-q', '-f', '-P', 'tem', '-o', 'configure:configure.m',
	'-o', 'render:/dev/null', '-MRdKw::WwW::GenGenLib');
like($status ? $out : slurp('configure.m'), qr/\[ "RdKw::WwW::GenGenLib", "$gengenlib_version" \]/,
	'-MRdKw::WwW::GenGenLib, with no version: the one it needs anyway');
($status, $out) = run($script, 'init', '-q', '-f', '-P', 'tem', '-o', 'configure:configure.m',
	'-o', 'render:/dev/null', '-MRdKw::WwW::GenGenLib=0.02');
like($status ? $out : slurp('configure.m'), qr/\[ "RdKw::WwW::GenGenLib", "0\.02" \]/,
	'... a later one: as told');

# -M-module drops what the preset asked for; a later -Mmodule is back
($status, $out) = run($script, 'init', '-q', '-f', '-P', 'tem', '-o', 'configure:configure.m',
	'-o', 'render:/dev/null', '-M-Template');
unlike($status ? $out : slurp('configure.m'), qr/"Template"/, '-M-Template: dropped');
($status, $out) = run($script, 'init', '-q', '-f', '-P', 'tem', '-o', 'configure:configure.m',
	'-o', 'render:/dev/null', '-M-Template', '-MTemplate=2');
like($status ? $out : slurp('configure.m'), qr/\[ "Template", (?:2|"2") \]/, '... -MTemplate=2 after it: back');
foreach (qw( I18N::CodeSets L10N::TextDomain WwW::GenGenLib )) {
	($status, $out) = run($script, 'init', '-q', '-f', '-P', 'tem', '-o', '/dev/null',
		"-M-RdKw::$_");
	like($out, qr/-M-RdKw::$_: cannot drop core dependencies/, "... but not $_");
}
($status, $out) = run($script, 'init', '-q', '-f', '-P', 'tem', '-o', '/dev/null', '-M-Template=2');
like($out, qr/-M-Template=2: no version for what is dropped/, '... nor with a version');
($status, $out) = run($script, 'init', '-q', '-f', '-P', 'tem', '-o', '/dev/null', '-M-');
like($out, qr/-M-: bad module name/, '... nor nothing');

# -M5.010 and -Mv5.36 set the perl version in the headers of configure and render.
like($configure, qr/^use 5\.008;$/m, 'configure uses perl 5.008 by default');
like($render, qr/^use 5\.008;$/m, '... and so does render');
($status, $out) = run($script, 'init', '-q', '-f', '-P', 'tem', '-o', 'configure:configure.m',
	'-o', 'render:render.m', '-M5.010', '-Mv5.36');
is($status, 0, 'init -M5.010 -Mv5.36') or diag $out;
like(slurp('configure.m'), qr/^use v5\.36;$/m, '... configure uses the later perl version');
like(slurp('render.m'), qr/^use v5\.36;$/m, '... and so does render');
foreach (
	[ '-M-5.010', 'cannot drop core dependencies' ],
	[ '-M5.010=1', 'bad version' ],
	[ '-Mv5..1', 'bad version' ],
	[ '-M5.006', 'version 5\.008 or later is required' ],
	[ '-M5', 'version 5\.008 or later is required' ],
) {
	my ($arg, $why) = @$_;
	($status, $out) = run($script, 'init', '-q', '-f', '-P', 'tem', '-o', '/dev/null', $arg);
	like($out, qr/\Q$arg\E: $why/, "$arg: $why");
}

mkdir 'build' or die "mkdir: $!";
($status, $out) = run('configure', '-q', '-DB=build', '-Ogreeting=hello');
is($status, 0, 'configure, with no site_url') or diag $out;

# The renderer reads only the options that it lists.
{
	my $text = slurp('render');
	$text =~ s/^my \@opts = \(\);$/my \@opts = qw( greeting );/m
		or die "render: no \@opts to edit";
	spew('render', $text);
}
spew('html/a.txt', "[%# HAVE: \${a}/a.txt: -%]\n[% O.greeting %], [% D.b %]!\n");
($status, $out) = run('render', '-B', 'build', '--', 'html/a.txt', 'out.txt');
is($status ? $out : slurp('out.txt'), "hello, site!\n", 'render: D and O');
spew('html/e.txt', "[%# HAVE: \${a}/e.txt: -%]\n[% expand('./\${a}/x\${U+0020}y') %]\n");
($status, $out) = run('render', '-B', 'build', '--', 'html/e.txt', 'out.txt');
is($status ? $out : slurp('out.txt'), File::Spec->canonpath('html/x y') . "\n",
	'render: expand, which drops a leading ./');
($status, $out) = run('render', '-B', 'build', '-v', 'expand=1', '--', 'html/a.txt', 'out.txt');
like($out, qr/-v expand: cannot set built-in variable `expand'/, '... which -v cannot set');
spew('html/f.txt', "[%# HAVE: \${a}/f.txt: -%]\n[% escape('\xc3\xa9 x', unicode => 1) %]"
	. "|[% expand('\${nope}/x', on_missing => 'vanish') %]\n");
($status, $out) = run('render', '-B', 'build', '--', 'html/f.txt', 'out.txt');
is($status ? $out : slurp('out.txt'), "\xc3\xa9\${U+0020}x|x\n", 'render: escape and expand with options');
spew('html/g.txt', "[%# HAVE: \${a}/g.txt: -%]\n[% file('x') %]\n");
($status, $out) = run('render', '-B', 'build', '--', 'html/g.txt', 'out.txt');
like($out, qr/usage error - \[% file %\]/, 'render: file takes no argument');

spew('html/inc.txt', "included\n");
spew('html/b.txt', "[%# HAVE: html/b.txt: -%]\n[% INCLUDE inc.txt %]");
($status, $out) = run('render', '-B', 'build', 'html/a.txt');
is($out, "hello, site!\n", 'render: without bpath, to the standard output');
($status, $out) = run('render', '-B', 'build', '--', 'html/b.txt', 'out.txt');
is($status ? $out : slurp('out.txt'), "included\n", '... and what it INCLUDEs, declared or not');

# The template declares its path with HAVE under ${a} (using either form,
# as b.txt has it), as for the web renderer
spew('html/d.txt', "no header\n");
($status, $out) = run('render', '-B', 'build', '--', 'html/d.txt', 'out.txt');
isnt($status, 0, 'no HAVE: fails');
like($out, qr/html\/d\.txt.*missing HAVE/, '... and reports the error');
spew('html/d.txt', "[%# HAVE: other/d.txt: -%]\n");
($status, $out) = run('render', '-B', 'build', '--', 'html/d.txt', 'out.txt');
isnt($status, 0, 'a HAVE that is not the source: fails');
my $d_txt = File::Spec->canonpath('html/d.txt');
like($out, qr/You HAVE `other\/d\.txt'[^\n]*,\n.*but I got `\Q$d_txt\E'/,
	'... and reports the error');
# A file that is given is not inferred, so its HAVE is not checked.
spew('html/d.txt', "[%# HAVE: other/d.txt: -%]\n[%# GIVE: g.txt: -%]\n[% file %]\n");
($status, $out) = run('render', '-B', 'build', '--', 'html/d.txt', 'out.txt');
is($status ? $out : slurp('out.txt'), "g.txt\n", 'with GIVE, HAVE is not checked');
spew('html/d.txt', "no header\n");
($status, $out) = run('render', '-B', 'build', '-v', 'file=v.txt', '--', 'html/d.txt', 'out.txt');
is($status ? $out : slurp('out.txt'), "no header\n", '... nor with -v file');

# Out of the tree: the output has an absolute path, which Template
# would not have (ABSOLUTE)
mkdir "$tmp/out" or die "mkdir: $!";
($status, $out) = run('configure', '-q', "-DB=$tmp/out", '-Ogreeting=hello');
is($status, 0, 'configure, out of the tree') or diag $out;
spew("$tmp/out/gen.txt", "made\n");
# A template string reads `\' as an escape.
(my $gen = "$tmp/out/gen.txt") =~ tr{\\}{/};
spew('html/c.txt', "[%# HAVE: \${a}/c.txt: -%]\n[%# NEED: \${B}/gen.txt: -%]\n[% INCLUDE \"$gen\" %]");
($status, $out) = run('render', '-B', "$tmp/out", '--', 'html/c.txt', 'out.txt');
like($out, qr/absolute paths are not allowed/, 'by its absolute name, not even what is declared');

SKIP: {
	eval { require RdKw::WwW::GenGenLib::Template::Provider; 1; }
		or skip 'RdKw::WwW::GenGenLib::Template::Provider is not installed', 4;
	($status, $out) = run($script, 'init', '-q', '-f', '-P', 'tem', '-o', 'configure:/dev/null',
		'-MRdKw::WwW::GenGenLib::Template::Provider');
	is($status, 0, 'init -P tem, with the provider') or diag $out;
	($status, $out) = run('render', '-B', "$tmp/out", '--', 'html/c.txt', 'out.txt');
	is($status ? $out : slurp('out.txt'), "made\n", 'what is declared is loaded, by any name');
	spew('html/c.txt', "[%# HAVE: \${a}/c.txt: -%]\n[% INCLUDE \"$gen\" %]");
	($status, $out) = run('render', '-B', "$tmp/out", '--', 'html/c.txt', 'out.txt');
	like($out, qr/undeclared dependency: .*out[\\\/]gen\.txt/,
		'... and what is not, is refused (CHECK_DEPS)');
	($status, $out) = run('render', '-B', "$tmp/out", '--', 'html/b.txt', 'out.txt');
	my $inc_txt = File::Spec->canonpath('html/inc.txt');
	like($out, qr/undeclared dependency: `\Q$inc_txt\E'/,
		'... even by a relative name');
}

chdir '/';
