#!perl
#
# t/opts.t - command-line option parsing, and reading MY/*.mk

use 5.008;
use strict;
use warnings;
use Test::More tests => 49 + 8 + 16 + 12 + 12 + 10 + 12 + 24 + 10 + 584 + 4 + 7 + 2 + 1 + 9;
use FindBin;
use lib "$FindBin::Bin/lib";
use TestConsole;

use Cwd qw( getcwd );
use File::Path qw( make_path );
use File::Temp qw( tempdir );

use RdKw::WwW::GenGenLib qw(
	split_opts format_opts parse_opts lock_mdir save_mdir
	load_vars load_opts load_mdir write_make );

{
	# -Owww@ -Owww/base_url!=/ -Owww/site_url=...
	my %Od = ( 'www/base_url' => '/',
	           'www/site_url' => 'http://example.org' );
#	my %OK = ( 'www' => 1, 'www/base_url' => 0 );
	my %spec = ();
	my (%O, %Ok);
	parse_opts(\%O, \%Ok, "www!", "O", \%Od, undef, spec => \%spec);
	is_deeply(\%O, {}, '%O: www unset');
	is_deeply(\%Ok, { 'www' => 0 }, '%Ok: www !');
	is_deeply(\%spec, { 'www' => [ 0, '', undef ] }, '%spec: www ! unset');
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
		parse_opts(\%O, \%Ok, $_, 'O', \%Od, undef, spec => \%spec);
	}
	is_deeply(\%O, {'www/title' => 'x', 'www/url' => '', 'www2' => 'x'}, 'combined assignment and empty value');
	is_deeply(\%Ok, {'www' => 1, 'www/title' => 0}, 'child policy overrides parent');
	is_deeply(\%spec, {'www' => [1, '', undef], 'www/title' => [0, '', 'x'], 'www/url' => [undef, '', ''], 'www2' => [undef, '', 'x']}, 'canonical keys and independent slots');
	parse_opts(\%O, \%Ok, 'www~', 'O', \%Od, undef, spec => \%spec);
	is_deeply(\%Ok, {}, 'policy reset removes subtree');
	is_deeply(\%O, {'www/title' => 'x', 'www/url' => '', 'www2' => 'x'}, 'policy reset preserves values');
	is_deeply($spec{'www/title'}, [undef, '', 'x'], 'policy reset preserves value bookkeeping');
	parse_opts(\%O, \%Ok, 'www!', 'O', \%Od, undef, spec => \%spec);
	parse_opts(\%O, \%Ok, 'www', 'O', \%Od, undef, spec => \%spec);
	is_deeply(\%O, {'www/title' => 'stock', 'www/url' => undef, 'www2' => 'x'}, 'value reset restores defaults and preserves sibling');
	is_deeply(\%Ok, {'www' => 0}, 'value reset preserves policy');
	is_deeply($spec{'www'}, [0, '', undef], 'value reset preserves policy bookkeeping');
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
	eval { parse_opts($O, \%Ok, $arg, 'O', $Od); };
	like($@, qr/conflicts with/, "reject $arg against existing or reserved name");
	is_deeply($O, \%before, 'rejected assignment preserves values');
}

# A conflict with names under the name reports the first by code point.
{
	my (%O, %Ok);
	my %Od = map { ("www/$_" => undef) } qw( title base_url site_url Z a_b ab );
	eval { parse_opts(\%O, \%Ok, 'www=y', 'O', \%Od); };
	like($@, qr/`www' conflicts with reserved name `www\/Z'/, 'the first name under it, by code point');
}

{
	my (%O, %Ok);
	my %Od = ('www/title' => 'stock');
	parse_opts(\%O, \%Ok, 'www!', 'O', \%Od, undef, closed => 1);
	is_deeply(\%Ok, {'www' => 0}, 'closed map permits namespace policy');
	parse_opts(\%O, \%Ok, 'www/title=x', 'O', \%Od, undef, closed => 1);
	is_deeply(\%O, {'www/title' => 'x'}, 'closed map permits reserved leaf');
	eval { parse_opts(\%O, \%Ok, 'other=x', 'O', \%Od, undef, closed => 1); };
	like($@, qr/illegal name/, 'closed map rejects unknown assignment');
	foreach ('www//title=x', '.www=x', 'www.=x', 'www@@', 'www-title=x') {
		eval { parse_opts(\%O, \%Ok, $_, 'O', \%Od); };
		like($@, qr/bad name/, "reject malformed argument $_");
	}
}

{
	my (%O, %Ok, %spec);
	foreach ('www/title@=x', 'www!') {
		parse_opts(\%O, \%Ok, $_, 'O', {}, undef, spec => \%spec);
	}
	is_deeply(\%spec, {'www' => [0, '', undef], 'www/title' => [undef, '', 'x']}, 'parent policy clears child policy bookkeeping only');
	parse_opts(\%O, \%Ok, 'www/title=y', 'O', {}, undef, spec => \%spec);
	is_deeply($spec{'www/title'}, [undef, '', 'y'], 'latest value wins');
	parse_opts(\%O, \%Ok, 'www/title~=', 'O', {}, undef, spec => \%spec);
	is_deeply(\%O, {'www/title' => ''}, 'combined reset and empty assignment');
	is_deeply(\%Ok, {'www' => 0}, 'combined reset leaves ancestor');
	is_deeply($spec{'www/title'}, [undef, '', ''], 'empty value survives bookkeeping');
}

# A flag and an alias are two fields of one sidecar record.
{
	my (%O, %Ok, %spec);
	my @steps = (
		[ 'B@{build_root}' => { B => '1,build_root' } ],
		[ 'B!'             => { B => '0,build_root' } ],
		[ 'B{}'            => { B => '0' } ],
		[ 'B~{build.root}' => { B => ',build/root' } ],
		[ 'B@'             => { B => '1,build/root' } ],
		[ 'B@{B}'          => { B => '1,B' } ],
		[ 'B{}'            => { B => '1' } ],
		[ 'B!{}'           => { B => '0' } ],
		[ 'B~'             => {} ],
		[ 'B{x}'           => { B => ',x' } ],
		[ 'B{}'            => {} ],
	);
	foreach (@steps) {
		my ($arg, $want) = @$_;
		parse_opts(\%O, \%Ok, $arg, 'O', {});
		is_deeply(\%Ok, $want, "%Ok after $arg");
	}
	is_deeply(\%O, {}, 'a sidecar record leaves the values alone');

	%Ok = ();
	foreach ('www.title!{heading}', 'www.url@', 'www@') {
		parse_opts(\%O, \%Ok, $_, 'O', {}, undef, spec => \%spec);
	}
	is_deeply(\%Ok, { www => 1, 'www/title' => ',heading' },
		'a parent flag removes the flags under it and keeps their aliases');
	is_deeply(\%spec, { www => [ 1, '', undef ], 'www/title' => [ undef, 'heading', undef ] },
		'... and so does the bookkeeping');
	parse_opts(\%O, \%Ok, 'www{site}', 'O', {}, undef, spec => \%spec);
	is_deeply(\%Ok, { www => '1,site', 'www/title' => ',heading' },
		'an alias leaves the names under it alone');
	parse_opts(\%O, \%Ok, 'www.title=T', 'O', {}, undef, spec => \%spec);
	parse_opts(\%O, \%Ok, '~', 'O', {}, undef, spec => \%spec);
	is_deeply(\%Ok, {}, 'a root reset removes every record');
	is_deeply(\%spec, { '' => [ undef, '', undef ], 'www/title' => [ undef, '', 'T' ] },
		'... and its bookkeeping keeps only the values');
	is(format_opts('www/title', undef, '', 'T'), 'www.title=T',
		'format_opts writes an entry of spec back');

	%Ok = ( B => '1,,x' );
	dies(sub { parse_opts(\%O, \%Ok, 'B!', 'O', {}, undef, prog => 'test'); },
		qr/\Atest: sidecar .1,,x. should be 0, 1, or empty/, 'a malformed record');
	dies(sub { split_opts('B{x', prog => 'test'); }, qr/\Atest: bad name/,
		'an unclosed brace');
	dies(sub { split_opts('B{.x}', prog => 'test'); }, qr/\Atest: bad name/,
		'a malformed alias');
}

# The sidecar defaults: `~' restores their records, and `{}' their alias.
{
	my %OK = ( '' => 1, B => '0,build_root', 'www/title' => ',heading' );
	my %copy = %OK;
	my (%O, %Ok);
	my @steps = (
		[ 'B@{b}'       => { B => '1,b' } ],
		[ 'B{}'         => { B => '1,build_root' } ],
		[ 'www.title{}' => { B => '1,build_root', 'www/title' => ',heading' } ],
		[ 'www.title{t}' => { B => '1,build_root', 'www/title' => ',t' } ],
		[ 'www~'        => { B => '1,build_root', 'www/title' => ',heading' } ],
		[ 'B~{x}'       => { B => '0,x', 'www/title' => ',heading' } ],
		[ 'www!'        => { B => '0,x', www => 0, 'www/title' => ',heading' } ],
		[ 'x{}'         => { B => '0,x', www => 0, 'www/title' => ',heading' } ],
		[ '~'           => \%copy ],
	);
	foreach (@steps) {
		my ($arg, $want) = @$_;
		parse_opts(\%O, \%Ok, $arg, 'O', {}, \%OK);
		is_deeply(\%Ok, $want, "%Ok after $arg, with defaults");
	}
	is_deeply(\%OK, \%copy, 'the defaults are left alone');
}

# Both parsers return the original value and distinguish every sidecar
# action and alias.  The root may have neither a value nor an alias.
{
	my @aliases = ([ '' => undef ], [ '{}' => '' ], [ '{a.b}' => 'a/b' ]);
	my @values = ([ '' => undef ], [ '=' => '' ], [ '=a=b' => 'a=b' ]);
	# Each tail is [ braces, alias, suffix, value ].
	my @tails = map { my $x = $_; map { [ @$x, @$_ ] } @values } @aliases;
	foreach my $name ('', 'www', 'www.title') {
		(my $key = $name) =~ tr|.|/|;
		foreach my $policy ([ '' => undef ], [ '@' => 1 ], [ '!' => 0 ], [ '~' => -1 ]) {
			my ($mod, $car) = @$policy;
			foreach my $tail (@tails) {
				my ($braces, $aka, $suffix, $val) = @$tail;
				my $arg = "$name$mod$braces$suffix";
				if ($key eq '' && (defined $val || defined $aka && length $aka)) {
					my $re = defined $val ? qr/cannot assign value to/
						: qr/cannot assign alias to/;
					dies(sub { split_opts($arg); }, $re, "split_opts '$arg'");
					dies(sub { parse_opts({}, {}, $arg, 'O', {}); }, $re,
						"parse_opts '$arg'");
					next;
				}
				my $want = [ $key, $car, $aka, $val ];
				is_deeply([ split_opts($arg) ], $want, "split_opts '$arg' returns key, sidecar action, alias, and value");
				is(scalar split_opts($arg), $key, "split_opts '$arg' returns the key in scalar context");
				foreach my $spec (0, 1) {
					my (%O, %Ok, %spec);
					is_deeply([ parse_opts(\%O, \%Ok, $arg, 'O', {}, undef,
						$spec ? (spec => \%spec) : ()) ], $want,
						"parse_opts '$arg' returns the tuple with spec=$spec");
				}
				my (%O, %Ok);
				is(scalar parse_opts(\%O, \%Ok, $arg, 'O', {}), $key,
					"parse_opts '$arg' returns the key in scalar context");
				# The empty braces keep the alias, as no braces do.
				(my $back = $arg) =~ s/\{\}//;
				is(format_opts(@$want), $back, "format_opts writes '$arg' back");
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
	is_deeply(+{ load_opts($dir, pick => [ 'www/title' ]) }, { 'www/title' => 'mk' },
		'pick: without option.km, no file of MY/opt is read');
	write_make("$dir/MY/config.km", { '' => 1 }, prog => 't');
	write_make("$dir/MY/option.km", { '' => 1 }, prog => 't');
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
	my $stem = "$dir/MY/option";
	save_mdir("$dir/MY/opt", $stem, {}, {}, \%O, { '' => 1 });
	is_deeply(+{ load_opts($dir, pick => [ sort keys %O ], nullable => 1) }, \%O,
		'pick: what save_mdir writes, read back');
	my @report;
	save_mdir("$dir/MY/opt", $stem, \%O, { '' => 1 }, { 'x/title' => 'bye' },
		{ '' => 1 }, report => sub { push @report, [ @_ ]; });
	is_deeply([ sort { $a->[0] cmp $b->[0] } @report ],
		[ [ 'x/none', -1 ], [ 'x/title', 1 ], [ 'x/url', -1 ] ],
		'report: what is removed, and what is updated');
	@report = ();
	save_mdir("$dir/MY/opt", $stem, { 'x/title' => 'bye' }, { '' => 1 }, {},
		{ '' => 1 }, report => sub { push @report, [ @_ ]; });
	is_deeply(\@report, [ [ 'x/title', -1 ], [ 'x/', -1 ], [ '/', -1 ] ],
		'report: each directory once, by its own name, and MY/opt as /');
	save_mdir("$dir/MY/opt", $stem, {}, {}, \%O, { '' => 1 });
	unlink "$dir/MY/opt/x/title" or die $!;
	write_make("$dir/MY/option.mk", { 'x/title' => 'from mk' }, prog => 't');
	is_deeply(+{ load_opts($dir, pick => [ 'x/title', 'x/url' ]) },
		{ 'x/title' => 'from mk', 'x/url' => '' },
		'pick: a name without a file falls back to the make file');

	# The sidecar map says whether a name has a file, and where.
	put("$dir/MY/opt/x/title", "leaf\n");
	put("$dir/MY/opt/heading", "aliased\n");
	write_make("$stem.km", { 'x/title' => '1,heading' }, prog => 't');
	is_deeply(+{ load_opts($dir, pick => [ 'x/title' ]) }, { 'x/title' => 'aliased' },
		'pick: the alias of option.km names the file');
	write_make("$stem.km", { x => 0 }, prog => 't');
	is_deeply(+{ load_opts($dir, pick => [ 'x/title' ]) }, { 'x/title' => 'from mk' },
		'pick: a name that option.km turns off is read from the make file');
	write_make("$stem.km", { 'x/title' => ',heading' }, prog => 't');
	is_deeply(+{ load_opts($dir, pick => [ 'x/title' ]) }, { 'x/title' => 'from mk' },
		'pick: a name without a flag in option.km is read from the make file');
	unlink "$stem.km" or die $!;
	is_deeply(+{ load_opts($dir, pick => [ 'x/title' ]) }, { 'x/title' => 'from mk' },
		'pick: without option.km, the make file');
	write_make("$stem.km", { 'x/title' => '1,x/title' }, prog => 't');
	is_deeply(+{ load_opts($dir, pick => [ 'x/title' ]) }, { 'x/title' => 'leaf' },
		'pick: an alias to the name itself');
	unlink "$dir/MY/opt/heading" or die $!;
	{
		my $lock = lock_mdir("$dir/MY/opt");
		my %got = eval {
			local $SIG{ALRM} = sub { die "deadlock\n"; };
			alarm 10;
			my %got = load_opts($dir, pick => [ 'x/title' ], lock => $lock);
			alarm 0;
			%got;
		};
		is_deeply(\%got, { 'x/title' => 'leaf' },
			'pick: load_opts uses the lock that the caller holds') or diag $@;
	}
	unlink "$dir/MY/opt/x/title" or die $!;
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

# --- alias: the aliases of the sidecar map, from each name to its alias
{
	my $adir = "$dir/alias";
	put("$adir/MY/config.mk", "read_make dies on a line without an equals sign\n");
	write_make("$adir/MY/config.km",
		{ b => '1,bunny', d => '1,debug', 'bin/perl' => 1, c => ',x.cache' },
		prog => 't');
	my %aka = ( stale => 'gone' );
	is_deeply([ load_vars($adir, pick => [], alias => \%aka) ], [],
		'alias: pick => [] reads no variable, and not config.mk');
	is_deeply(\%aka, { b => 'bunny', d => 'debug', c => 'x/cache' },
		'alias: each name with an alias, a dotted alias as a path, and nothing else');

	write_make("$adir/MY/config.mk", { b => 'site' }, prog => 't');
	%aka = ();
	is_deeply(+{ load_vars($adir, alias => \%aka) }, { b => 'site' },
		'alias: without pick, every variable of config.mk');
	is_deeply(\%aka, { b => 'bunny', d => 'debug', c => 'x/cache' },
		'alias: without pick, the aliases of config.km');

	write_make("$adir/MY/option.mk", {}, prog => 't');
	write_make("$adir/MY/option.km", { 'www/site_url' => '1,site_url' }, prog => 't');
	load_opts($adir, pick => [], alias => \%aka);
	is_deeply(\%aka, { 'www/site_url' => 'site_url' },
		'alias: load_opts reads option.km, and not config.km');

	unlink "$adir/MY/option.km" or die $!;
	%aka = ( stale => 'gone' );
	load_opts($adir, pick => [], alias => \%aka);
	is_deeply(\%aka, {}, 'alias: without option.km, no alias');

	%aka = ( stale => 'gone' );
	load_mdir("$adir/MY/var", undef, pick => [], alias => \%aka);
	is_deeply(\%aka, {}, 'alias: an undefined mf has no sidecar map, and no alias');

	dies(sub { load_vars($adir, pick => [], alias => [ 'b' ]); },
		qr/\Aload_vars: alias should be a hash reference\n\z/,
		'alias: an array reference');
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
	my $mf = "$dir/mdir/config";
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
	write_make("$dir/mdir/nowhere.km", { '' => 1 }, prog => 't');
	is_deeply(+{ load_mdir($md, "$dir/mdir/nowhere", pick => [ 'a' ]) },
		{ a => 'leaf' }, 'load_mdir: the make file is not read if no name needs it');
	write_make("$mf.mk", { a => 'mk', b => 'mk' }, prog => 't');
	is_deeply(+{ load_mdir($md, $mf, pick => [ qw( a b ) ]) },
		{ a => 'mk', b => 'mk' }, 'load_mdir: without a sidecar map, the make file');
	write_make("$mf.km", { '' => 1 }, prog => 't');
	is_deeply(+{ load_mdir($md, $mf, pick => [ qw( a b ) ]) },
		{ a => 'leaf', b => 'mk' }, 'load_mdir: the file first, then the make file');
	is_deeply(+{ load_mdir($md, $mf) }, { a => 'mk', b => 'mk' },
		'load_mdir: without pick, every name of the make file');
	dies(sub { load_mdir($md, undef); },
		qr/\Aload_mdir: pick should be an array reference\n\z/,
		'load_mdir: pick is required without a make file');
}
