package E2E;
#
# t/lib/E2E.pm - what t/e2e-*.t have in common: a copy of t/fixture/web
# in a directory of its own, which we stand in, and a built siteconf.
#
use 5.008;
use strict;
use warnings;
use Test::More;

use Cwd ();
use File::Temp qw( tempdir );
use TestPaths qw( project_root script_path perl5lib );
use Tools qw( make_cmd );

use Exporter ();
our @ISA = qw( Exporter );
our @EXPORT = qw( run slurp lines );
our @EXPORT_OK = ( @EXPORT, qw( capture ) );

# List-form piped open (`-|') was not implemented on MSWin32 before Perl 5.22.
use constant CAN_PIPE_LIST => $^O ne 'MSWin32' || $] >= 5.022;

my $dir;	# (it is removed when we are)

# Skips the test file unless all is well; otherwise returns the
# path to our siteconf, having cd'd to the copy of the fixture.
sub setup
{
	for my $m (qw( Template RdKw::WwW::GenLib )) {
		eval "require $m; 1" or plan skip_all => "$m is not installed";
	}

	my $root = project_root();
	my $script = script_path();
	my $fixture = "$root/t/fixture/web";
	# Whatever lets us load our modules lets the children do so
	$ENV{PERL5LIB} = perl5lib();

	$dir = tempdir(CLEANUP => 1);
	system('cp', '-R', "$fixture/.", $dir) == 0 or die "cp: $?";
	chdir $dir or die;
	$script;
}

# `make' or the value of $MAKE (see Tools), if it can run a makefile at all.
# Do not use `make -v', since not mean version universally!
# (In bmake, `make -v unix' prints the variable ${unix}.)
sub make
{
	my $make = make_cmd();
	system("printf 'all:\\n' | $make -f - >/dev/null 2>&1") == 0
		and return $make;

	# In case a non-POSIX make read `-f -' as open("<", "-")
	# literally, try harder.
	$dir = tempdir(CLEANUP => 1);
	my $mk = File::Spec->catfile($dir, 'tmp.mk');
	open my $fh, '>', $mk or die;
	print $fh "all:\n" or die;
	close $fh or die;
	my $ok = system("$make -f '$mk' >/dev/null 2>&1") == 0;
	$ok or plan skip_all => "no make";
	$make;
}

# Run @cmd without a shell and return its output, setting $?.
# An optional leading hashref accepts dir (working directory),
# env (environment overrides), stderr (true to merge standard error
# into the returned output), and raw (true to read in binary mode).
sub capture
{
	my $opt = ref $_[0] eq 'HASH' ? shift : {};
	my @cmd = @_;

	my $cwd;
	if (defined $opt->{dir}) {
		$cwd = Cwd::getcwd();
		chdir $opt->{dir} or die "$opt->{dir}: $!";
	}
	local @ENV{keys %{ $opt->{env} }} = values %{ $opt->{env} }
		if $opt->{env} && %{ $opt->{env} };

	my ($ph, $pid);
	my $ok = eval {
		if ($opt->{stderr}) {
			require IPC::Open3;
			$pid = IPC::Open3::open3(my $in, $ph, '', @cmd);
			close $in;
		} elsif (CAN_PIPE_LIST()) {
			open $ph, '-|', @cmd or die "$cmd[0]: $!";
		} else {
			require IPC::Open2;
			$pid = IPC::Open2::open2($ph, my $in, @cmd);
			close $in;
		}
		1;
	};
	my $err = $@;
	if (defined $cwd) {
		chdir $cwd or die "$cwd: $!";
	}
	die $err unless $ok;

	binmode $ph if $opt->{raw};
	my $out = do { local $/; <$ph>; };
	close $ph;
	waitpid $pid, 0 if defined $pid;
	$out;
}

sub run
{
	my ($desc, @cmd) = @_;
	my $out = capture({ stderr => 1 }, @cmd);
	my $ok = ok($? == 0, $desc);
	diag $out unless $ok;
	$out;
}

# The header of a source: C<lines(HAVE => [...], NEED => [...], WANT => [...])>
sub lines
{
	my (%what) = @_;
	my @sb;
	push @sb, "#\n";
	foreach my $what (qw( HAVE NEED WANT JUST-NEED JUST-WANT )) {
		foreach (@{ $what{$what} || [] }) {
			push @sb, "# $what: $_\n";
		}
	}
	join "", @sb;
}

sub slurp { open my $fh, '<:utf8', $_[0] or return; local $/; <$fh>; }

# the end: out of the directory that is about to go
sub done
{
	chdir '/';
	done_testing;
}

1;
