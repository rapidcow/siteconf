#!/usr/bin/env perl

use strict;
use warnings;

use Config;
use File::Basename;
use File::Spec;
use FindBin;
use Getopt::Long;

my @modules = qw(
	codesets
	gengenlib
	genlib
	siteconf
	siteconf-l10n
	siteconf-doit
	siteconf-ninja
	siteconf-redo
	siteconf-task
	template-provider
	textdomain
);

my $Me = basename($0);
my $usage = "usage: $Me [-s SHELL]\n";
my $shell;

my $sep = $Config{ path_sep };

my %shellstyle = (
	bourne => \&export_bourne,
	cmd => \&export_cmd,
	csh => \&export_csh,
	fish => \&export_fish,
	powershell => \&export_powershell,
);

Getopt::Long::Configure(qw( require_order ));
GetOptions("s=s" => \$shell) or die $usage;

if (@ARGV) {
	my %env = prepend_path( PERL5LIB => get_inc() );
	$ENV{$_} = join($sep, @{ $env{$_} }) for keys %env;
	# On MSWin32, exec starts the program and exits at once, so the caller
	# would lose the exit status and could run ahead of the program.
	if ($^O eq 'MSWin32') {
		system @ARGV;
		$? == -1 and die "$Me: $ARGV[0]: $!\n";
		exit($? >> 8);
	}
	exec { $ARGV[0] } @ARGV;
	exit $!;
}

unless (defined $shell) {
	$shell = guess_shell() or die "$Me: could not infer your shell.  Override with -s SHELL.\n";
}

unless (exists $shellstyle{$shell}) {
	die "$Me: Shell type \`$shell' is not implemented.\n";
}

print $shellstyle{$shell}->(
	prepend_path(
		PERL5LIB => get_inc(),
	),
);

sub get_inc
{
	map { (
		File::Spec->rel2abs(File::Spec->catdir($_, "blib", "lib"), $FindBin::Bin),
#		File::Spec->rel2abs(File::Spec->catfile($_, "lib"), $FindBin::Bin),
	) } @modules;
}

# Partially adopted from local/lib.pm, guess_shelltype()
sub guess_shell
{
	my $shell_bin;

	if (defined $ENV{SHELL} && length $ENV{SHELL}) {
		($shell_bin) = ($ENV{SHELL} =~ /([\w.]+)$/);
	} elsif ($^O eq 'MSWin32') {
		if (defined $ENV{PROMPT} && length $ENV{PROMPT}
			&& defined $ENV{COMSPEC} && length $ENV{COMSPEC}) {
			($shell_bin) = ($ENV{COMSPEC} =~ /([\w.]+)$/);
		} elsif (!defined $ENV{PROMPT} || !length $ENV{PROMPT}) {
			$shell_bin = 'powershell.exe';
		}
	}

	defined $shell_bin or return;

	for ($shell_bin) {
		return (
			/csh$/i ? 'csh'
			: /fish$/i ? 'fish'
			: /^(?:cmd|4nt)(?:\.exe)?$/i ? 'cmd'
			: /^command(?:\.com)?$/i ? 'cmd'
			: /^(?:powershell|pwsh)(?:\.exe)?$/i ? 'powershell'
			: 'bourne'
		);
	}
}

sub prepend_path
{
	my ($name, @value) = @_;
	my %iHaz;
	my @path;
	if (defined $ENV{$name}) {
		push @path, grep { length && !$iHaz{$_}++ } split( /\Q${sep}\E/, $ENV{$name} );
	}
	unshift @path, grep { length && !$iHaz{$_}++ } @value;
	( $name => \@path );
}

sub export_bourne
{
	my $buf = '';
	while (my ($name, $values) = splice (@_, 0, 2)) {
		(my $value = join( $sep, @$values )) =~ s/(["\\\$!`])/\\$1/g;
		$buf .= qq[export $name="$value";\n];
	}
	$buf;
}

sub export_csh
{
	my $buf = '';
	while (my ($name, $values) = splice (@_, 0, 2)) {
		(my $value = join( $sep, @$values )) =~ s/(["\\\$!`])/\\$1/g;
		$buf .= qq[setenv $name "$value";\n];
	}
	$buf;
}

sub export_fish
{
	my $buf = '';
	while (my ($name, $values) = splice (@_, 0, 2)) {
		(my $value = join( $sep, @$values )) =~ s/(["\\\$!])/\\$1/g;
		$buf .= qq[set -x $name "$value";\n];
	}
	$buf;
}

sub export_cmd
{
	my $buf = '';
	while (my ($name, $values) = splice (@_, 0, 2)) {
		my $value = join( $sep, @$values );
		$buf .= qq[set "$name=$value"\n];
	}
	$buf;
}

sub export_powershell
{
	my $buf = '';
	while (my ($name, $values) = splice (@_, 0, 2)) {
		(my $value = join( $sep, @$values )) =~ s/'/''/g;
		$buf .= qq[\$env:$name = '$value';\n];
	}
	$buf;
}
