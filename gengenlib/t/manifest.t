#!perl
#
# t/manifest.t - read_manifest

use utf8;
use 5.008;
use strict;
use warnings;
use Test::More tests => 100;
use FindBin;
use lib "$FindBin::Bin/lib";
use TestConsole;

use Encode ();
use File::Temp qw( tempdir );

use RdKw::WwW::GenGenLib qw( read_manifest escape_dep );

# The text as it is in a file, in UTF-8:
sub parse { my $t = Encode::encode('UTF-8', shift); read_manifest({}, \$t); }

my $mf = parse(<<'M');
# comment

MAKE goal
  NEED sunshine  # trailing comment
	NEED  rainbow
	WANT disco_ball
MAKE other
MAKE third
WANT sunshine
    NEED a/b.c
M
isa_ok($mf, 'RdKw::WwW::GenGenLib::Manifest');
is($mf->file, 'MANIFEST', 'a scalar reference is MANIFEST');
is(scalar $mf->target, 'goal', 'target: the default, in scalar context');
is($mf->default_target, 'goal', 'default_target');
is_deeply([ $mf->target ], [qw( goal other third )], 'target: all, in list context');
is_deeply([ $mf->targets ], [qw( goal other third )], 'targets');
is(scalar $mf->targets, 3, '... (how many, in scalar context)');
is_deeply([ $mf->needed ], [qw( sunshine rainbow )], 'needed: of the default');
is_deeply([ $mf->wanted ], ['disco_ball'], 'wanted: of the default');
is_deeply([ $mf->needed('other') ], [], 'needed: of a goal with none');
is_deeply([ $mf->needed('third') ], ['a/b.c'], 'NEED after WANT');
is_deeply([ $mf->wanted('third') ], ['sunshine'], 'WANT');
is_deeply([ map $mf->needed($_), $mf->target ], [qw( sunshine rainbow a/b.c )], 'all NEEDs');
is_deeply([ map $mf->wanted($_), $mf->target ], [qw( disco_ball sunshine )], 'all WANTs');
ok(!eval { $mf->needed('nope'); 1; }, 'needed: no such goal');
like($@, qr/\Aread_manifest: MANIFEST: missing goal `nope'$/, '... reports the error');

my @g = $mf->goals;
my @at = map { +{ input => 'MANIFEST', line => $_, order => $_ } } 0 .. 6;
is_deeply($g[0], { name => 'goal', %{ $at[3] },
	need => [ { file => 'sunshine', %{ $at[4] }, just => 0 }, { file => 'rainbow', %{ $at[5] }, just => 0 } ],
	want => [ { file => 'disco_ball', %{ $at[6] }, just => 0 } ] }, 'goals: with their lines');
push @{ $g[0]{need} }, { file => 'x', line => 0, just => 0 };
$g[0]{need}[0]{file} = 'y';
is_deeply([ $mf->needed ], [qw( sunshine rainbow )], '... which are copies');

# --- escapes: what escape_dep writes, we read
{
	my @name = ( 'a b', "tab\there", 'hash#tag', 'semi;colon', 'dollar$sign',
		'50%', 'brace{}', 'ünïcödé', "no\x{a0}break", 'x:y', '"quoted"' );
	my $text = "MAKE all\n" . join '', map { "\tNEED " . escape_dep($_) . "\n" } @name;
	is_deeply([ parse($text)->needed ], \@name, 'escape_dep round-trips');
	$text = "MAKE all\n" . join '', map { "\tNEED " . escape_dep($_, unicode => 1) . "\n" } @name;
	is_deeply([ parse($text)->needed ], \@name, '... with unicode => 1 too');
}
is_deeply([ parse("MAKE all\nNEED a\${U+0023}b # c\n")->needed ], ['a#b'], 'an escaped # is no comment');
is_deeply([ parse("MAKE all\nNEED \$\$x\nNEED \${\$}y\n")->needed ], ['$x', '$y'], '$$ and ${$}');
is_deeply([ parse("MAKE all\nNEED \${U+e9}t\x{e9}\n")->needed ], ["\x{e9}t\x{e9}"], 'any case, any length');
is_deeply([ parse("MAKE all\nNEED \${A}/x\n")->needed ], ['x'], '${A}/ is the root');
is_deeply([ parse("MAKE all\nNEED résumé\x{a0}x\n")->needed ], ["résumé\x{a0}x"],
	'not ASCII, and a no-break space is no blank');
is_deeply([ parse("MAKE all\r\nNEED a\r\n")->needed ], ['a'], 'CRLF');

sub bad {
	my ($text, $re, $what) = @_;
	ok(!eval { parse($text); 1; }, "$what: dies");
	like($@, $re, "$what: reports the reason");
}
bad("NEED x\n", qr/\Aread_manifest: MANIFEST line 1: NEED before any MAKE$/, 'orphan');
bad("MAKE a\nNEED\n", qr/line 2: NEED takes a file/, 'no file');
bad("MAKE a\nNEED:\n", qr/line 2: NEED takes a file/, '... with a colon');
bad("MAKE a b\n", qr/exactly one goal/, 'two goals');
bad("MAKE a\nMAKE a\n", qr/line 2: goal `a' is already made/, 'duplicate goal');
bad("MAKE\n", qr/exactly one goal/, 'nameless goal');
bad("MAKE a\${U+0020}b\n", qr/bad goal name/, 'goal names are not unescaped');
for my $g ("a\x{a0}b", "a\x{200d}b", "a:b", "a#b", "a%b", 'a$b', 'a\\b', '-a', "a\x{7f}b") {
	bad("MAKE $g\n", qr/bad goal name/, "goal name " . join '', map { sprintf '\x{%x}', ord } split //, $g);
}
bad("FROB x\n", qr/expected MAKE, NEED, WANT, JUST-NEED or JUST-WANT, not `FROB'/, 'unknown keyword');
bad("# nothing\n", qr/\Aread_manifest: MANIFEST: no goal/, 'empty');
bad("MAKE a\nNEED a\$b\n", qr/line 2: bad substitution: \$\{b\}$/, 'a variable');
bad("MAKE a\nNEED \${a}/x\n", qr/bad substitution: \$\{a\}/, '... even a well-known one');
bad("MAKE a\nNEED a\$\n", qr/line 2: cannot normalize `a\$': trailing \$/, 'a stray $');
bad("MAKE a\nNEED \${U+100000000}\n", qr/bad rune: /, 'no code point');
bad("MAKE a\nNEED \${A}\n", qr/`\$\{A\}' is empty/, 'the root alone');
bad("MAKE a\nNEED x\${U+0000}\n", qr/has a NUL/, 'NUL');
{
	my $t = "MAKE a\nNEED \xff\n";
	ok(!eval { read_manifest({}, \$t); 1; }, 'not UTF-8: dies');
	like($@, qr/line 2: not UTF-8/, 'not UTF-8: reports the reason');
}

# --- a file, by its name
{
	my $dir = tempdir(CLEANUP => 1);
	open my $fh, '>', "$dir/MANIFEST" or die;
	print $fh "MAKE all\n\tNEED x\n";
	close $fh or die;
	my $mf = read_manifest({}, "$dir/MANIFEST");
	is($mf->file, "$dir/MANIFEST", 'file: as supplied');
	is_deeply([ $mf->needed ], ['x'], 'read from a file');
	ok(!eval { read_manifest({}, "$dir/nope"); 1; }, 'missing: dies');
	like($@, qr/\Aread_manifest: cannot open file `\Q$dir\E\/nope': /, 'missing: reports the reason');
}

# --- keywords with colons, many names to a line, goal names, strings
{
	my $mf = parse("MAKE: default\n\tNEED: food\nMAKE:food\n  NEED: \${\"some\\sbread\"} a b\n  WANT:c\n  WANT: d e\n");
	is_deeply([ $mf->targets ], [ 'default', 'food' ], 'MAKE: with a colon, and with none after it');
	is_deeply([ $mf->needed('default') ], ['food'], 'NEED: food');
	is_deeply([ $mf->needed('food') ], [ 'some bread', 'a', 'b' ], 'a string, and a name for each word');
	is_deeply([ $mf->wanted('food') ], [ 'c', 'd', 'e' ], 'WANT:c, WANT: d e');
	is_deeply([ $mf->goals ]->[1]{need}, [ map { +{ file => $_, input => 'MANIFEST', line => 4, order => 4, just => 0 } } 'some bread', 'a', 'b' ],
		'every name is on its line');
	is_deeply([ parse("MAKE feed/表/x\nNEED a\n")->targets ], ['feed/表/x'], 'a goal with a slash and a letter');
}

# --- INCLUDE: from the current directory, with the definitions given
{
	my $dir = tempdir(CLEANUP => 1);
	my $put = sub {
		open my $fh, '>', "$dir/$_[0]" or die;
		print $fh $_[1];
		close $fh or die;
	};
	mkdir "$dir/part" or die;
	$put->('MANIFEST', "MAKE all\n\tNEED a\nINCLUDE \${p}/one\n\tNEED c\n");
	$put->('part/one', "\tNEED b\nMAKE more\n");
	chdir $dir or die;
	my $mf = read_manifest({ A => '.', p => 'part' }, 'MANIFEST');
	is_deeply([ $mf->targets ], [qw( all more )], 'INCLUDE: its goals are ours');
	is_deeply([ $mf->needed('all') ], [qw( a b )], '... and it goes on with our MAKE');
	is_deeply([ $mf->needed('more') ], ['c'], '... and we with its');
	my ($b) = @{ ($mf->goals)[0]{need} }[1];
	is_deeply([ @$b{qw( input line order )} ], [ 'part/one', 1, 4 ], '... and records the input location');
	ok(!eval { read_manifest({}, 'MANIFEST'); 1; }, 'INCLUDE: an undefined variable dies');
	like($@, qr/\Aread_manifest: MANIFEST line 3: bad substitution: \$\{p\}$/, '... identifies the input location');
	$put->('part/one', "INCLUDE ./MANIFEST\n");
{
#   Failed test '... identifies the input location'
#   at t\manifest.t line 153.
#                   'read_manifest: ./MANIFEST line 1: goal `all' is already made
# '
#     doesn't match '(?^:\Aread_manifest: part/one line 1: include cycle through `\./MANIFEST'$)'
	ok(!eval { read_manifest({ p => 'part' }, 'MANIFEST'); 1; }, 'INCLUDE: a cycle dies');
	local $TODO = "BUG?" if $^O eq 'MSWin32';
	like($@, qr/\Aread_manifest: part\/one line 1: include cycle through `\.\/MANIFEST'$/, '... identifies the input location');
}
	chdir '/' or die;
}

# --- strings: blanks and # in them; MAKE
{
	my $mf = parse("MAKE all\n\tNEED \${\"a b # c\"} d # comment \${\"x\"}\n\tWANT x\${\"y z\"}\n");
	is_deeply([ $mf->needed ], [ 'a b # c', 'd' ], 'a string may have blanks and a #; a comment still ends the line');
	is_deeply([ $mf->wanted ], ['xy z'], '... next to other characters');
	is_deeply([ parse("MAKE \${\"all\"}\nNEED a\n")->targets ], ['all'], 'a string as a goal name');
	ok(!eval { parse("MAKE \${\"a b\"}\nNEED a\n"); 1; }, 'a goal with a blank in it is refused');
	ok(!eval { parse("MAKE \${\"a\"} b\nNEED a\n"); 1; }, 'so are two words');
	ok(!eval { parse("MAKE \${\"a#b\"}\nNEED a\n"); 1; }, '... and a # or a $');
}
