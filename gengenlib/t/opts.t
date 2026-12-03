#!perl
#
# t/opts.t - command-line option parsing, and reading MY/*.mk

use 5.008;
use strict;
use warnings;
use Test::More tests => 49 + 8 + 16 + 12 + 12 + 10 + 12 + 172 + 4;
use FindBin;
use lib "$FindBin::Bin/lib";
use TestConsole;

use Cwd qw( getcwd );
use File::Path qw( make_path );
use File::Temp qw( tempdir );

use RdKw::WwW::GenGenLib qw(
	split_opts parse_opts save_mdir
	load_vars load_opts load_mdir write_make );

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

# Value and policy operations are independent, including combined arguments.
{
	my (%O, %Ok, %spec);
	my %Od = ('www/title' => 'stock', 'www/url' => undef);
	foreach ('www@', 'www.title!=x', 'www/url=', 'www2=x') {
		parse_opts(\%O, \%Ok, $_, 'O', \%Od, spec => \%spec);
	}
	is_deeply(\%O, {'www/title' => 'x', 'www/url' => '', 'www2' => 'x'}, 'combined assignment and empty value');
	is_deeply(\%Ok, {'www' => 1, 'www/title' => 0}, 'child policy overrides parent');
	is_deeply(\%spec, {'www' => [1, undef], 'www/title' => [0, 'x'], 'www/url' => [undef, ''], 'www2' => [undef, 'x']}, 'canonical keys and independent slots');
	parse_opts(\%O, \%Ok, 'www~', 'O', \%Od, spec => \%spec);
	is_deeply(\%Ok, {}, 'policy reset removes subtree');
	is_deeply(\%O, {'www/title' => 'x', 'www/url' => '', 'www2' => 'x'}, 'policy reset preserves values');
	is_deeply($spec{'www/title'}, [undef, 'x'], 'policy reset preserves value bookkeeping');
	parse_opts(\%O, \%Ok, 'www!', 'O', \%Od, spec => \%spec);
	parse_opts(\%O, \%Ok, 'www', 'O', \%Od, spec => \%spec);
	is_deeply(\%O, {'www/title' => 'stock', 'www/url' => undef, 'www2' => 'x'}, 'value reset restores defaults and preserves sibling');
	is_deeply(\%Ok, {'www' => 0}, 'value reset preserves policy');
	is_deeply($spec{'www'}, [0, undef], 'value reset preserves policy bookkeeping');
	is_deeply(\%Od, {'www/title' => 'stock', 'www/url' => undef}, 'defaults remain unchanged');
}

{
	my (%O, %Ok);
	foreach ('www/title!', 'www2!', 'www@', 'www/title~') {
		parse_opts(\%O, \%Ok, $_, 'O', {});
	}
	is_deeply(\%Ok, {'www' => 1, 'www2' => 0}, 'parent replaces descendants, not similar prefixes');
	parse_opts(\%O, \%Ok, 'www/title!', 'O', {});
	parse_opts(\%O, \%Ok, 'www/title~', 'O', {});
	is_deeply(\%Ok, {'www' => 1, 'www2' => 0}, 'child reset leaves parent policy');
	parse_opts(\%O, \%Ok, 'www/title=x', 'O', {});
	parse_opts(\%O, \%Ok, 'www/title/badkey', 'O', {});
	is_deeply(\%O, {'www/title' => 'x'}, 'clearing below a leaf is harmless');
	parse_opts(\%O, \%Ok, '', 'O', {});
	is_deeply(\%O, {}, 'root value reset');
	is_deeply(\%Ok, {'www' => 1, 'www2' => 0}, 'root value reset preserves policy');
	parse_opts(\%O, \%Ok, '!', 'O', {});
	is_deeply(\%Ok, {'' => 0}, 'root disable replaces all policies');
	parse_opts(\%O, \%Ok, 'www/title@=x', 'O', {});
	is_deeply(\%Ok, {'' => 0, 'www/title' => 1}, 'child policy survives under root');
	parse_opts(\%O, \%Ok, '~', 'O', {});
	is_deeply(\%Ok, {}, 'root reset removes all policies');
	is_deeply(\%O, {'www/title' => 'x'}, 'root policy reset preserves values');
}

# A reset restores every default under the name, including one that
# %O lacks, as after a configure regenerated with new defaults.
{
	my %Od = ('www/base_url' => '', 'www/site_url' => 'https://example.org');
	my %O = ('base_url' => '', 'site_url' => 'https://example.org');
	my %Ok;
	parse_opts(\%O, \%Ok, '', 'O', \%Od);
	is_deeply(\%O, \%Od, 'root reset restores missing defaults and removes the rest');
	%O = ('www/base_url' => '/x/');
	parse_opts(\%O, \%Ok, 'www', 'O', \%Od);
	is_deeply(\%O, \%Od, 'subtree reset restores a missing default');
}

# Assignment conflicts with both defined values and reserved names.
foreach my $case (
	[{'www' => 'x'}, {}, 'www/title=y'],
	[{'www/title' => 'x'}, {}, 'www=y'],
	[{}, {'www' => undef}, 'www/title=y'],
	[{}, {'www/title' => undef}, 'www=y'],
) {
	my ($O, $Od, $arg) = @$case;
	my %Ok;
	my %before = %$O;
	eval { parse_opts($O, \%Ok, $arg, 'O', $Od); 1; };
	like($@, qr/conflicts with/, "reject $arg against existing or reserved name");
	is_deeply($O, \%before, 'rejected assignment preserves values');
}

{
	my (%O, %Ok);
	my %Od = ('www/title' => 'stock');
	parse_opts(\%O, \%Ok, 'www!', 'O', \%Od, closed => 1);
	is_deeply(\%Ok, {'www' => 0}, 'closed map permits namespace policy');
	parse_opts(\%O, \%Ok, 'www/title=x', 'O', \%Od, closed => 1);
	is_deeply(\%O, {'www/title' => 'x'}, 'closed map permits reserved leaf');
	eval { parse_opts(\%O, \%Ok, 'other=x', 'O', \%Od, closed => 1); 1; };
	like($@, qr/illegal name/, 'closed map rejects unknown assignment');
	foreach ('www//title=x', '.www=x', 'www.=x', 'www@@', 'www-title=x') {
		eval { parse_opts(\%O, \%Ok, $_, 'O', \%Od); 1; };
		like($@, qr/bad name/, "reject malformed argument $_");
	}
}

{
	my (%O, %Ok, %spec);
	foreach ('www/title@=x', 'www!') {
		parse_opts(\%O, \%Ok, $_, 'O', {}, spec => \%spec);
	}
	is_deeply(\%spec, {'www' => [0, undef], 'www/title' => [undef, 'x']}, 'parent policy clears child policy bookkeeping only');
	parse_opts(\%O, \%Ok, 'www/title=y', 'O', {}, spec => \%spec);
	is_deeply($spec{'www/title'}, [undef, 'y'], 'latest value wins');
	parse_opts(\%O, \%Ok, 'www/title~=', 'O', {}, spec => \%spec);
	is_deeply(\%O, {'www/title' => ''}, 'combined reset and empty assignment');
	is_deeply(\%Ok, {'www' => 0}, 'combined reset leaves ancestor');
	is_deeply($spec{'www/title'}, [undef, ''], 'empty value survives bookkeeping');
}

# Both parsers return the original value and distinguish every sidecar action.
{
	foreach my $name ('', 'www', 'www.title') {
		(my $key = $name) =~ tr|.|/|;
		foreach my $policy ([ '' => undef ], [ '@' => 1 ], [ '!' => 0 ], [ '~' => -1 ]) {
			my ($mod, $car) = @$policy;
			foreach my $value ([ '' => undef ], [ '=' => '' ], [ '=a=b' => 'a=b' ]) {
				my ($suffix, $val) = @$value;
				my $arg = "$name$mod$suffix";
				my $want = [ $key, $car, $val ];
				is_deeply([ split_opts($arg) ], $want, "split_opts '$arg' returns key, sidecar action, and value");
				is(scalar split_opts($arg), $key, "split_opts '$arg' returns the key in scalar context");
				foreach my $spec (0, 1) {
					my (%O, %Ok, %spec);
					is_deeply([ parse_opts(\%O, \%Ok, $arg, 'O', {},
						$spec ? (spec => \%spec) : ()) ], $want,
						"parse_opts '$arg' returns the tuple with spec=$spec");
				}
				my (%O, %Ok);
				is(scalar parse_opts(\%O, \%Ok, $arg, 'O', {}), $key,
					"parse_opts '$arg' returns the key in scalar context");
			}
		}
	}
	dies(sub { split_opts('www@@', prog => 'test'); }, qr/^test: bad name/, 'split_opts www@@');
	dies(sub { split_opts('www@@', prog => 'test', flag => '-O'); },
		qr/\Atest: -O: bad name/, 'split_opts tags a malformed name with the complete flag');
	dies(sub { split_opts('www@@', prog => 'test', flag => ''); },
		qr/\Atest: bad name/, 'split_opts omits an empty flag prefix');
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
	# save_mdir writes what load_opts reads.
	my %O = ( 'x/title' => 'hello', 'x/url' => '', 'x/none' => undef );
	save_mdir("$dir/MY/opt", "$dir/MY/option.mk", \%O, {}, { '' => 1 }, {});
	is_deeply(+{ load_opts($dir, pick => [ sort keys %O ], nullable => 1) }, \%O,
		'pick: what save_mdir writes, read back');
	my @report;
	save_mdir("$dir/MY/opt", "$dir/MY/option.mk", { 'x/title' => 'bye' }, \%O,
		{ '' => 1 }, {}, report => sub { push @report, [ @_ ]; });
	is_deeply([ sort { $a->[0] cmp $b->[0] } @report ],
		[ [ 'x/none', -1 ], [ 'x/title', 1 ], [ 'x/url', -1 ] ],
		'report: what is removed, and what is updated');
	@report = ();
	save_mdir("$dir/MY/opt", "$dir/MY/option.mk", {}, { 'x/title' => 'bye' },
		{ '' => 1 }, {}, report => sub { push @report, [ @_ ]; });
	is_deeply(\@report, [ [ 'x/title', -1 ], [ 'x/', -1 ] ],
		'report: each directory once, by its own name');
	save_mdir("$dir/MY/opt", "$dir/MY/option.mk", \%O, {}, { '' => 1 }, {});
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

# --- load_mdir reads a directory, and a make file only if one is given
{
	my $md = "$dir/mdir/var";
	my $mf = "$dir/mdir/config.mk";
	put("$md/a", "leaf\n");
	put("$md/u", "");
	is_deeply(+{ load_mdir($md, undef, pick => [ 'a' ]) }, { a => 'leaf' },
		'load_mdir: a name from its own file, with no make file');
	dies(sub { load_mdir($md, undef, pick => [ qw( a gone ) ]); },
		qr/\Aload_mdir: missing variable .gone.\n\z/,
		'load_mdir: a name without a file is missing if there is no make file');
	is_deeply(+{ load_mdir($md, undef, pick => [ qw( a gone ) ], optional => [ 'gone' ]) },
		{ a => 'leaf' }, 'load_mdir: optional, with no make file');
	dies(sub { load_mdir($md, undef, pick => [ 'u' ]); },
		qr/\Aload_mdir: undefined variable .u.\n\z/, 'load_mdir: an empty file');
	dies(sub { load_mdir($md, undef, pick => [ 'gone' ], thing => 'option', prog => 'p'); },
		qr/\Ap: missing option .gone.\n\z/, 'load_mdir: thing and prog');
	is_deeply(+{ load_mdir($md, "$dir/mdir/nowhere.mk", pick => [ 'a' ]) },
		{ a => 'leaf' }, 'load_mdir: the make file is not read if no name needs it');
	write_make($mf, { a => 'mk', b => 'mk' }, prog => 't');
	is_deeply(+{ load_mdir($md, $mf, pick => [ qw( a b ) ]) },
		{ a => 'leaf', b => 'mk' }, 'load_mdir: the file first, then the make file');
	dies(sub { load_mdir($md, $mf); },
		qr/\Aload_mdir: pick should be an array reference\n\z/, 'load_mdir: pick is required');
}
