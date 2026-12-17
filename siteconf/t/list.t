#!perl
#
# t/list.t - siteconf -l: naming manifest

use utf8;
use strict;
use warnings;
use Test::More;
use FindBin;
use lib "$FindBin::Bin/lib";
use E2E qw( capture );
use TestPaths qw( script_path perl5lib );

use Encode ();
use File::Spec;
use File::Temp qw( tempdir );
use RdKw::WwW::GenGenLib qw( write_make );

my $script = script_path();
$ENV{PERL5LIB} = perl5lib();
plan tests => 52;

my $dir = tempdir(CLEANUP => 1);
sub put
{
	my ($name, $text) = @_;
	open my $fh, '>:encoding(UTF-8)', "$dir/$name" or die "$name: $!";
	print $fh $text;
	close $fh or die;
}

# list returns stdout, as bytes; stderr; and whether it went well.
sub list
{
	# Exercise list syntax with a known encoding, even in a C locale.
	# A later -C can override this for the encoding checks below.
	my $err;
	my $out = capture({ dir => $dir, stderr => \$err },
		$^X, $script, '-C', 'filesys:UTF-8', @_);
	($out, $err, $? == 0);
}

put('MANIFEST', <<'M');
MAKE all
	NEED index.html
	NEED r${U+00E9}sumé.html     # é, and é
	WANT extra/a${U+0020}b.html
	NEED index.html              # (once is enough)
MAKE small
	NEED index.html
	WANT x${U+003A}y
M

my $resume = Encode::encode('UTF-8' => 'résumé.html');
my ($out, $err, $ok) = list('-l', '-B', '/dev/null');
ok($ok, '-l') or diag $err;
is($out, "index.html\n${resume}\nextra/a b.html\n",
	'... NEEDs, then WANTs, of the default goal; unescaped, once each,'
	. ' and encoded with the file system encoding');
is($err, '', '... and no other diagnostics');
is((list('list', '-B', '/dev/null'))[0], $out, 'list: the same');
is((list('-l', '-B', '/dev/null', '-012'))[0], $out, '-012: the default');
is((list('-l', '-B', '/dev/null', '-F', 'MANIFEST'))[0], $out, '-F');

($out) = list('-l', '-B', '/dev/null', '-0');
($_ = $out) =~ s/\0/\n/g; is($_, (list('-l', '-B', '/dev/null'))[0], '-0: NUL instead');
like($out, qr/\0\z/, '... which ends each name, the last too');
($out) = list('-l0', '-B', '/dev/null');
like($out, qr/\A[^\0]+\0[^\0]+\0[^\0]+\0\z/, '-l0: bundled');
($out) = list('-l', '-B', '/dev/null', '-072');
like($out, qr/\Aindex\.html:[^:]+:extra\/a b\.html:\z/, '-072: a colon');

is((list('-l', '-B', '/dev/null', '-t', ':NEED'))[0] =~ tr/\n//, 2, '-t :NEED: what the default needs');
is((list('-l', '-B', '/dev/null', '-t', ':WANT'))[0], "extra/a b.html\n", '-t :WANT');
is((list('-l', '-B', '/dev/null', '-t', 'small'))[0], "index.html\nx:y\n", '-t goal: both');
is((list('-l', '-B', '/dev/null', '-t', 'small:WANT'))[0], "x:y\n", '-t goal:WANT');
is((list('-l', '-B', '/dev/null', '-t', 'small:'))[0], "index.html\nx:y\n", '-t goal: (nothing after)');
is((list('-l', '-B', '/dev/null', '-t', 'small:WANT', '-t', 'all:WANT', '-t', 'small'))[0],
	"x:y\nextra/a b.html\nindex.html\n", '-t, more than once: joined, once each');

sub bad
{
	my ($re, $what, @arg) = @_;
	my ($out, $err, $ok) = list(@arg);
	ok(!$ok && $out eq '', "$what: fails, and lists nothing");
	like($err, $re, "$what: reports the reason");
}
# (names are written as they come: those before the bad one are out already)
sub bad_late
{
	my ($re, $what, $sofar, @arg) = @_;
	my ($out, $err, $ok) = list(@arg);
	ok(!$ok && $out eq $sofar, "$what: fails, and lists no more");
	like($err, $re, "$what: reports the reason");
}
bad(qr/\Asiteconf: MANIFEST: missing goal `nope'$/, 'no such goal', '-l', '-B', '/dev/null', '-t', 'nope');
bad(qr/`-t all:need': expected NEED or WANT, not `need'/, 'no such type', '-l', '-B', '/dev/null', '-t', 'all:need');
bad(qr/-0400: not a valid ASCII octal rune/, 'too big a separator', '-l', '-B', '/dev/null', '-0400');
bad(qr/-0 is not permitted in mode -g \(make\)/, '-0 elsewhere', '-g', '-0');
bad(qr/-t is not permitted in mode -i \(init\)/, '-t elsewhere', '-i', '-t', 'all');
my $config = File::Spec->catfile('MY', 'config.mk');
bad(qr/\Asiteconf: You have not configured! \(no `\Q$config\E'\)/, '-B . is not configured', '-l', '-B', '.');
is((list('-l'))[0], (list('-l', '-B', '/dev/null'))[0], 'no -B, not configured: A=.');
bad(qr/\Asiteconf: cannot open file `nope': /, 'no manifest', '-l', '-B', '/dev/null', '-F', 'nope');
bad_late(qr/x:y' conflicts with record separator -072/, 'a name with the separator',
	'index.html:', '-l', '-B', '/dev/null', '-072', '-t', 'small');
bad_late(qr/\Asiteconf: MANIFEST: cannot encode file name "r\\x\{e9\}sum\\x\{e9\}\.html" in US-ASCII: /,
	'ASCII cannot encode résumé', "index.html\n", '-C', 'filesys:ascii', '-l', '-B', '/dev/null');
($out, $err, $ok) = list('-C', 'filesys:ISO-8859-1', '-l', '-B', '/dev/null');
ok($ok && $err eq '', 'Latin-1 can encode résumé') or diag $err;
is($out, Encode::encode('ISO-8859-1', "index.html\nrésumé.html\nextra/a b.html\n"),
	'... in the requested filesystem encoding');
put('BAD', "MAKE all\n\tNEED a\n\tNEED x\${U+D800}y\n");
bad_late(qr/\Asiteconf: BAD: cannot encode file name "x\\x\{d800\}y"/,
	'a name the file system encoding cannot represent (not even with \x{...})',
	"a\n", '-l', '-B', '/dev/null', '-F', 'BAD');

# -B: an INCLUDE is read from ${A}, with what config.mk defines
mkdir "$dir/$_" or die for qw( build part );
mkdir "$dir/build/MY" or die;
write_make("$dir/build/MY/config.mk", { A => '..', F => 'INC', p => 'part' }, prog => 'test');
put('INC', "MAKE all\n\tNEED a\nINCLUDE \${p}/one\n");
put('part/one', "\tNEED b\n");
($out, $err, $ok) = list('-l', '-B', 'build', '-F', 'INC');
ok($ok, '-B: INCLUDE with a definition') or diag $err;
is($out, "a\nb\n", '... goes on with the goal');
bad(qr/\Asiteconf: INC line 3: bad substitution: \$\{p\}$/, '-B /dev/null: nothing is defined', '-l', '-B', '/dev/null', '-F', 'INC');
{
	my $err;
	my $out = capture({ dir => "$dir/build", stderr => \$err },
		$^X, $script, '-C', 'filesys:UTF-8', '-l', '-F', 'INC');
	is($out, "a\nb\n", 'no -B: -B . reads MY/config.mk, and -F from ${A}')
		or diag $err;
	$out = capture({ dir => "$dir/build", stderr => \$err },
		$^X, $script, '-C', 'filesys:UTF-8', '-l');
	is($out, "a\nb\n", 'no -F: the configured F') or diag $err;
}

# -s: by segments: fewer first, then by code point (never by locale)
put('SORT', <<'M');
MAKE all
	NEED b/a.html
	NEED z.html
	NEED a/x.html
	NEED é.html
	NEED Z.html
	NEED a/b/c.html
	NEED a.html
	WANT a/é/x.html
	WANT a/z/x.html
M
($out, $err, $ok) = list('-l', '-B', '/dev/null', '-s', '-F', 'SORT');
ok($ok && $err eq '', '-s') or diag $err;
my @want = ('Z.html', 'a.html', 'z.html', 'é.html', 'a/x.html', 'b/a.html',
	'a/b/c.html', 'a/z/x.html', 'a/é/x.html');
is($out, join('', map { Encode::encode('UTF-8', "$_\n") } @want),
	'... fewer segments first, then the first segment that differs, by code point');
($out, $err, $ok) = list('-C', 'filesys:ISO-8859-1', '-l', '-B', '/dev/null', '-s', '-F', 'SORT');
is($out, join('', map { Encode::encode('ISO-8859-1', "$_\n") } @want), '... in any encoding');
{
	local $ENV{LC_ALL} = 'en_US.UTF-8';
	($out, $err, $ok) = list('-l', '-B', '/dev/null', '-s', '-F', 'SORT');
	is($out, join('', map { Encode::encode('UTF-8', "$_\n") } @want), '... and in any locale');
}
($out, $err, $ok) = list('-l', '-B', '/dev/null', '-F', 'SORT');
like($out, qr/\Ab\/a\.html\nz\.html\n/, 'without -s, the order of the manifest');
bad(qr/-s is not permitted in mode -g \(make\)/, '-s elsewhere', '-g', '-s');
