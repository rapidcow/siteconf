package E2E;
#
# t/lib/E2E.pm - capture standard output from a child process without a shell
#
use 5.008;
use strict;
use warnings;

use Exporter ();
our @ISA = qw( Exporter );
our @EXPORT_OK = qw( capture );

# List-form piped open (`-|') was not implemented on MSWin32 before Perl 5.22.
use constant CAN_PIPE_LIST => $^O ne 'MSWin32' || $] >= 5.022;

# Run @cmd without a shell and return its standard output, setting $?.
sub capture
{
	my (@cmd) = @_;
	if (CAN_PIPE_LIST()) {
		# Failed exec warns in addition to setting $!.
		# Since we use die, the warning can be silenced.
		no warnings 'exec';
		open my $ph, '-|', @cmd or die "$cmd[0]: $!";
		my $out = do { local $/; <$ph>; };
		close $ph;
		$out;
	} else {
		require IPC::Open2;
		my $pid = IPC::Open2::open2(my $out, my $in, @cmd);
		close $in;
		my $text = do { local $/; <$out>; };
		close $out;
		waitpid $pid, 0;
		$text;
	}
}

1;
