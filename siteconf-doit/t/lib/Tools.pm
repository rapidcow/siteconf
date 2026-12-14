package Tools;
#
# t/lib/Tools.pm - locate the build tools used by tests.
# $PY_DOIT can override the executable paths.
# t/00-load.t reports the selected tools.
#
use strict;
use warnings;

use Config;
use Cwd qw( abs_path );
use Data::Dumper ();
use File::Spec;
use Test::Builder;

use Exporter ();
our @ISA = qw( Exporter );
our @EXPORT_OK = qw( which describe doit_cmd fs_bytes fs_surprise );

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

# `doit', or the value of $PY_DOIT
sub doit_cmd { $ENV{PY_DOIT} || 'doit'; }

# A string as Perl writes it, "quoted"
sub pq
{
	my ($s) = @_;
	Data::Dumper->new([$s])->Terse(1)->Indent(0)->Useqq(1)->Dump();
}

# The bytes that Perl hands the file system for the name `name', a string
# of characters: its UTF-8, except on MSWin32.  There, Perl calls the
# ANSI functions of Windows, which read a name in the ANSI code page,
# while sh, Python, and Go name files in UTF-16.  undef if the code page
# cannot represent the name.
sub fs_bytes
{
	my ($name) = @_;
	if ($^O eq 'MSWin32') {
		require Encode;
		require Win32;
		my $cp = Win32::GetACP();
		return eval {
			Encode::encode($cp == 65001 ? 'UTF-8' : "cp$cp", $name,
				Encode::FB_CROAK() | Encode::LEAVE_SRC())
		};
	}
	utf8::encode($name);
	$name;
}

# Does the file system (of a directory; the current one if not given)
# take these bytes for a name as they are, as we expect of it?  That
# is: a directory under a missing one of that name is ENOENT (and not
# EILSEQ, EINVAL, or another encoding error for the path); one
# of that name can be made, is listed under those very bytes (not
# normalized, nor folded), and can be removed again.  Returns what was
# surprising, or undef if nothing was; leaves nothing behind.
#
# This is about the file system, not the locale: pin filesys:UTF-8
# (or whatever the bytes are in), and ask this before a test that
# hands such a name to the file system.
sub fs_surprise
{
	# A name may hold a newline on purpose; its failed stat is expected.
	no warnings q(newline);
	my ($name, $dir) = @_;
	defined $dir or $dir = '.';
	my $path = File::Spec->catfile($dir, $name);
	return "@{[pq($name)]}: the name is already taken" if -e $path || -l $path;
	my $pathx = File::Spec->catfile($path, "x");
	if (mkdir $pathx) {
		rmdir $pathx; rmdir $path;
		return "@{[pq($name)]}: mkdir under a missing directory worked";
	}
	return "@{[pq($name)]}: mkdir under a missing directory: $! (expected ENOENT)"
		unless $!{ENOENT};
	return "@{[pq($name)]}: a failed mkdir made something" if -e $path || -l $path;
	mkdir $path or return "@{[pq($name)]}: mkdir: $!";
	my @found;
	if (opendir my $dh, $dir) {
		@found = grep { $_ eq $name } readdir $dh;
		closedir $dh;
	}
	Test::Builder->new->note(pq(\@found), " => ", pq($dir), " ", pq($name));
	rmdir $path or return "@{[pq($name)]}: rmdir: $!";
	return "@{[pq($name)]}: the name is not listed as it was given" unless @found == 1;
	return "@{[pq($name)]}: rmdir left something" if -e $path || -l $path;
	undef;
}


1;
