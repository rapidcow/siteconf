#!perl
#
# t/mdir.t - MY/make/meta directory?

use 5.008;
use strict;
use warnings;
use Test::More tests => 21 + 4 + 8 + 6 + 11 + 8 + 2;
use Config ();
use File::Spec ();
use File::Temp qw( tempdir );
use IPC::Open2 qw( open2 );
use RdKw::WwW::GenGenLib qw( read_make save_mdir lock_mdir );

my $tmp = tempdir(CLEANUP => 1);
my $dir = File::Spec->catdir($tmp, 'opt');
my $mf = File::Spec->catfile($tmp, 'option');
my $journal = "$dir.jnl";
sub content
{
	open my $fh, '<', $_[0] or die "$!: $_[0]";
	binmode $fh;
	local $/;
	my $s = <$fh>;
	close $fh;
	defined $s ? $s : '';
}
my %O = ( 'www/title' => 'hello', 'www/url' => '', absent => undef );
my %Ok = ( www => 1, 'www/url' => 0, absent => 1 );
save_mdir($dir, $mf, {}, {}, \%O, \%Ok);
is(content("$dir/www/title"), "hello\n", 'enabled value with LF');
is(-e "$dir/www/url" ? 1 : 0, 0, 'child flag beats parent flag');
is(-s "$dir/absent" ? 1 : 0, 0, 'undefined value empty');
is(-e $journal ? 1 : 0, 0, 'journal removed after success');
my $ancient = time - 60;
utime $ancient, $ancient, "$dir/www/title" or die $!;
save_mdir($dir, $mf, \%O, \%Ok, \%O, \%Ok);
is((stat "$dir/www/title")[9], $ancient, 'unchanged sidecar retains mtime');
save_mdir($dir, $mf, \%O, \%Ok, \%O, { 'www/url' => 1 });
is(-e "$dir/www/title" ? 1 : 0, 0, 'a name without a flag has no file');
save_mdir($dir, $mf, \%O, { 'www/url' => 1 }, \%O, { '' => 1, 'www/url' => 0 });
is(content("$dir/www/title"), "hello\n", 'root flag turns on what has no flag');
save_mdir($dir, $mf, \%O, { '' => 1, 'www/url' => 0 }, { www => 'leaf' }, { '' => 1 });
is(content("$dir/www"), "leaf\n", 'directory becomes leaf');
save_mdir($dir, $mf, { www => 'leaf' }, { '' => 1 },
	{ 'www/child' => 'child' }, { '' => 1 });
is(content("$dir/www/child"), "child\n", 'leaf becomes directory');

# Interrupt after a sidecar has actually been published, twice.
my $write = \&RdKw::WwW::GenGenLib::Core::write_file;
foreach my $key (qw( first second )) {
	my $success;
	{
		no warnings 'redefine';
		local *RdKw::WwW::GenGenLib::Core::write_file = sub {
			my $result = $write->(@_);
			die "interrupted\n" if $_[0] eq File::Spec->catfile($dir, $key);
			$result;
		};
		$success = eval { save_mdir($dir, $mf, { 'www/child' => 'child' },
			{ '' => 1 }, { $key => 'new' }, { '' => 1 }); 1; };
	}
	is($success, undef, "interruption after $key publication");
	is(content("$dir/$key"), "new\n", "$key was published");
	my %pending = read_make($journal, forgive_missing => 1);
	is($pending{$key}, 1, "$key recorded in journal");
}
my %pending = read_make($journal, forgive_missing => 1);
is($pending{first}, 1, 'earlier journal key survives second interruption');
save_mdir($dir, $mf, {}, {}, { final => 'done' }, { '' => 1 });
is(-e "$dir/second" ? 1 : 0, 0, 'orphan removed without old map');
is(-e $journal ? 1 : 0, 0, 'journal removed after recovery');

# The empty name is refused before anything is written.
my $before = content("$dir/final");
my $success = eval { save_mdir($dir, $mf, { final => 'done' }, { '' => 1 },
	{ '' => 'value' }, { '' => 1 }, prog => 'test'); 1; };
is($success, undef, 'empty name refused');
like($@, qr/\Atest: .*: empty name\.\n\z/, '... with the -i message') or diag $@;
is(content("$dir/final") . (-e $journal ? 'journal' : ''), $before,
	'... and nothing is changed');

# The make file and the sidecar map share the stem.
{
	is_deeply({ read_make("$mf.mk") }, { final => 'done' }, 'stem.mk has the options');
	is_deeply({ read_make("$mf.km") }, { '' => 1 }, 'stem.km has the sidecar map');
	save_mdir($dir, $mf, { final => 'done' }, { '' => 1 },
		{ final => 'done' }, {});
	is(-e "$mf.km" ? 1 : 0, 0, 'an empty sidecar map has no file');
	is(-e "$dir/final" ? 1 : 0, 0, '... and no name has a file');
}

# On a case-insensitive file system, removing B would also remove b.
{
	my %O = ( b => 'keep' );
	my %Ok = ( b => 1, B => 1, stray => 1 );
	save_mdir($dir, $mf, {}, {}, \%O, \%Ok);
	open my $fh, '>', "$dir/stray" or die $!;
	close $fh or die $!;
	utime $ancient, $ancient, "$dir/b" or die $!;
	save_mdir($dir, $mf, \%O, \%Ok, \%O, \%Ok);
	is((stat "$dir/b")[9], $ancient, 'a flag for B alone leaves the mtime of b unchanged');
	is(-e "$dir/stray" ? 1 : 0, 1, 'a flag without a saved value leaves an unrelated file alone');
	save_mdir($dir, $mf, \%O, \%Ok, {}, {});
}

# The alias is the path, relative to the sidecar directory.
{
	my %O = ( B => 'b', 'www/title' => 't' );
	save_mdir($dir, $mf, { final => 'done' }, {}, \%O,
		{ B => '1,build_root' });
	is(content("$dir/build_root"), "b\n", 'an alias in Ok names the path');
	is(-e "$dir/B" || -e "$dir/final" ? 1 : 0, 0, '... and no other file is left');
	save_mdir($dir, $mf, \%O, { B => '1,build_root' }, \%O,
		{ B => '1,build.path' });
	is(content("$dir/build/path"), "b\n", 'an alias may have parts');
	is(-e "$dir/build_root" ? 1 : 0, 0, '... and the old path is removed');
	save_mdir($dir, $mf, \%O, { B => '1,build.path' }, \%O,
		{ B => '1,B' });
	is(content("$dir/B"), "b\n", 'an explicit alias to the name itself');
	is(-e "$dir/build" ? 1 : 0, 0, '... and the old directory is removed');
	save_mdir($dir, $mf, \%O, { B => '1,B' }, \%O,
		{ www => '1,site', B => '0,build_root' });
	is(content("$dir/www/title"), "t\n", 'an alias does not move the names under it');
	is(-e "$dir/B" || -e "$dir/site" || -e "$dir/build_root" ? 1 : 0, 0,
		'an alias-only or disabled record writes nothing of its own');
}

# Paths that overlap are refused before anything is written.
{
	my %O = ( a => 1, b => 2, c => 3 );
	save_mdir($dir, $mf, {}, {}, \%O, { '' => 1 });
	foreach my $case (
		[ { '' => 1, a => ',b' }, qr/sidecar .b. of .a. should not also be that of .b./ ],
		[ { '' => 1, a => ',b/x' }, qr/sidecar .b\/x. of .a. should not be under sidecar .b. of .b./ ],
		[ { '' => '1,x' }, qr/the empty name should have no alias/ ],
	) {
		my ($Ok, $re) = @$case;
		my $ok = eval { save_mdir($dir, $mf, \%O, { '' => 1 }, \%O,
			$Ok, prog => 'test'); 1; };
		like($ok ? '' : $@, $re, "refused: $re");
		is(join(',', map { content("$dir/$_") } sort keys %O), "1\n,2\n,3\n",
			'... and nothing is changed');
	}
}

# The results of the make file and the sidecar map, and a file that
# no map names.
{
	open my $fh, '>', "$dir/stray" or die "$dir/stray: $!";
	close $fh or die "$dir/stray: $!";
	my @res = save_mdir($dir, $mf, {}, {}, { n => 'new' }, { '' => 1 });
	is("@res", '1 0', 'a changed make file is updated, the same sidecar map not');
	@res = save_mdir($dir, $mf, {}, {}, { n => 'new' }, { '' => 1 });
	is("@res", '0 0', 'unchanged maps are not updated');
	@res = save_mdir($dir, $mf, { n => 'new' }, { '' => 1 },
		{ n => 'new' }, {});
	is("@res", '0 -1', 'an empty sidecar map is removed');
	@res = save_mdir($dir, $mf, { n => 'new' }, {},
		{ n => 'new' }, {});
	is("@res", '0 0', '... and stays away');
	is(-e "$dir/stray" ? 1 : 0, 1, 'a file that no map names stays');
	# The old sidecar map on disk names the alias that the caller no
	# longer passes, as after a reset of the sidecar map.
	my @report;
	save_mdir($dir, $mf, {}, {}, { n => 'new' }, { n => '1,bunny' });
	save_mdir($dir, $mf, {}, {}, { n => 'new' }, { n => 1 },
		report => sub { push @report, [ @_ ]; });
	is_deeply(\@report, [ [ 'bunny', -1 ], [ 'n', 2 ] ],
		'the file of an alias in the old sidecar map is removed');
	is(-e "$dir/bunny" ? 1 : 0, 0, '... and is gone');
	# A file that only the root flag of the old sidecar map turned on.
	@report = ();
	save_mdir($dir, $mf, {}, {}, { n => 'new', 'w/x' => 1 }, { '' => 1 });
	save_mdir($dir, $mf, {}, {}, { n => 'new', 'w/x' => 1 }, { n => 1 },
		report => sub { push @report, [ @_ ]; });
	is_deeply(\@report, [ [ 'w/x', -1 ], [ 'w/', -1 ], [ 'n', 0 ] ],
		'a file that a parent flag in the old sidecar map turned on is removed');
	is(-e "$dir/w" ? 1 : 0, 0, '... and so is its directory');
	# B has no file.  Its path stands in for b on a file system that
	# ignores case, where removing it would remove the file of b.
	my %O = ( b => 'y', B => 'z' );
	save_mdir($dir, $mf, {}, {}, \%O, { b => 1 });
	# Append, so that where case is ignored the file of b keeps its value.
	open $fh, '>>', "$dir/B" or die "$dir/B: $!";
	close $fh or die "$dir/B: $!";
	@report = ();
	save_mdir($dir, $mf, \%O, { b => 1 }, \%O, { b => 1 },
		report => sub { push @report, [ @_ ]; });
	is_deeply(\@report, [ [ 'b', 0 ] ], 'the path of a name without a file is left alone');
	is(-e "$dir/B" ? 1 : 0, 1, '... and the file there stays');
}

# A malformed record and a lock that the caller holds.
{
	my $ok = eval { save_mdir($dir, $mf, {}, {}, { a => 1 },
		{ a => '1,' }, prog => 'test'); 1; };
	like($ok ? '' : $@, qr/\Atest: sidecar .1,. should be 0, 1, or empty/,
		'a record with an empty alias is refused');
	ok(-f "$dir.lck", 'the lock file is next to the directory');
	my $lock = lock_mdir($dir);
	$ok = eval {
		local $SIG{ALRM} = sub { die "deadlock\n"; };
		alarm 10;
		save_mdir($dir, $mf, {}, {}, { a => 'x' }, { '' => 1 },
			lock => $lock);
		alarm 0;
		1;
	};
	is($ok ? '' : $@, '', 'save_mdir uses the lock that the caller holds');
	is(content("$dir/a"), "x\n", '... and writes');
	close $lock;
	hold_lock($dir, 1, sub {
		my $shared = lock_mdir($dir, shared => 1);
		ok($shared, 'shared locks overlap');
		close $shared;
		$ok = eval { save_mdir($dir, $mf, {}, {}, { a => 'y' }, { '' => 1 },
			prog => 'test'); 1; };
		like($ok ? '' : $@, qr/\Atest: cannot lock file .*another process holds a lock/,
			'a writer does not wait for a reader');
		is(content("$dir/a"), "x\n", '... and changes nothing');
	});
	hold_lock($dir, 0, sub {
		$ok = eval { lock_mdir($dir, prog => 'test'); 1; };
		like($ok ? '' : $@, qr/another process holds a lock/,
			'a writer does not wait for a writer');
	});
}

sub _win32_quote
{
	my ($s) = @_;
	return $s unless $s eq '' || $s =~ /[ \t\n\x0b"]/;
	$s =~ s/(\\*)"/$1$1\\"/g;
	$s =~ s/(\\+)\z/$1$1/;
	qq("$s");
}

# Hold lock_mdir($path, shared => $shared) in a child process while $code
# runs, since POSIX fcntl locks are per-process rather than per-handle.
sub hold_lock
{
	my ($path, $shared, $code) = @_;
	local $ENV{PERL5LIB} = join($Config::Config{path_sep},
		grep { !ref } @INC);
	my @cmd = ($^X, '-MRdKw::WwW::GenGenLib=lock_mdir', '-e',
		'local $| = 1; my $l = lock_mdir(shift, shared => shift); '
		. 'print "1\n"; my $x = <STDIN>;',
		$path, $shared ? 1 : 0);
	@cmd = ($cmd[0], map { _win32_quote($_) } @cmd[1..$#cmd])
		if $^O eq 'MSWin32';
	my $pid = open2(my $out, my $in, @cmd);
	my $ready = <$out>;
	defined $ready && $ready =~ /\A1\r?\n\z/ or do {
		close $in;
		close $out;
		waitpid $pid, 0;
		die "child failed to lock $path: status $?";
	};
	my $ok = eval { $code->(); 1; };
	my $err = $@;
	# On Windows the child may inherit a write handle and never see EOF.
	print {$in} "release\n" or die "cannot release lock holder: $!";
	close $in;
	close $out;
	waitpid $pid, 0;
	$ok or die $err;
}
