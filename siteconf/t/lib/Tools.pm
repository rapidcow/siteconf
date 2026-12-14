package Tools;
#
# t/lib/Tools.pm - locate the build tools used by tests.
# $MAKE, $BSD_MAKE, and $GNU_MAKE can override the
# executable paths.  t/00-load.t reports the selected
# tools.
#
use strict;
use warnings;

use Config;
use Cwd qw( abs_path );
use File::Spec;

use Exporter ();
our @ISA = qw( Exporter );
our @EXPORT_OK = qw( which describe make_cmd bmake_cmd gmake_since );

# Where a command (its first word) is: there, if it has a `/'; or else
# the first in $PATH.  undef if it is nowhere.
sub which
{
	my ($cmd) = @_;
	my ($word) = split ' ', $cmd;
	defined $word or return undef;
	return _executable($word) if $word =~ m!/!;
	for my $dir (File::Spec->path) {
		my $path = _executable(File::Spec->catfile(length $dir ? $dir : '.', $word));
		return $path if defined $path;
	}
	undef;
}

# The executable file at $path, which is tried as it is and then with
# $Config{_exe} appended.  $Config{_exe} is `.exe' on MSWin32 and empty
# on Unix.  undef if neither is one.
sub _executable
{
	my ($path) = @_;
	foreach ($path, length $Config{_exe} ? "$path$Config{_exe}" : ()) {
		return $_ if -f && -x _;
	}
	undef;
}

# A line of diag: where the command is (and what file, if that is a
# link), and the first line of the output of `cmd @version', if asked
sub describe
{
	my ($label, $cmd, @version) = @_;
	defined $cmd or return "$label: none";
	my $path = which($cmd);
	defined $path or return "$label: $cmd: not found";
	my $line = "$label: $path";
	my $real = abs_path($path);
	$line .= " -> $real" if -l $path && defined $real;
	if (@version) {
		my $null = File::Spec->devnull;
		my ($v) = split /\n/, `$cmd @version 2>$null`;
		$line .= " ($v)" if defined $v && length $v;
	}
	$line;
}

# The value of $MAKE; or else the first of `make' and $Config{make} that
# which finds; or else `make'.  $Config{make} is the make that this perl
# was built with, such as gmake or dmake on MSWin32.
sub make_cmd
{
	return $ENV{MAKE} if $ENV{MAKE};
	foreach ('make', $Config{make}) {
		return $_ if defined && length && defined which($_);
	}
	'make';
}

# `bmake', or the value of $BSD_MAKE
sub bmake_cmd { $ENV{BSD_MAKE} || 'bmake'; }

# The first GNU make at least as new as major.minor:
# the value of $GNU_MAKE, `gmake', or `make'.  undef
# if GNU make cannot be located.  On MSWin32, GNU make
# runs recipes with cmd.exe unless sh is in $PATH, and
# the tests need a POSIX sh, so it is also undef there.
sub gmake_since
{
	my ($major, $minor) = @_;
	$^O eq 'MSWin32' && !defined which('sh') and return undef;
	my $null = File::Spec->devnull;
	# (...)[0] is a slice a test due to lack of a $ sigil.
	scalar +(grep {
		my $v = `$_ --version 2>$null`;
		$v =~ /\AGNU Make (\d+)\.(\d+)/ && ($1 > $major || $1 == $major && $2 >= $minor);
	} grep { defined } $ENV{GNU_MAKE}, 'gmake', 'make')[0];
}

1;
