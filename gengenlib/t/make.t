#!perl
#
# t/make.t - make file serialization

use utf8;
use 5.006;
use strict;
use warnings;
use Test::More tests => 17 + 16 + 16 + 14 + 3;
use FindBin;
use lib "$FindBin::Bin/lib";
use TestConsole;

use File::Temp qw( tempdir );

use RdKw::WwW::GenGenLib qw(
	read_make write_make write_file fancify_vars dullify_vars
	escape_vars unescape_vars
);

my $dir = tempdir(CLEANUP => 1);

# --- write_make / read_make / write_file
{
	my $f = "$dir/x.mk";
	# (a file of that name is someone else's)
	open my $other, '>', "$dir/tmp-x.mk" or die $!;
	print $other "mine\n";
	close $other or die $!;
	cmp_ok(write_make($f, { b => 'site', aa => 'a b', c => 'é' }, prog => 'test'),
		'==', 2, 'write_make creates');
	is_deeply({ read_make($f) }, { b => 'site', aa => 'a b', c => 'é' },
		'read_make reads it back');
	like(do { open my $fh, '<', $f; local $/; <$fh>; }, qr/^b=\tsite\nc=.*\naa=/m,
		'short keys first');

	# Preserve the mtime of an unchanged file.
	utime 1000000000, 1000000000, $f;
	cmp_ok(write_make($f, { b => 'site', aa => 'a b', c => 'é' }, prog => 'test'),
		'==', 0, 'unchanged');
	is((stat $f)[9], 1000000000, 'mtime kept');
	cmp_ok(write_make($f, { b => 'docs' }, prog => 'test'),
		'==', 1, 'changed');
	opendir my $dh, $dir or die $!;
	is_deeply([sort grep { !/\A\.\.?\z/ } readdir $dh], ['tmp-x.mk', 'x.mk'], 'no temporary left behind');
	is(do { open my $fh, '<', "$dir/tmp-x.mk"; local $/; <$fh>; }, "mine\n", '... and tmp-x.mk is as it was');
	is((stat $f)[2] & 07777, 0666 & ~umask, '... and the mode is masked by umask');
	ok(!eval { write_make($f, { 'a=b' => 1 }, prog => 'test'); 1; }, 'bad name refused');
}

# --- values escape characters that cannot appear literally
{
	my $f = "$dir/esc.mk";
	my %v = (
		plain  => 'site/blog',
		inner  => 'my dir/sub dir',          # one space between others is a space
		lead   => ' x',
		trail  => 'x ',
		run    => 'a  b',                   # ... two are not
		nl     => "a\nb",
		tab    => "a\tb",
		cr     => "a\rb",
		nbsp   => "a\x{A0}b",
		ideo   => "a\x{3000}b",
		bidi   => "a\x{202E}b",
		zwj    => "a\x{200D}b",
		ls     => "a\x{2028}b",
		kana   => 'ディレクトリ é',          # not white space: as it is
		dollar => 'a$b ${x} $',
		lit    => 'a${U+20}b ${$}',         # literal text resembling an escape
		empty  => '',
	);
	cmp_ok(write_make($f, \%v, prog => 'test'), '==', 2, 'write_make: any value');
	is_deeply({ read_make($f) }, \%v, 'read_make: all of them back');
	my $text = do { open my $fh, '<:encoding(UTF-8)', $f or die; local $/; <$fh>; };
	my %line = $text =~ /^(\w+)=\t(.*)$/mg;
	is($line{inner}, 'my dir/sub dir', 'one space is a space');
	is($line{lead} . '|' . $line{trail}, '${U+0020}x|x${U+0020}', 'spaces at the ends are not');
	is($line{run}, 'a${U+0020}${U+0020}b', 'neither are two in a row');
	is($line{nl}, 'a${U+000A}b', 'a newline is a character');
	is($line{nbsp}, 'a${U+00A0}b', 'a no-break space too');
	is($line{bidi}, 'a${U+202E}b', 'bidi override too');
	is($line{kana}, 'ディレクトリ é', 'letters of any script are letters');
	is($line{dollar}, 'a$b ${$}{x} $', 'a $ is a $, but for one before a {');
	is($line{lit}, 'a${$}{U+20}b ${$}{$}', 'escape-like literal text is preserved');
	is($text =~ tr/\n//, keys %v, 'a line for each, and no more');

	cmp_ok(write_make($f, \%v, prog => 'test'), '==', 0, 'the same values, the same file');

	# written by hand: any case, any width
	open my $fh, '>:encoding(UTF-8)', $f or die;
	print $fh "a=\tx\${u+20}y\${U+00000041}\${\$}\n";
	close $fh;
	is_deeply({ read_make($f) }, { a => 'x yA$' }, 'read_make: u+, and leading zeros');

	open $fh, '>:encoding(UTF-8)', $f or die;
	print $fh "a=\tx\nb\n";
	close $fh;
	ok(!eval { read_make($f); 1; }, 'read_make: no `=');
	like($@, qr/ line 2: missing/, '... and its line');

	open $fh, '>:encoding(UTF-8)', $f or die;
	print $fh "a=\tx\${U+110000}\n";
	close $fh;
	ok(!eval { read_make($f); 1; }, 'read_make: no such code point');
	like($@, qr/\$\{U\+110000\}.: bad rune\n\z/, '... identifies the invalid input');
	ok(!eval { read_make("$dir/nonesuch.mk", prog => 'configure'); 1; }, 'read_make: no file');
}
is(escape_vars(undef), undef, 'escape_vars: undef is undef');
is(unescape_vars('a${U+0020}b${$}{x}'), 'a b${x}', 'unescape_vars');
ok(!eval { unescape_vars('${U+FFFFFFFF}'); 1; }, 'unescape_vars: no such code point');
like($@, qr/\Aunescape_vars: .\$\{U\+FFFFFFFF\}.: bad rune\n\z/, '... identifies the invalid input');

# Two tests: the code dies, and the error matches `re'.
sub dies
{
	my ($code, $re, $name) = @_;
	is(eval { $code->(); 1; }, undef, "$name: dies");
	like($@, $re, "$name: reports the reason");
}

# --- names: parts joined by `/' in memory, and by `.' in a make file
{
	my $f = "$dir/names.mk";
	my %H = ( a => 1, 'www/title' => 'T', 'www/base_url' => '/',
		'www/sub/x' => 'x', site_url => 'u' );
	write_make($f, \%H);
	open my $fh, '<:raw', $f or die $!;
	is(do { local $/; <$fh>; },
		"a=\t1\nwww.sub.x=\tx\nwww.title=\tT\nwww.base_url=\t/\nsite_url=\tu\n",
		'write_make: dots, sorted part by part, a name before those under it');
	close $fh;
	is_deeply(+{ read_make($f) }, \%H, 'read_make: slashes, as written');
	foreach my $name ('a.b', 'a//b', '.TARGET', 'a-b') {
		dies(sub { write_make($f, { $name => 1 }); }, qr/\Awrite_make: bad name: /,
			"write_make: $name");
	}
	foreach my $line ("a/b=\t1\n", ".UNDEF=\t1\n") {
		write_file($f, "# ok\n$line");
		chomp (my $name = $line);
		dies(sub { read_make($f); }, qr/ line 2: bad name: /,
			"read_make: a name of the line `$name'");
	}
	write_make($f, { '' => 1, www => 0 });
	open $fh, '<:raw', $f or die $!;
	is(do { local $/; <$fh>; }, ".=\t1\nwww=\t0\n",
		'write_make: the empty name is ., and first');
	close $fh;
	is_deeply(+{ read_make($f) }, { '' => 1, www => 0 }, 'read_make: . is the empty name');
}

# --- fancify_vars and dullify_vars
{
	my %flat = ( a => 1, 'www/title' => 'T', 'www/url' => undef );
	my $tree = { a => 1, www => { title => 'T', url => undef } };
	is_deeply(fancify_vars(%flat), $tree, 'fancify_vars: a hash for each part');
	is_deeply([ dullify_vars($tree) ], [ a => 1, 'www/url' => undef, 'www/title' => 'T' ],
		'dullify_vars: the names and values, sorted as write_make sorts them');
	is_deeply(+{ dullify_vars(fancify_vars(%flat)) }, \%flat, 'dullify_vars: the reverse');
	is_deeply([ dullify_vars({ a => {} }) ], [], 'dullify_vars: an empty hash is gone');
	dies(sub { fancify_vars(www => 'x', 'www/title' => 'T'); },
		qr/\Afancify_vars: .www. should not have a value, because .www\/title. is under it\n\z/,
		'fancify_vars: a name with a value and a name under it');
	dies(sub { fancify_vars('a-b' => 1, { prog => 'p' }); }, qr/\Ap: bad name: /,
		'fancify_vars: a bad name, with a chosen prefix');
	dies(sub { dullify_vars({ a => [ 1 ] }); },
		qr/\Adullify_vars: .a. should be a string, undef, or a hash reference\n\z/,
		'dullify_vars: an array');
	dies(sub { dullify_vars('x', prog => 'p'); },
		qr/\Ap: tree should be a hash reference\n\z/, 'dullify_vars: not a hash');
	dies(sub { dullify_vars({ www => { 'a.b' => 1 } }); },
		qr/\Adullify_vars: bad name: .www\/a\.b.\n\z/, 'dullify_vars: a bad part');
}

# --- flat options: prefixes, forwarding, and byte output
{
	my $f = "$dir/raw";
	cmp_ok(write_file($f, "\xFF", raw => 1, prog => 'raw-test'), '==', 2,
		'write_file: flat raw and prog options');
	open my $fh, '<:raw', $f or die $!;
	is(do { local $/; <$fh>; }, "\xFF", 'write_file: bytes unchanged');
	close $fh;
	ok(!eval { read_make("$dir/missing.mk", prog => 'read-test'); 1; }
		&& $@ =~ /^read-test:/, 'read_make: chosen prefix');
}
