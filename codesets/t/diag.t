#!perl
#
# t/diag.t - diag_mode, diag_name, diag

use utf8;
use 5.008;
use strict;
use warnings;
use Test::More tests => 52;
use FindBin;
use lib "$FindBin::Bin/lib";
use TestConsole;

use Encode ();
use RdKw::I18N::CodeSets;
my $CS = 'RdKw::I18N::CodeSets';

# --- diag_mode
{
	is($CS->new(stderr => 'UTF-8')->diag_mode, 'unicode', 'diag_mode: unicode by default');
	my $cs = $CS->new(stderr => 'US-ASCII');
	is($cs->diag_mode, 'ascii', '... ascii if stderr is');
	$cs->stderr('UTF-8');
	is($cs->diag_mode, 'unicode', '... as stderr is now');
	is($CS->new(stderr => 'ascii', diag => 'unicode')->diag_mode, 'unicode',
		'... unless set');
	is($CS->new(stderr => 'UTF-8', diag => 'ascii')->diag_mode, 'ascii', '... either way');
	ok(!eval { $CS->new(diag => 'UTF-8'); 1; }, 'diag_mode: unicode or ascii');
	like($@, qr/\Aunknown diag mode "UTF-8"/, '... reports the error');
}

# Both set stderr, so the tests below do not depend on the locale.
my $u = $CS->new(stderr => 'UTF-8', diag => 'unicode');
my $a = $CS->new(stderr => 'UTF-8', diag => 'ascii');

# --- diag_name
is($u->diag_name('a.png'), "`a.png'", 'diag_name: printable ASCII');
is($a->diag_name('a b.png'), "`a b.png'", '... with a space');
is($a->diag_name("it's.png"), q{"it's.png"}, 'diag_name: a quote is no printable ASCII');
is($u->diag_name("it's.png"), q{"it's.png"}, '... unicode, the same');
is($a->diag_name("`a'"), q{"`a'"}, '... nor a backquote');
is($u->diag_name("`a'"), q{"`a'"}, '... unicode, the same');
is($u->diag_name("炒饭's"), q{"炒饭's"}, '... with what is not ASCII');
is($u->diag_name("\x89PNG\r\n\x1a\n"), '"\x{89}PNG\r\n\x{1a}\n"', 'diag_name: unicode, controls');
is($a->diag_name("\x89PNG\r\n\x1a\n"), '"\x{89}PNG\r\n\x{1a}\n"', '... ascii, the same');
is($u->diag_name('炒饭.png'), '"炒饭.png"', 'diag_name: unicode, as it is');
is($a->diag_name('炒饭.png'), '"\x{7092}\x{996d}.png"', '... ascii, escaped');
is($u->diag_name("炒饭\x{a0}pic.png\r\n"), '"炒饭\x{a0}pic.png\r\n"',
	'diag_name: unicode, but for what would not show');
is($u->diag_name("\x{2028}\x{200b}\x{d800}\x{3000}"), '"\x{2028}\x{200b}\x{d800}\x{3000}"',
	'... separators, formats, surrogates');
is($u->diag_name("é \$x \@y \"\\"), '"é \$x \@y \"\\\\"', '... a Perl string all the same');
is($u->diag_name(undef), undef, 'diag_name: undef');

# --- diag
is($u->diag('%s: %q', "a" . chr(0xD800), chr(0xD800)), q{a\x{d800}: "\x{d800}"},
	'diag: a surrogate in %s and %q');
is($a->diag("cannot open file %q: %s\n", "炒饭", "No such file"),
	qq{cannot open file "\\x{7092}\\x{996d}": No such file\n}, 'diag: %q and %s');
is($u->diag('100%% %q', 'a'), "100% `a'", 'diag: %%');
is($a->diag('no %q', "a'b"), q{no "a'b"}, 'diag: %q of a quote');
is($u->diag('%q line %d, %x', 'a', 3, 255), "`a' line 3, ff", 'diag: %d and %x');
is($u->diag('[%-5q|%3s|%03d]', 'a', 'b', 7), "[`a'  |  b|007]", '... with flags and widths');
is($u->diag('%2$s %1$q', 'a', 'b'), "b `a'", 'diag: in another order (%1$q)');
is($a->diag('%1$q is %1$s', '炒'), '"\x{7092}" is 炒', '... the same argument twice');
is($u->diag('%2$s, then %s', 'a', 'b'), 'b, then a', '... and in order, as sprintf does');
for my $bad ('%n', '%v d', '%*d', '%c', '%5%', '%0$s', '%1$m', '%') {
	ok(!eval { $u->diag($bad, 1, 2); 1; }, "diag: no $bad");
}
ok(!eval { $u->diag('%q'); 1; }, 'diag: no missing argument');
ok(!eval { $u->diag('%2$s', 'a'); 1; }, '... not even by number');

# --- %m
{
	use Errno qw( ENOENT EACCES );
	# $! formatted by libc in the locale (which is English but where libc
	# translates it, as glibc does: try LC_ALL=zh_CN.UTF-8, and a locale
	# that is not UTF-8, LC_ALL=zh_CN.GB18030), as characters
	my $raw = do { use if $] >= 5.022, locale => ':messages'; local $! = ENOENT; "$!"; };
	my $enoent = RdKw::I18N::CodeSets::_strerror(ENOENT);
	# Test::More 0.80 (in Perl 5.8.9) has no note.
	my $out = Test::More->builder->output;
	print $out "# ENOENT: $enoent (Perl formatted it "
		. (Encode::is_utf8($raw) ? 'as characters' : 'in bytes') . ")\n";
	ok((Encode::is_utf8($enoent) || $enoent !~ /[^\x00-\x7f]/) && $enoent !~ /\x{fffd}/,
		'$! as characters (and none of them U+FFFD)');
	# Encode strictly, so that a substitution cannot
	# add characters that are not in libc's message.
	my $strict = Encode::FB_CROAK() | Encode::LEAVE_SRC();
	is(eval { Encode::encode('locale', $enoent, $strict) },
		Encode::is_utf8($raw) ? Encode::encode('locale', $raw, $strict) : $raw,
		'... which are the libc message, in the locale\'s code set') or diag $@;
	$! = ENOENT;
	is($u->diag('%q: %m', 'a'), "`a': $enoent", 'diag: %m, $! as it was');
	my $eacces = RdKw::I18N::CodeSets::_strerror(EACCES);
	$! = EACCES;
	is($u->diag('%m; %2$s %1$q, %m', 'a', 'b'), "$eacces; b `a', $eacces",
		'... any number of times, among the others');
	local $RdKw::I18N::CodeSets::LOCALE;
	$! = ENOENT;
	$CS->locale;
	is(0 + $!, ENOENT, 'locale: $! as it was, even when it makes one');
}

# --- characters stderr cannot encode
{
	my $l = $CS->new(stderr => 'latin1');
	is($l->diag_mode, 'unicode', 'latin1 stderr: unicode');
	is($l->diag_name("é炒饭"), '"é\x{7092}\x{996d}"', 'diag_name: escaped if stderr cannot');
	is($l->diag("%s: café 炒饭 %q\n", "炒", "é"),
		qq{\\x{7092}: café \\x{7092}\\x{996d} "é"\n}, 'diag: format and %s, escaped if stderr cannot');
	my $x = $CS->new(stderr => 'ascii');
	is($x->diag("无法打开文件 %q：%s", "nopeé", "x"),
		'\x{65e0}\x{6cd5}\x{6253}\x{5f00}\x{6587}\x{4ef6} "nope\x{e9}"\x{ff1a}x',
		'diag: ascii stderr');
	is($u->diag("无法打开文件 %q：%s", "炒饭", "é"), '无法打开文件 "炒饭"：é',
		'diag: UTF-8 stderr, as it is');
	is($a->diag("无法打开文件 %q", "炒饭"), '无法打开文件 "\x{7092}\x{996d}"',
		'diag: ascii mode is for names only');
}
