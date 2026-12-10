#!perl
#
# t/unicode.t - file names are characters, encoded according to CodeSets

use utf8;
use 5.008;
use strict;
use warnings;
use Test::More;
use FindBin;
use lib "$FindBin::Bin/lib";
use TestConsole;

use Encode ();
use Encode::Locale ();
use File::Temp qw( tempdir );

use RdKw::I18N::CodeSets ();
use RdKw::WwW::GenGenLib qw(
	read_make write_make write_file load_vars load_opts
	read_deps walk_deps save_mdir );

# What we name files here; if the locale encoding cannot represent them, there is
# nothing for us to test (and we would rather not guess).
my @names = ( 'résumé.html', 'ディレクトリ', 'ディレクトリ/索引.html', 'ß.mk' );
for my $name (@names) {
	eval { Encode::encode(locale_fs => $name,
		Encode::FB_CROAK() | Encode::LEAVE_SRC()); 1; }
		or plan skip_all => "locale_fs ($Encode::Locale::ENCODING_LOCALE_FS)"
			. " cannot encode our file names";
}
plan tests => 17;

my $dir = tempdir(CLEANUP => 1);
my $udir = Encode::decode(locale_fs => $dir);
sub fs { Encode::encode(locale_fs => $_[0]); }
my $bad = do {
	no warnings 'utf8';
	"x\x{D800}";
};

# --- names are encoded according to CodeSets, and errors identify the caller
{
	local $RdKw::I18N::CodeSets::LOCALE = RdKw::I18N::CodeSets->new(filesys => 'ascii');
	ok(!eval { read_make("$udir/ß.mk"); 1; }, 'read_make: filesys of CodeSets');
	like($@, qr/\Aread_make: cannot encode file name "[^"]*\\x\{df\}\.mk" in US-ASCII: .+\n\z/,
		'... and identifies the caller');
}
ok(!eval { read_make("$udir/$bad"); 1; }, 'read_make: no surrogates');
{
	no warnings 'utf8';
	is($bad, "x\x{D800}", '... leaving the name be');
}

# --- write_file, write_make, read_make: the name on disk is the locale's
{
	my $f = "$udir/ß.mk";
	cmp_ok(write_make($f, { name => 'résumé' }, prog => 'test'), '==', 2, 'write_make: created');
	ok(-f fs($f), '... under its locale name');
	is_deeply({ read_make($f) }, { name => 'résumé' }, 'read_make: by character name');
	cmp_ok(write_file($f, "name=\trésumé\n"), '==', 0,
		'write_file: unchanged is unchanged');
}

# --- save_mdir: the sidecar name is encoded once
{
	# Contents of mdir are encoded to the env codeset,
	# so force it here.
	local $RdKw::I18N::CodeSets::LOCALE = RdKw::I18N::CodeSets->locale->new(env => 'UTF-8');
	my $md = "$udir/var";
	save_mdir($md, "$udir/config", {}, {}, { 'ディレクトリ/索引' => 'résumé' },
		{ '' => 1 }, prog => 'test');
	ok(-f fs("$md/ディレクトリ/索引"), 'save_mdir: sidecar under its locale name');
	ok(!-e fs(fs("$md/ディレクトリ")), '... and not encoded twice');
}

# --- load_vars, load_opts
{
	mkdir fs("$udir/ディレクトリ") or die $!;
	mkdir fs("$udir/ディレクトリ/MY") or die $!;
	write_make("$udir/ディレクトリ/MY/$_.mk", { a => 'ディレクトリ' }, prog => 'test')
		for qw( config option );
	my %D = eval { load_vars("$udir/ディレクトリ") };
	is($D{a}, 'ディレクトリ', 'load_vars: in a directory of any name') or diag $@;
	my %O = eval { load_opts("$udir/ディレクトリ", pick => [ 'a' ]) };
	is($O{a}, 'ディレクトリ', 'load_opts: picked, in a directory of any name') or diag $@;
}

# --- read_deps, walk_deps
{
	my $spew = sub {
		my ($name, $text) = @_;
		open my $fh, '>:encoding(UTF-8)', fs("$udir/$name") or die "$name: $!";
		print $fh $text;
		close $fh or die;
	};
	$spew->('résumé.html', "# HAVE: \${A}/résumé.html\n# NEED: ディレクトリ/索引.html\n");
	$spew->('ディレクトリ/索引.html', "# NEED: ß.mk\n");
	my %I = read_deps("$udir/résumé.html");
	is_deeply(\%I, { HAVE => '${A}/résumé.html', NEED => [ 'ディレクトリ/索引.html' ] },
		'read_deps: by character name');
	ok(!eval { read_deps("$udir/$bad", forgive_missing => 1); 1; },
		'read_deps: an unencodable name is not forgiven');

	chdir fs($udir) or die $!;
	my %G;
	my @got = walk_deps({ A => '.' }, 'résumé.html', { graph => \%G,
		follow => sub { 1 } });
	is_deeply(\@got, [ 'résumé.html', 'ディレクトリ/索引.html', 'ß.mk' ],
		'walk_deps: follows names of any kind');
	is_deeply($G{'ディレクトリ/索引.html'}, { NEED => [ 'ß.mk' ] }, '... and reads them');
	ok(!eval { walk_deps({}, $bad, { follow => sub { 1 } }); 1; },
		'walk_deps: but not the unspellable');
	chdir '/';
}
