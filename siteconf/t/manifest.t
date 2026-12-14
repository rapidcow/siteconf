#!perl
#
# t/manifest.t - the MANIFEST format

use strict;
use warnings;
use Test::More tests => 45;

use File::Temp qw( tempdir );
# Pin LANGUAGE to C so gettext does not translate the messages matched below.
BEGIN { $ENV{LANGUAGE} = 'C'; }
use RdKw::I18N::CodeSets ();
use RdKw::WwW::SiteConf;

# read_manifest does not look at the configuration; fake an object.
my $sc = bless {}, 'RdKw::WwW::SiteConf';
sub parse { my $t = shift; $sc->read_manifest(\$t); }
sub files { [ map { $_->{file} } @{ $_[0] } ]; }

my @g = parse(<<'M');
# comment

MAKE all
  NEED file1  # trailing comment
	NEED  file2
MAKE small-subset
WANT file1
    NEED a/b.c
M
is(scalar @g, 2, 'two goals');
is($g[0]->{name}, 'all', 'name');
is_deeply(files($g[0]->{need}), [qw( file1 file2 )], 'indentation is only for the eyes');
is_deeply(files($g[1]->{want}), ['file1'], 'WANT');
is_deeply(files($g[1]->{need}), ['a/b.c'], 'NEED after WANT');
is($g[0]->{need}->[1]->{line}, 5, 'line numbers kept');

sub bad {
	my ($text, $re, $what) = @_;
	ok(!eval { parse($text) }, "$what: dies");
	like($@, $re, "$what: reports the reason");
}
bad("NEED x\n", qr/NEED before any MAKE/, 'orphan');
bad("MAKE a\nNEED /etc/passwd\n", qr/must be relative/, 'absolute');
bad("MAKE a\nNEED ../x\n", qr/out of tree/, 'dotdot');
# Accept either quoting style in the error returned by GenGenLib.
bad("MAKE a\nNEED a\$b\n", qr/\AE: (?:MANIFEST|`MANIFEST') line 2: bad substitution: \$\{b\}$/, 'a variable');
is_deeply(files((parse("MAKE a\nNEED a\${\$}b\n"))[0]->{need}), ['a$b'], 'an escaped $, unescaped (for the backend to escape)');
is_deeply(files((parse("MAKE a\nNEED a\${U+0025}b a%b#c\n"))[0]->{need}), ['a%b', 'a%b#c'],
	'a % and a # in a word (for the backend to escape)');
@g = parse("MAKE a\nNEED a\${U+0020}b\nWANT c\${U+20}d\n");
is_deeply(files($g[0]->{need}), ['a b'], 'an escaped blank in NEED');
is_deeply(files($g[0]->{want}), ['c d'], 'a short escaped blank in WANT');
bad("MAKE a\nNEED \${U+002E}\${U+002E}/x\n", qr/out of tree/, 'an escaped ..');
bad("MAKE a\nWANT ok\nNEED x\nWANT /y\nNEED ../z\n", qr/line 4: .*must be relative/,
	'in declaration order');
# The names MSWin32 refuses.  _check_file asks $^O and $BACKSLASH_DIRS,
# so the test runs on every system.
{
	local $^O = 'MSWin32';
	local $RdKw::WwW::SiteConf::Builder::BACKSLASH_DIRS = 1;
	bad("MAKE a\nNEED c:x\n", qr/`c:x' must be relative/, 'MSWin32: on a drive');
	bad("MAKE a\nNEED \${U+005C}x\n", qr/must be relative/, 'MSWin32: a leading backslash');
	bad("MAKE a\nNEED a\${U+005C}..\${U+005C}..\${U+005C}x\n", qr/out of tree/, 'MSWin32: .. between backslashes');
	bad("MAKE a\nNEED man/3/File::Spec.html\n", qr/`man\/3\/File::Spec\.html' must not contain `:' on MSWin32/,
		'MSWin32: a colon after a drive letter would be');
	is_deeply(files((parse("MAKE a\nNEED a\${U+005C}b\n"))[0]->{need}), ['a\\b'],
		'MSWin32: a backslash between names');
}
bad("MAKE a\nNEED ok\nMAKE Makefile\n", qr/line 3: `Makefile' is a reserved/,
	'reserved, with its line');
bad("MAKE a\nMAKE a\n", qr/already made/, 'duplicate goal');
bad("MAKE Makefile\n", qr/reserved/, 'reserved goal');
bad("MAKE\n", qr/exactly one goal/, 'nameless goal');
bad("FROB x\n", qr/expected MAKE/, 'unknown keyword');
bad("# nothing\n", qr/no goal/, 'empty');

# Names are unescaped (by GenGenLib) before anything else looks at them.
# Parsing encodes each name for the file system without touching it;
# pin filesys:UTF-8 so the result does not depend on the host locale.
{
	local $RdKw::I18N::CodeSets::LOCALE =
		RdKw::I18N::CodeSets->locale->new(filesys => 'UTF-8');
	@g = parse("MAKE all\n\tNEED \${A}/x\${U+002E}html\n\tWANT r\${U+00E9}sum\${U+00E9}.html\n");
	is_deeply(files($g[0]->{need}), ['x.html'], 'escapes: ${U+...} and ${A}/');
	is_deeply(files($g[0]->{want}), ["r\x{e9}sum\x{e9}.html"], '... to what is not ASCII');
}
