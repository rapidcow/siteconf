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
use File::Copy qw( copy );
use File::Find qw( find );
use File::Path qw( mkpath );
use File::Spec;
use File::Temp qw( tempdir );
use TestPaths qw( project_root script_path perl5lib );
use Tools qw( make_cmd );

use Exporter ();
our @ISA = qw( Exporter );
our @EXPORT = qw( run slurp lines );
our @EXPORT_OK = ( @EXPORT, qw( capture ) );

# List-form piped open (`-|') was not implemented on MSWin32 before Perl 5.22.
use constant CAN_PIPE_LIST => $^O ne 'MSWin32' || $] >= 5.022;

my $dir;	# (removed when we exit)
my $cwd = Cwd::getcwd();

# File::Temp before 0.23 cannot remove the directory we
# are standing in; our END runs before its cleanup, so
# step out of $dir for it.
END {
	chdir $cwd;
}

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
	find({ no_chdir => 1, wanted => sub {
		my $to = File::Spec->catfile($dir, File::Spec->abs2rel($_, $fixture));
		if (-d) {
			mkpath($to);
		}
		else {
			copy($_, $to) or die "copy $_: $!";
		}
	} }, $fixture);
	chdir $dir or die;
	$script;
}

# `make' or the value of $MAKE (see Tools), if it can run a makefile at all.
# Do not use `make -v', since not mean version universally!
# (In bmake, `make -v unix' prints the variable ${unix}.)
sub make
{
	my $make = make_cmd();
	my $null = File::Spec->devnull;
	system("printf 'all:\\n' | $make -f - >$null 2>&1") == 0
		and return $make;

	# In case a non-POSIX make read `-f -' as open("<", "-")
	# literally, try harder.
	$dir = tempdir(CLEANUP => 1);
	my $mk = File::Spec->catfile($dir, 'tmp.mk');
	open my $fh, '>', $mk or die;
	print $fh "all:\n" or die;
	close $fh or die;
	my $ok = system("$make -f '$mk' >$null 2>&1") == 0;
	$ok or plan skip_all => "no make";
	$make;
}

# Quote an argument for CommandLineToArgvW on MSWin32; Perl's Win32
# spawner does not escape embedded double quotes.
sub _win32_quote
{
	my ($s) = @_;
	return $s unless $s eq '' || $s =~ /[ \t\n\x0b"]/;
	$s =~ s/(\\*)"/$1$1\\"/g;
	$s =~ s/(\\+)\z/$1$1/;
	return qq("$s");
}

# Run @cmd without a shell and return its output, setting $?.
# An optional leading hashref accepts dir (working directory),
# env (environment overrides), stderr (true to merge standard error
# into the returned output, or a scalar reference to capture it
# separately), and raw (true to read in binary mode).
sub capture
{
	my $opt = ref $_[0] eq 'HASH' ? shift : {};
	my @cmd = @_;
	if ($^O eq 'MSWin32' && @cmd > 1) {
		@cmd = ($cmd[0], map { _win32_quote($_) } @cmd[1..$#cmd]);
	}

	my $cwd;
	if (defined $opt->{dir}) {
		$cwd = Cwd::getcwd();
		chdir $opt->{dir} or die "$opt->{dir}: $!";
	}
	local @ENV{keys %{ $opt->{env} }} = values %{ $opt->{env} }
		if $opt->{env} && %{ $opt->{env} };

	my ($err_dir, $err_file, $save_err);
	if (ref $opt->{stderr} eq 'SCALAR') {
		$err_dir = tempdir(CLEANUP => 1);
		$err_file = File::Spec->catfile($err_dir, 'err');
		open $save_err, '>&', \*STDERR or die "dup STDERR: $!";
		if (!open STDERR, '>', $err_file) {
			my $e = $!;
			close $save_err;
			chdir $cwd if defined $cwd;
			die "$err_file: $e";
		}
	}

	my ($ph, $pid);
	my $ok = eval {
		if (!ref $opt->{stderr} && $opt->{stderr}) {
			require IPC::Open3;
			$pid = IPC::Open3::open3(my $in, $ph, '', @cmd);
			close $in;
		} elsif (CAN_PIPE_LIST()) {
			# Failed exec warns in addition to setting $!.
			# Since we use die, the warning can be silenced.
			no warnings 'exec';
			open $ph, '-|', @cmd or die "$cmd[0]: $!";
		} else {
			require IPC::Open2;
			$pid = IPC::Open2::open2($ph, my $in, @cmd);
			close $in;
		}
		1;
	};
	my $err = $@;
	if (defined $save_err) {
		open STDERR, '>&', $save_err or die "restore STDERR: $!";
		close $save_err;
	}
	if (defined $cwd) {
		chdir $cwd or die "$cwd: $!";
	}
	die $err unless $ok;

	if ($opt->{raw}) {
		binmode $ph;
	} elsif ($^O eq 'MSWin32') {
		# IPC::Open2 on MSWin32 before 5.22 leaves the pipe handle in binary mode.
		binmode $ph, ':crlf';
	}
	my $out = do { local $/; <$ph>; };
	close $ph;
	waitpid $pid, 0 if defined $pid;
	if (defined $err_file) {
		my $status = $?;
		open my $efh, '<', $err_file or die "$err_file: $!";
		binmode $efh if $opt->{raw};
		${ $opt->{stderr} } = do { local $/; <$efh>; };
		close $efh;
		$? = $status;
	}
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
