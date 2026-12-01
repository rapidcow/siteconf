#!perl
#
# t/opts.t - command-line option parsing, and reading MY/*.mk

use 5.008;
use strict;
use warnings;
use Test::More tests => 7 + 8 + 14 + 12 + 12;
use FindBin;
use lib "$FindBin::Bin/lib";
use TestConsole;

use Cwd qw( getcwd );
use File::Path qw( make_path );
use File::Temp qw( tempdir );

use RdKw::WwW::GenGenLib qw(
	load_vars load_opts parse_opts write_make write_mdir );

{
	# -Owww@ -Owww/base_url!=/ -Owww/site_url=...
	my %Od = ( 'www/base_url' => '/',
	           'www/site_url' => 'http://example.org' );
#	my %OK = ( 'www' => 1, 'www/base_url' => 0 );
	my %spec = ();
	my (%O, %Ok);
	parse_opts(\%O, \%Ok, "www!", "O", \%Od, spec => \%spec);
	is_deeply(\%O, {}, '%O: www unset');
	is_deeply(\%Ok, { 'www' => 0 }, '%Ok: www !');
	is_deeply(\%spec, { 'www' => [ 0, undef ] }, '%spec: www ! unset');
}

{
	my (%O, %Ok);
	parse_opts(\%O, \%Ok, 'www/title!', 'O', {});
	parse_opts(\%O, \%Ok, '@', 'O', {});
	is_deeply(\%Ok, { '' => 1 }, 'root policy replaces descendants');
	parse_opts(\%O, \%Ok, 'www/title=x', 'O', {});
	parse_opts(\%O, \%Ok, 'www', 'O', {});
	is_deeply(\%O, {}, 'value reset clears descendants');
	is_deeply(\%Ok, { '' => 1 }, 'value reset preserves policy');
	parse_opts(\%O, \%Ok, '~', 'O', {});
	is_deeply(\%Ok, {}, 'root policy reset removes overrides');
}

# Two tests: the code dies, and the error matches `re'.
sub dies
{
	my ($code, $re, $name) = @_;
	is(eval { $code->(); 1; }, undef, "$name: dies");
	like($@, $re, "$name: reports the reason");
}

# Write `text' to `file' as bytes, making its directory.
sub put
{
	my ($file, $text) = @_;
	(my $dir = $file) =~ s{/[^/]*\z}{};
	make_path($dir);
	open my $fh, '>:raw', $file or die "$file: $!";
	print $fh $text;
	close $fh or die "$file: $!";
}

my $dir = tempdir(CLEANUP => 1);

# --- load_vars and load_opts read MY/config.mk and MY/option.mk
{
	mkdir "$dir/MY" or die $!;
	dies(sub { load_vars($dir); }, qr/not configured/, 'load_vars: unconfigured');
	dies(sub { load_opts("$dir/missing", prog => 'state-test'); },
		qr/\Astate-test: /, 'load_opts: unconfigured, with a chosen prefix');
	write_make("$dir/MY/config.mk", { a => 'html', u => undef }, prog => 't');
	dies(sub { load_opts($dir); }, qr/\Aload_opts: .*not configured/s,
		'load_opts: no option.mk, though there is a config.mk');
	write_make("$dir/MY/option.mk", { base_url => '/', 'www/title' => 'mk' },
		prog => 't');
	is_deeply(+{ load_vars($dir) }, { a => 'html', u => undef },
		'load_vars: every variable of config.mk, undef too');
	is_deeply(+{ load_opts($dir, prog => 'state-test') },
		{ base_url => '/', 'www/title' => 'mk' },
		'load_opts: every option of option.mk, and no variable');
}

# --- pick reads MY/var and MY/opt first, and then the make file
{
	is_deeply(+{ load_opts($dir, pick => [ 'www/title' ]) }, { 'www/title' => 'mk' },
		'pick: only the picked name, from the make file');
	put("$dir/MY/opt/www/title", "file\n");
	is_deeply(+{ load_opts($dir, pick => [ 'www/title', 'base_url' ]) },
		{ 'www/title' => 'file', base_url => '/' },
		'pick: a file of MY/opt comes first, without its line feed');
	is_deeply(+{ load_opts($dir) }, { base_url => '/', 'www/title' => 'mk' },
		'... but not without pick');
	put("$dir/MY/var/a", "site\n");
	is_deeply(+{ load_vars($dir, pick => [ 'a' ]) }, { a => 'site' },
		'pick: load_vars reads MY/var');
	is_deeply(+{ load_opts($dir, pick => [ 'a' ], optional => 1) }, {},
		'pick: load_opts does not read MY/var');
	put("$dir/MY/opt/base_url", "");
	is_deeply(+{ load_opts($dir, pick => [ 'base_url' ], nullable => 1) },
		{ base_url => undef }, 'pick: an empty file is undef');
	put("$dir/MY/opt/base_url", "\n");
	is_deeply(+{ load_opts($dir, pick => [ 'base_url' ]) }, { base_url => '' },
		'pick: a line feed alone is an empty value');
	put("$dir/MY/opt/base_url", "/x/\n\n");
	is_deeply(+{ load_opts($dir, pick => [ 'base_url' ]) }, { base_url => "/x/\n" },
		'pick: only the last line feed is cut');
	put("$dir/MY/opt/base_url", "/y/");
	is_deeply(+{ load_opts($dir, pick => [ 'base_url' ]) }, { base_url => '/y/' },
		'pick: a file without a line feed is read as it is');
	is_deeply(+{ load_opts($dir, pick => [ 'www' ], optional => 1) }, {},
		'pick: a directory is no value');
	# write_mdir writes what load_opts reads.
	my %O = ( 'x/title' => 'hello', 'x/url' => '', 'x/none' => undef );
	write_mdir("$dir/MY/opt", "$dir/MY/option.mk", \%O, {}, { '' => 1 }, {});
	is_deeply(+{ load_opts($dir, pick => [ sort keys %O ], nullable => 1) }, \%O,
		'pick: what write_mdir writes, read back');
	unlink "$dir/MY/opt/x/title" or die $!;
	write_make("$dir/MY/option.mk", { 'x/title' => 'from mk' }, prog => 't');
	is_deeply(+{ load_opts($dir, pick => [ 'x/title', 'x/url' ]) },
		{ 'x/title' => 'from mk', 'x/url' => '' },
		'pick: a name without a file falls back to the make file');
	{
		my $cwd = getcwd();
		chdir $dir or die "$dir: $!";
		my %D = eval { load_vars('', pick => [ 'a' ]) };
		chdir $cwd or die "$cwd: $!";
		is_deeply(\%D, { a => 'site' }, 'load_vars: an empty B is the current directory')
			or diag $@;
	}
	is_deeply([ load_opts($dir, pick => []) ], [],
		'pick: no names, no values');
}

# --- optional and nullable: false, true, or a list of picked names
{
	write_make("$dir/MY/option.mk", { set => 'x', nil => undef }, prog => 't');
	dies(sub { load_opts($dir, pick => [ 'gone' ]); },
		qr/\Aload_opts: missing option .gone.\n\z/, 'a missing name');
	dies(sub { load_vars($dir, pick => [ 'gone' ]); },
		qr/\Aload_vars: missing variable .gone.\n\z/, '... of load_vars');
	dies(sub { load_opts($dir, pick => [ 'nil' ]); },
		qr/\Aload_opts: undefined option .nil.\n\z/, 'an undefined name');
	dies(sub { load_vars($dir, pick => [ 'u' ]); },
		qr/\Aload_vars: undefined variable .u.\n\z/, '... of load_vars');
	is_deeply(+{ load_opts($dir, pick => [ qw( set gone ) ], optional => 1) },
		{ set => 'x' }, 'optional => 1: a missing name is left out');
	is_deeply(+{ load_opts($dir, pick => [ qw( gone ) ], optional => [ 'gone' ]) },
		{}, 'optional: a missing name need not be nullable too');
	dies(sub { load_opts($dir, pick => [ qw( gone lost ) ], optional => [ 'gone' ]); },
		qr/missing option .lost./, 'optional => [...]: relaxes only what it lists');
}

# --- the arguments of pick, optional and nullable
{
	is_deeply(+{ load_opts($dir, pick => [ qw( set nil ) ], nullable => [ 'nil' ]) },
		{ set => 'x', nil => undef }, 'nullable => [...]: an undefined name');
	is_deeply(+{ load_opts($dir, pick => [ qw( nil ) ], nullable => 1) },
		{ nil => undef }, 'nullable => 1: an undefined name');
	dies(sub { load_opts($dir, pick => [ qw( set nil ) ], nullable => [ 'set' ]); },
		qr/undefined option .nil./, 'nullable => [...]: relaxes only what it lists');
	dies(sub { load_opts($dir, pick => [ 'set' ], optional => [ 'other' ]); },
		qr/\Aload_opts: optional: .other. should be one of the picked names\n\z/,
		'optional => [...]: a name that is not picked');
	dies(sub { load_opts($dir, pick => [ 'set' ], nullable => { set => 1 }); },
		qr/\Aload_opts: nullable should be a boolean or an array reference\n\z/,
		'nullable => {...}');
	dies(sub { load_opts($dir, pick => 'set', prog => 'p'); },
		qr/\Ap: pick should be an array reference\n\z/, 'pick => a string');
	dies(sub { load_opts($dir, pick => [ '../set' ]); },
		qr/\Aload_opts: bad name: .\.\.\/set.\n\z/, 'pick: a name that climbs out');
}
