#!perl
#
# t/unicode.t - names that are not ASCII, from
# the command line to make, and what we complain
# about them when the locale cannot encode them
#
# Skipped on ASCII-only systems (e.g. C locale).

use utf8;
use 5.008;
use strict;
use warnings;
use Test::More;
use FindBin;
use lib "$FindBin::Bin/lib";
use E2E qw( capture );
use TestPaths qw( script_path perl5lib fs_surprise );

use Encode ();
use Encode::Locale ();
use File::Spec;
use File::Temp qw( tempdir );
use RdKw::WwW::GenGenLib qw( read_deps read_make subs_dep );

eval { require File::ShareDir; 1; }
	or plan skip_all => 'File::ShareDir required, as by siteconf';
sub encode_strict
{
	my ($enc, $s) = @_;
	Encode::encode($enc => $s, Encode::FB_CROAK() | Encode::LEAVE_SRC());
}
sub fs { encode_strict(locale_fs => $_[0]); }
sub unfs
{
	my $s = eval { Encode::decode(locale_fs => $_[0],
		Encode::FB_CROAK() | Encode::LEAVE_SRC()) };
	defined $s or plan skip_all => "locale_fs ($Encode::Locale::ENCODING_LOCALE_FS)"
		. " cannot read `$_[0]'";
	$s;
}

my $script = unfs(script_path());
my $tmp = tempdir(CLEANUP => 1);
my $utmp = unfs($tmp);
my $P = "$utmp/プロジェクト";
my $Bdir = "$utmp/外/ビルド";

# What we name things, and what we tell our children (all of it); if
# the locale encoding cannot represent them, there is nothing for us to test.
my @files = ( $P, $Bdir, 'résumé.html', 'ないもの.html', "no\x{a0}break.html" );
my @args = ( $script, "-DB=$Bdir", $Bdir, 'html/résumé.html', 'résumé.out.html',
	"render:no\x{a0}render" );
for (@files) {
	eval { encode_strict(locale_fs => $_); 1; }
		or plan skip_all => "locale_fs ($Encode::Locale::ENCODING_LOCALE_FS)"
			. " cannot encode our file names";
}
for (@args) {
	eval { encode_strict(locale => $_); 1; }
		or plan skip_all => "the locale ($Encode::Locale::ENCODING_LOCALE)"
			. " cannot encode our arguments";
}
plan tests => 47;

local $ENV{PERL5LIB} = perl5lib();

# Run perl on @cmd in `dir' (a name, in characters), with %env;
# Returns (exit status, raw output bytes).
sub run
{
	my ($dir, $env, @cmd) = @_;
	my @argv = map { encode_strict(locale => $_) } @cmd;
	my $out = capture({ dir => fs($dir), env => $env, stderr => 1 }, $^X, @argv);
	($? >> 8, $out);
}
sub spew
{
	my ($name, $text) = @_;
	open my $fh, '>:encoding(UTF-8)', fs($name) or die "$name: $!";
	print $fh $text;
	close $fh or die;
}
sub slurp
{
	open my $fh, '<:encoding(UTF-8)', fs($_[0]) or return '';
	local $/; <$fh>;
}
# Bytes, from a path in bytes.  The build file is encoded with the
# file system encoding, and so are the files make makes.
sub slurp_raw
{
	open my $fh, '<:raw', $_[0] or return '';
	local $/; <$fh>;
}
sub spew_raw
{
	my ($path, $text) = @_;
	open my $fh, '>:encoding(UTF-8)', $path or die "$path: $!";
	print $fh $text;
	close $fh or die;
}
sub slurp_fs { unfs(slurp_raw(fs($_[0]))); }

# --- a project in a directory with non-ASCII characters in its path, built somewhere else
# that is not either: what configure finds (A) and what it is told (B)
# go into MY/config.mk as they are, once.
mkdir fs($_) or die "$_: $!" for $P, "$P/html", "$utmp/外", $Bdir;
spew("$P/html/résumé.html", "# HAVE: \${A}/\${a}/résumé.html\nrésumé\n");
spew("$P/html/no\x{a0}break.html", "# NEED: \${A}/\${a}/résumé.html\n");
# (a no-break space is not white space: not to make, nor to us)
spew("$P/Makefile.in", "résumé.html no\x{a0}break.html:\n\t"
	. 'cd ${A:Q} && cp ${a:Q}/${<:Q} ${B:Q}/${b:Q}/${@:Q}' . "\n");
spew("$P/MANIFEST", "MAKE all\n\tNEED résumé.html\n\tNEED no\x{a0}break.html\n");

my ($status, $out) = run($P, {}, $script, 'init', '-q');
is($status, 0, 'init') or diag $out;
($status, $out) = run($P, {}, 'configure', '-q', "-DB=$Bdir");
is($status, 0, 'configure, told a B of any name') or diag $out;
my $mk = slurp("$Bdir/MY/config.mk");
like($mk, qr/^B=\t\Q$Bdir\E$/m, 'B, as it was told');
like($mk, qr/^A=\t\.\.\/\.\.\/プロジェクト$/m, 'A, as it was found');

($status, $out) = run($P, {}, $script, '-g', '-q', '-B', $Bdir);
is($status, 0, 'siteconf -g') or diag $out;
like(slurp_fs("$Bdir/Makefile"), qr/^site\/résumé\.html: /m, 'the Makefile names it (as the file system does)');
like(slurp_fs("$Bdir/Makefile"), qr/^site\/no\x{a0}break\.html: [^ ]*html\/no\x{a0}break\.html [^ ]*html\/résumé\.html /m,
	'... and a no-break space is part of a name, in headers too');
ok(-f fs("$Bdir/MY/MANIFEST"), '... and its manifest');

SKIP: {
	my $make = $ENV{MAKE} || 'make';
	my $null = File::Spec->devnull;
	system("printf 'all:\\n' | $make -f - >$null 2>&1") == 0
		or skip 'no make', 2;
	($status, $out) = run($Bdir, {}, '-e', 'exec @ARGV', $make, '-s');
	is(slurp("$Bdir/site/résumé.html"), "# HAVE: \${A}/\${a}/résumé.html\nrésumé\n",
		'make makes it') or diag $out;
	ok(-f fs("$Bdir/site/no\x{a0}break.html"), '... all of it');
}

# Exercise a relative B even where Latin-1 file names are unavailable.
mkdir fs("$P/build-rel") or die $!;
($status, $out) = run($P, {}, 'configure', '-q', '-DB=build-rel');
is($status, 0, 'configure with relative B') or diag $out;
($status, $out) = run($P, {}, $script, '-g', '-q', '-B', 'build-rel');
is($status, 0, 'generate with relative B') or diag $out;
SKIP: {
	my $make = $ENV{MAKE} || 'make';
	my $null = File::Spec->devnull;
	system("printf 'all:\\n' | $make -f - >$null 2>&1") == 0
		or skip 'no make', 1;
	($status, $out) = run("$P/build-rel", {}, '-e', 'exec @ARGV', $make, '-s');
	is(slurp("$P/build-rel/site/résumé.html"), "# HAVE: \${A}/\${a}/résumé.html\nrésumé\n",
		'make copies to relative B') or diag $out;
}

# --- the build file encodes names using the file system encoding, so make
# finds them.  Here the file system encoding is ISO-8859-1.  A name
# the file system encoding cannot represent is an error.
SKIP: {
	my $L = "$utmp/latin1";
	mkdir fs($L) or die "$L: $!";
	my $name = "r\xe9sum\xe9.html";  # bytes, for résumé.html in ISO-8859-1
	my $why = fs_surprise($name, fs($L));
	skip "file system: $why", 9 if defined $why;
	my %L1 = ( SITECONF_CODESETS => 'filesys:ISO-8859-1' );
	mkdir fs("$L/html") or die $!;
	spew_raw(fs("$L/html/") . $name, "# HAVE: \${A}/\${a}/résumé.html\nrésumé\n");
	spew("$L/Makefile.in", "résumé.html:\n\t"
		. 'cd ${A:Q} && cp ${a:Q}/${<:Q} ${B:Q}/${b:Q}/${@:Q}' . "\n");
	spew("$L/MANIFEST", "MAKE all\n\tNEED résumé.html\n");
	run($L, {}, $script, 'init', '-q');
	mkdir fs("$L/build") or die $!;
	run($L, {}, 'configure', '-q', '-DB=build');
	($status, $out) = run($L, {%L1}, $script, '-g', '-q', '-B', 'build');
	is($status, 0, 'siteconf -g, filesys:ISO-8859-1') or diag $out;
	my $text = slurp_raw(fs("$L/build/Makefile"));
	like($text, qr/^site\/r\xe9sum\xe9\.html: [^ ]*html\/r\xe9sum\xe9\.html /m,
		'the Makefile uses the file system encoding');
	unlike($text, qr/r\xc3\xa9sum/, '... and not as UTF-8');
	# A rule is passed to make using the argument encoding, which may
	# differ from the file system encoding.
	my $arg = encode_strict(locale => 'é-all');
	($status, $out) = run($L, {%L1}, $script, '-g', '-q', '-B', 'build', '-Sclean=é-&,é');
	is($status, 0, 'siteconf -g -Sclean=é-&,é, filesys:ISO-8859-1') or diag $out;
	$text = slurp_raw(fs("$L/build/Makefile"));
	like($text, qr/^\Q$arg\E:\n\trm -f -- 'site\/r\xe9sum\xe9\.html'$/m,
		'a cleaning rule is encoded as an argument, and the file as the file system');
	like($text, qr/^\.PHONY: all \Q$arg\E \Q@{[ encode_strict(locale => 'é') ]}\E$/m,
		'... and so is .PHONY');
	($status, $out) = run($L, { SITECONF_CODESETS => 'filesys:ascii' }, $script, '-g', '-q', '-B', 'build');
	isnt($status, 0, 'a name the file system encoding cannot represent is an error');
	like($out, qr/^E: cannot encode file name "[^"]*r\\x\{e9\}sum\\x\{e9\}\.html" in US-ASCII/m, '... and reports the error');
	SKIP: {
		my $make = $ENV{MAKE} || 'make';
		my $null = File::Spec->devnull;
		system("printf 'all:\\n' | $make -f - >$null 2>&1") == 0
			or skip 'no make', 1;
		($status, $out) = run("$L/build", {}, '-e', 'exec @ARGV', $make, '-s');
		is(Encode::decode('UTF-8', slurp_raw(fs("$L/build/site/") . $name), Encode::FB_CROAK()), "# HAVE: \${A}/\${a}/résumé.html\nrésumé\n",
			'make makes it, under that name') or diag $out;
	}
}

# --- render: arguments use the locale encoding; paths use the file system encoding
SKIP: {
	for my $m (qw( Template RdKw::WwW::GenLib )) {
		eval "require $m; 1" or skip "$m is not installed", 2;
	}
	($status, $out) = run($P, {}, $script, 'init', '-q', '-P', 'web', '-o', '/dev/null');
	is($status, 0, 'init -P web') or diag $out;
	# The web renderer needs a site_url.
	run($P, {}, 'configure', '-q', "-DB=$Bdir",
		'-Owww.site_url=https://example.test/', '-Owww.base_url=/');
	($status, $out) = run($P, {}, 'render', '-B', $Bdir, '--',
		'html/résumé.html', 'résumé.out.html');
	like(slurp("$P/résumé.out.html"), qr/^résumé$/m, 'render renders it') or diag $out;
}

# The included template alone requests the URL options.
SKIP: {
	for my $m (qw( Template RdKw::WwW::GenLib )) {
		eval "require $m; 1;" or skip "$m is not installed", 1;
	}
	my $dir = "$utmp/permalink";
	mkdir fs($_) or die "$_: $!" for $dir, "$dir/html", "$dir/tem";
	spew("$dir/html/index.html", <<\PAGE);
[%# HAVE: ${a}/index.html :-%]
[%# NEED: ${A}/tem/permalink.html :-%]
[% INCLUDE "tem/permalink.html" %]
PAGE
	spew("$dir/tem/permalink.html", <<\LINK);
[%# HAVE: ${A}/tem/permalink.html :-%]
[%# JUST-NEED: ${B}/MY/opt/www/site_url :-%]
[%# JUST-NEED: ${B}/MY/opt/www/base_url :-%]
<link rel="canonical" href="[% locate('//' _ page) %]">
LINK
	($status, $out) = run($dir, {}, $script, 'init', '-q', '-P', 'web',
		'-Owww@', '-Owww.site_url=https://example.test', '-Owww.base_url=/sub/');
	die $out if $status;
	($status, $out) = run($dir, {}, 'configure', '-q');
	die $out if $status;
	my $render = slurp("$dir/render");
	$render =~ s/^my \@opts = \((my \(\$site_url, \$base_url\) = qw\( .* \))\);$/my \@opts = (); $1;/m
		or die "Cannot clear the renderer's default options";
	spew("$dir/render", $render);
	($status, $out) = run($dir, {}, 'render', '-B', '.', '-v', 'page=index.html',
		'html/index.html', 'out.html');
	local $TODO = 'render only reads the top-level header';
	like(slurp("$dir/out.html"), qr{^<link rel="canonical" href="https://example\.test/sub/index\.html">$}m,
		'locate loads both URL options from an included template via JUST-NEED') or diag $out;
}

SKIP: {
	my $dir = "$utmp/urls";
	mkdir fs($dir) or die "$dir: $!";
	foreach my $name (qw( 万维网 站址 基址 )) {
		eval { encode_strict(locale => $name); fs($name); 1; }
			or skip 'the argument or file system encoding cannot represent the URL option names', 1;
		my $why = fs_surprise(fs($name), fs($dir));
		skip "file system: $why", 1 if defined $why;
	}
	($status, $out) = run($dir, {}, $script, 'init', '-q', '-P', 'web',
		'-Sopt.site_url=万维网.站址', '-Sopt.base_url=万维网.基址',
		'-O万维网.站址@=https://xn--fsqu00a.test',
		'-O万维网.基址@=/~%F0%9F%8F%83%F0%9F%90%AE');
	die $out if $status;
	my %I = read_deps("$dir/render");
	my $prefix = '${B}/MY/opt/${U+4E07}${U+7EF4}${U+7F51}/';
	local $TODO = 'init writes the URL option names literally';
	is_deeply($I{'JUST-NEED'}, [
		$prefix . '${U+7AD9}${U+5740}',
		$prefix . '${U+57FA}${U+5740}',
	], 'the render header escapes both URL option file names in ASCII');
}

# --- path is a URI path (UTF-8 escapes), and file is the file name
# (characters); locate compares URI paths
SKIP: {
	for my $m (qw( Template RdKw::WwW::GenLib )) {
		eval "require $m; 1" or skip "$m is not installed", 2;
	}
	($status, $out) = run($P, {}, $script, 'init', '-q', '-P', 'web',
		'-o', 'configure:/dev/null', '-o', 'render:render-uri');
	is($status, 0, 'init -P web') or diag $out;
	mkdir fs("$P/html/文書") or die "文書: $!";
	spew("$P/html/文書/résumé.html", "[%# HAVE: \${a}/文書/résumé.html : -%]\n"
		. "[% path %]|[% file %]|[% locate(path('文書/ないもの.html')) %]"
		. "|[% locate('./r%c3%a9sum%c3%a9.html') %]|[% file(path) %]\n");
	($status, $out) = run($P, {}, 'render-uri', '-B', $Bdir, '--',
		'html/文書/résumé.html', 'résumé.uri.html');
	is(slurp("$P/résumé.uri.html"),
		"%E6%96%87%E6%9B%B8/r%C3%A9sum%C3%A9.html|文書/résumé.html"
		. "|%E3%81%AA%E3%81%84%E3%82%82%E3%81%AE.html"
		. "||文書/résumé.html\n",
		'path, file, locate, path(FILE) and file(PATH)') or diag $out;
}

# --- a render path containing a no-break space, which is no white space to
# init, nor to read_deps: it is one name, and the one it HAVEs (though
# the HAVE declaration escapes it by code point)
{
	($status, $out) = run($P, {}, $script, 'init', '-q', '-P', 'web',
		'-o', 'configure:/dev/null', '-o', "render:no\x{a0}r\x{e9}nder");
	is($status, 0, 'init: a render name with a no-break space') or diag $out;
	my %I = eval { read_deps("$P/no\x{a0}r\x{e9}nder") };
	is($I{HAVE}, "no\${U+00A0}r\x{e9}nder", '... HAVEs just that, the space by code point') or diag $@;
	is(subs_dep(undef, $I{HAVE}), "no\x{a0}r\x{e9}nder", '... which is the name');
}

# --- where the locale encoding cannot represent it: \x{...}, and the arguments it
# cannot read are not guessed at

# LC_ALL=C is ASCII where the C library defines it as ASCII (it does not on Android,
# whose nl_langinfo(CODESET) is UTF-8 whatever the locale), and where it
# does not, report that limitation; no more than that, for what we test here
# is what we do about a locale that cannot, not how it came to be.
sub c_locale_is_ascii
{
	my $codeset = capture({ env => { LC_ALL => 'C' }, stderr => 1 },
		$^X, '-MPOSIX=setlocale,LC_ALL', '-MI18N::Langinfo=langinfo,CODESET',
		'-e', 'setlocale(LC_ALL, q()); print langinfo(CODESET)');
	return 0 if $? or !defined $codeset or $codeset eq '';
	(Encode::resolve_alias($codeset) || '') eq 'ascii';
}
my %ASCII = c_locale_is_ascii() ? (LC_ALL => 'C') : (SITECONF_CODESETS => '0');
my $C = "$utmp/c";
mkdir fs($C) or die $!;
spew("$C/Makefile.in", "ないもの.html:\n");
spew("$C/MANIFEST", "MAKE all\n\tNEED ないもの.html\n");
run($C, {}, $script, 'init', '-q');
mkdir fs("$C/build") or die $!;
run($C, {}, 'configure', '-q', '-DB=build', '-Da=.');
($status, $out) = run($C, {%ASCII}, $script, '-g', '-B', 'build');
isnt($status, 0, 'a missing source is still missing');
like($out, qr/\\x\{306a\}\\x\{3044\}\\x\{3082\}\\x\{306e\}\.html/,
	'... and reports the error as \\x{...} where the locale encoding cannot represent it');
unlike($out, qr/[^\x00-\x7f]/, '... in nothing but ASCII');

# The argument is bytes, as a UTF-8 locale would encode `-Sa=é'.
($status, $out) = run($C, {%ASCII}, $script, 'init', '-o', '/dev/null',
	Encode::decode('ISO-8859-1', Encode::encode('UTF-8', '-Sa=é')));
like($out, qr/: cannot decode argv 4: /, 'unreadable arguments are an error');

# --- SITECONF_CODESETS, and -C, override the locale encodings
($status, $out) = run($C, { SITECONF_CODESETS => 'console:ascii' }, $script, '-g', '-B', 'build');
like($out, qr/\\x\{306a\}\\x\{3044\}\\x\{3082\}\\x\{306e\}\.html/,
	'SITECONF_CODESETS=console:ascii: \\x{...}');
($status, $out) = run($C, { SITECONF_CODESETS => 'nope' }, $script, '-V');
like($out, qr/SITECONF_CODESETS: unknown category or encoding "nope"/, '... which is checked');
($status, $out) = run($C, { LC_ALL => 'C' }, $script, '-C', 'argv:UTF-8', 'init', '-o', '/dev/null',
	Encode::decode('ISO-8859-1', Encode::encode('UTF-8', '-Sa=é')));
is($status, 0, 'siteconf -C argv:UTF-8: reads them') or diag $out;
($status, $out) = run($C, { SITECONF_CODESETS => 'argv:ascii' }, $script, 'init', '-o', '/dev/null', '-Sa=é');
like($out, qr/: cannot decode argv 4: /, 'SITECONF_CODESETS=argv:ascii: cannot read them');
($status, $out) = run($C, { SITECONF_CODESETS => 'argv:ascii' }, $script, '-C1', 'init', '-o', '/dev/null', '-Sa=é');
is($status, 0, '... but -C1 overrides it') or diag $out;
($status, $out) = run($C, {}, $script, '-C0', '-C', 'nope', '-V');
like($out, qr/\Asiteconf: -C \(argv 3\): unknown category or encoding "nope"/, '-C is checked too');
($status, $out) = run($C, {}, $script, '-V', '-C1');
like($out, qr/\Asiteconf: too late to -C now\./, '-C after anything else: too late');
($status, $out) = run($C, {}, $script, '-VC1');
like($out, qr/\Asiteconf: too late to -C now\./, '... even glued to it');
($status, $out) = run($C, { LC_ALL => 'C' }, 'configure', '-q', '-C', 'argv:UTF-8');
like($out, qr/\Aconfigure: too late to -C now\./, 'configure: too late, too');
mkdir fs("$C/build") or die $! unless -d fs("$C/build");
($status, $out) = run($C, {%ASCII}, 'configure', '-q', '-DB=build', '-Dx=é');
like($out, qr/: cannot decode argv 3: /, 'configure: unreadable arguments are an error');
($status, $out) = run($C, { LC_ALL => 'C' }, 'configure', '-C', 'argv:UTF-8', '-q', '-DB=build', '-Dx=é');
is($status, 0, 'configure -C argv:UTF-8: reads them') or diag $out;
is({ read_make("$C/build/MY/config.mk") }->{x}, 'é', '... preserves the configured value');
