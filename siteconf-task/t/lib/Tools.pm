package Tools;
#
# t/lib/Tools.pm - locate the build tools used by tests.
# $GO_TASK can override the executable paths.
# t/00-load.t reports the selected tools.
#
use strict;
use warnings;

use Exporter ();
our @ISA = qw( Exporter );
our @EXPORT_OK = qw( which describe task_check task_cmd task_works );

use Config;
use Cwd qw( abs_path getcwd );
use File::Spec;
use File::Temp qw( tempdir );
use Test::Builder;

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

# The value of $GO_TASK; or else `go-task' (as Arch Linux names it), if it
# is in $PATH; or else `task'.  (This is Go Task, not Taskwarrior.)
sub task_cmd { $ENV{GO_TASK} || (which('go-task') ? 'go-task' : 'task'); }

# Whether $cmd is Go Task: in an empty directory, it runs a Taskfile
# whose task touches a file whose path is supplied by a variable, and the file is there.
# Taskwarrior is also `task'; for it, TASKRC and TASKDATA are in the
# empty directory, and stdin is the null device, so that it cannot read or
# change the user's tasks, or ask to make a .taskrc.
sub task_works
{
	my ($cmd) = @_;
	$! = 0; $? = 0;
	defined which($cmd) or return;
	my $dir = tempdir(CLEANUP => 1);
	open my $fh, '>', "$dir/Taskfile.yml" or die "Taskfile.yml: $!";
	print $fh <<\taskfile;
version: '3'

vars:
  NAME: probe.ok

tasks:
  default:
    cmds:
      - touch "{{.NAME}}"
    silent: true
taskfile
	close $fh or die "Taskfile.yml: $!";
	local $ENV{TASKRC} = "$dir/taskrc";
	local $ENV{TASKDATA} = $dir;
	my $null = File::Spec->devnull;
	my $cwd = getcwd();
	chdir $dir or die "$dir: $!";
	system("$cmd <$null >$null 2>&1");
	chdir $cwd or die "$cwd: $!";
	$? == 0 && -f "$dir/probe.ok";
}

sub task_check
{
	my ($cmd) = @_;
	return 1 if task_works($cmd);
	my $tb = Test::Builder->new;
	my $itried = $cmd eq 'task' ? "" : " (tried: $cmd)";
	$tb->plan(skip_all => ($? == 0 ? "no task" : "wrong task") . $itried);
}

1;
