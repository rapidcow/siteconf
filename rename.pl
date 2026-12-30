#!/usr/bin/env perl
# $Id: rename.pl 2026-12-08 00:25:52 -0600 claude $
# usage: perl rename.pl [-n] < rebase.txt
#
# Run this inside the notes checkout, where each note is a file named
# by the last 38 digits of its commit hash, in a directory named by the
# first two.  For every such file, rewrite each commit hash mentioned
# in its contents, then move the file itself if its own commit was
# rewritten.  -n only reports what would happen.

use 5.010;
use strict;
use warnings;

my $dry = @ARGV && $ARGV[0] eq '-n';

my %REPLACE;
while (<STDIN>) {
	$REPLACE{$1} = $2 if /^REPLACE ([0-9a-f]{40}) WITH ([0-9a-f]{40})$/;
}
die "no REPLACE lines on stdin; did you forget < rebase.txt?\n" unless %REPLACE;

opendir my $dh, '.' or die "opendir: $!\n";
my @dirs = sort grep { /\A[0-9a-f]{2}\z/ && -d } readdir $dh;
closedir $dh;

my @files;
foreach my $dir (@dirs) {
	opendir my $dh, $dir or die "opendir $dir: $!\n";
	push @files, map "$dir/$_",
		sort grep { /\A[0-9a-f]{38}\z/ && -f "$dir/$_" } readdir $dh;
	closedir $dh;
}

foreach my $path (@files) {
	(my $name = $path) =~ s{/}{};

	open my $in, '<:raw', $path or die "$path: $!\n";
	my $content = do { local $/; <$in> };
	close $in;
	$content //= '';

	my $count = 0;
	(my $new = $content) =~ s{(?<![0-9a-f])([0-9a-f]{40})(?![0-9a-f])}{
		exists $REPLACE{$1} ? do { $count++; $REPLACE{$1} } : $1
	}ge;

	my $hash = $REPLACE{$name} // $name;
	my $target = substr($hash, 0, 2) . '/' . substr($hash, 2);
	die "$path: $target already exists\n" if $target ne $path && -e $target;

	say "$path: $count hash(es) updated",
		($target ne $path ? ", moved to $target" : ".");
	next if $dry;

	if ($new ne $content) {
		open my $out, '>:raw', $path or die "$path: $!\n";
		print { $out } $new or die "$path: write: $!\n";
		close $out or die "$path: close: $!\n";
	}
	if ($target ne $path) {
		my $dir = substr $hash, 0, 2;
		-d $dir or mkdir $dir or die "mkdir $dir: $!\n";
		rename $path, $target or die "rename $path: $!\n";
		# Leave the old directory alone while other notes remain.
		rmdir substr $name, 0, 2;
	}
}
