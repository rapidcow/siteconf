#!perl
#
# t/unicode.t - template names are characters, encoded according to CodeSets

use utf8;
use 5.008;
use strict;
use warnings;
use Test::More;
use FindBin;
use lib "$FindBin::Bin/lib";
use TestConsole;

use Cwd qw( getcwd );
use Encode ();
use Encode::Locale ();
use File::Temp qw( tempdir );

eval { require Template; 1; } or plan skip_all => 'Template is not installed';
require RdKw::WwW::GenGenLib::Template::Provider;
my $P = 'RdKw::WwW::GenGenLib::Template::Provider';

# What we name files here; if the locale encoding cannot represent them, there is
# nothing for us to test.
my @names = ( 'サイト', 'サイト/入口', 'ヘッダー.html', 'résumé' );
for my $name (@names) {
	eval { Encode::encode(locale_fs => $name,
		Encode::FB_CROAK() | Encode::LEAVE_SRC()); 1; }
		or plan skip_all => "locale_fs ($Encode::Locale::ENCODING_LOCALE_FS)"
			. " cannot encode our file names";
}
plan tests => 7;

sub fs { Encode::encode(locale_fs => $_[0]); }
sub spew
{
	my ($path, $text) = @_;
	open my $fh, '>:encoding(UTF-8)', fs($path) or die "$path: $!";
	print $fh $text;
	close $fh or die $!;
}

my $cwd = getcwd();
my $dir = tempdir(CLEANUP => 1);
chdir $dir or die $!;
mkdir fs('サイト') or die $!;
spew('サイト/ヘッダー.html', 'résumé');
spew('サイト/秘密', 'secret');
spew('サイト/入口', "[%#\n# HAVE: \${a}/入口\n# NEED: \${a}/ヘッダー.html\n-%]\n"
	. "[% INCLUDE \$x %]");

sub run
{
	my ($x, @opt) = @_;
	my $p = $P->new({ SOURCE => '入口', INCLUDE_PATH => [ 'サイト' ],
		DEFINITION => { a => 'サイト' }, ENCODING => 'UTF-8', CHECK_DEPS => 1, @opt });
	my $tt = Template->new({ LOAD_TEMPLATES => [ $p ] });
	my $out = '';
	my $ok = eval { $tt->process('入口', { x => $x }, \$out) };
	($ok, $out, $ok ? undef : ($@ || $tt->error()));
}

my ($ok, $out, $err) = run('ヘッダー.html');
is($out, 'résumé', 'a source and an INCLUDE of any name') or diag $err;
{
	# Names are printed as -C stderr:UTF-8 would encode them,
	# whatever the locale is.
	no warnings 'once';
	local $RdKw::I18N::CodeSets::LOCALE = RdKw::I18N::CodeSets->locale->new(stderr => 'UTF-8', diag => 'unicode');
	($ok, $out, $err) = run('秘密');
	like("$err", qr/\A\S+ error - while processing サイト\/入口: undeclared dependency: "サイト\/秘密" \(aka "\\\$\{a\}\/秘密"\)/,
		'and undeclared, of any name');
}
{
	# Names are printed as -C diag:ascii would escape them.
	no warnings 'once';
	local $RdKw::I18N::CodeSets::LOCALE = RdKw::I18N::CodeSets->locale->new(diag => 'ascii');
	($ok, $out, $err) = run('秘密');
	like("$err", qr/while processing "\\x\{30b5\}\\x\{30a4\}\\x\{30c8\}\/\\x\{5165\}\\x\{53e3\}": undeclared dependency: "\\x\{30b5\}\\x\{30a4\}\\x\{30c8\}\/\\x\{79d8\}\\x\{5bc6\}" \(aka "\\\$\{a\}\/\\x\{79d8\}\\x\{5bc6\}"\)/,
		'... and formatted in ASCII when diag selects it');
}
($ok, $out, $err) = run('秘密', CHECK_DEPS => 0);
is($out, 'secret', '... unchecked, all the same');

# Unencodable template paths cause errors.
{
	no warnings 'utf8';
	($ok, $out, $err) = run("x\x{D800}");
	ok(!$ok, 'a name the file system encoding cannot represent is not loaded');
	like("$err", qr/\Aundef error - \S+: cannot encode file name "\\x\{30b5\}\\x\{30a4\}\\x\{30c8\}\/x\\x\{d800\}"/, '... and reports the error');
	($ok, $out, $err) = run("x\x{D800}", CHECK_DEPS => 0);
	like("$err", qr/\Aundef error - \S+: cannot encode file name "\\x\{30b5\}\\x\{30a4\}\\x\{30c8\}\/x\\x\{d800\}"/, '... unchecked, too');
}

chdir $cwd or die $!;
