package Tools;
#
# t/lib/Tools.pm - locate the build tools used by tests.
# $MAKE, $BSD_MAKE, and $GNU_MAKE can override the
# executable paths.  t/00-load.t reports the selected
# tools.
#
use strict;
use warnings;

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
	return -f $word && -x _ ? $word : undef if $word =~ m!/!;
	for my $dir (File::Spec->path) {
		my $path = File::Spec->catfile(length $dir ? $dir : '.', $word);
		return $path if -f $path && -x _;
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
		my ($v) = split /\n/, `$cmd @version 2>/dev/null`;
		$line .= " ($v)" if defined $v && length $v;
	}
	$line;
}

# `make', or the value of $MAKE
sub make_cmd { $ENV{MAKE} || 'make'; }

# `bmake', or the value of $BSD_MAKE
sub bmake_cmd { $ENV{BSD_MAKE} || 'bmake'; }

# The first GNU make at least as new as major.minor:
# the value of $GNU_MAKE, `gmake', or `make'.  undef
# if GNU make cannot be located.
sub gmake_since
{
	my ($major, $minor) = @_;
	# (...)[0] is a slice a test due to lack of a $ sigil.
	scalar +(grep {
		my $v = `$_ --version 2>/dev/null`;
		$v =~ /\AGNU Make (\d+)\.(\d+)/ && ($1 > $major || $1 == $major && $2 >= $minor);
	} grep { defined } $ENV{GNU_MAKE}, 'gmake', 'make')[0];
}

1;
