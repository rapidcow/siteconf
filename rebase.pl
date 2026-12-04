#!/usr/bin/env perl

use 5.010;
use strict;
use warnings;

use Data::Dumper;
use Fcntl qw(:seek);
use IPC::Open2;

use constant DEBUG => 0;

my %REPLACE;
my %futures;
my %parents;

$/ = "\012";
$Data::Dumper::Useqq = 1;

sub hash
{
	local ($., $!);
	my ($type, @content) = @_;
	my ($rdr, $wtr);
	if ($] < 5.006) {
		require Symbol;
		$rdr = Symbol::gensym();
		$wtr = Symbol::gensym();
	}
	my $pid = open2($rdr, $wtr, qw(git hash-object -t), $type, qw(-w --stdin));
	print { $wtr } @content or warn "hash-object: write pipe: $!\n";
	close $wtr or warn "hash-object: close pipe: $!\n";
	my $hash = <$rdr>;
	waitpid $pid, 0;
	$? == 0 or die "hash-object: died: wstat $? (code @{[$? >> 8]})\n";
	defined $hash or die "BUG: hash-object returned nothing";
	chomp $hash;
	return $hash,
}

foreach my $this (`git rev-list --all`) {
	chomp $this;
	my @parents;
	foreach (`git cat-file commit $this`) {
		next if /^ /;
		if (s/^parent //) {
			chomp;
			push @parents, $_;
		}
		last if /^$/;
	}
	foreach my $past (@parents) {
		push @{$futures{$past}}, $this;
		push @{$parents{$this}}, $past;
	}
}

# Commits whose author must be replaced; the timestamp stays.
my %AUTHOR = (
	'efa806bbbdd0e89818ac82fcd71ea5d42844235e' => 'Claude Opus 5.5 <claude@anthropic.com>',
	'57ded688905966789259ba8f28dc8e9b29a93251' => 'Claude Sonnet 5.5 <claude@anthropic.com>',
	'5026fbb6ae8233987134d27d54b3af51e4ec65fb' => 'Claude Opus 5.5 <claude@anthropic.com>',
);

my %refs = map { chomp; split } split /^/, <<MAP;
39be5e835b319be3efabf198995beb1b0118f178 refs/heads/master
68521cda12891a6150fe13425c2dfe89635344fd refs/tags/codesets/v0.00_00
479c53cf693472461288f6b2a761601f0ba2c4d8 refs/tags/gengenlib/v0.01_00
ac8aabb12318e7b43d74e5d3d5e63e4c1a660e9f refs/tags/genlib/v0.03_00
e2b9fee5b1da0771fc808553d89a641771c196a4 refs/tags/siteconf-doit/v0.03_00
b0c144d11cc8bb54b958688f941cd611b49d4ad4 refs/tags/siteconf-l10n/v0.03_00
aeea8c04b077cbf6d225ca8b02ca8c0805d8c515 refs/tags/siteconf-ninja/v0.03_00
f58122b5366b9327ef0b105556b1fe379b6c3804 refs/tags/siteconf-redo/v0.03_00
53a79268bfdd8ca72050c5bb7933bc7d1be72ea5 refs/tags/siteconf-task/v0.03_00
cb8575e267b65e3b963db87e9be9aa0b93bf079b refs/tags/siteconf/v0.03_00
7109cfe86547c56dd89b20c105c386c301a2ae72 refs/tags/template-provider/v0.00_00
7cc7896273dc8b75705afb56f8bff843412f7010 refs/tags/textdomain/v0.00_00
MAP
# Annotated tags are their own object (tagger/message/etc.) pointing
# at a commit via an "object" header, unlike branches and lightweight
# tags where the ref sha IS the commit sha.  `git cat-file commit`
# auto-dereferences tag objects, so if we naively ran the rewrite walk
# on a tag's own sha it would silently peel it down to the commit it
# points to and the tag object would just vanish.  Record which shas
# are tag objects, and which commit the walk should actually rewrite
# on their behalf, so we can reconstruct a proper tag object after
# (see rewrite_tag).
my (%is_tag, %peel);
foreach my $sha (keys %refs) {
	chomp(my $type = `git cat-file -t $sha`);
	if ($type eq 'tag') {
		$is_tag{$sha} = 1;
		chomp($peel{$sha} = `git rev-parse $sha^{commit}`);
	}
	else {
		$peel{$sha} = $sha;
	}
}
# A commit that mentions another commit by its full hash has to be
# rewritten after it, or the mention would keep the old hash (this
# can happen across branches, where neither is the other's ancestor).
# Treat each mention as one more edge next to the parent edges.
my %deps = map { $_ => [ @{$parents{$_}} ] } keys %parents;
{
	local $/ = "\0";
	my %mentions;
	foreach (`git log --all --format=%H%n%B%x00`) {
		chomp;
		s/\A\s+//;
		next unless length;
		my ($sha, $body) = split /\n/, $_, 2;
		$mentions{$sha} = $body // '';
	}
	foreach my $sha (sort keys %mentions) {
		my %seen;
		foreach (lc($mentions{$sha}) =~ /\b([0-9a-f]{40})\b/g) {
			next if $_ eq $sha || $seen{$_}++ || !exists $mentions{$_};
			push @{$deps{$sha}}, $_;
		}
	}
}
# Reverse topological sort
my @walk = reachable(\%deps, values %peel);

#
# Non-recursive version of:
#
# L ← Empty list that will contain the sorted nodes
# while exists nodes without a permanent mark do
#     select an unmarked node n
#     visit(n)
#
# function visit(node n)
#     if n has a permanent mark then
#         return
#     if n has a temporary mark then
#         stop   (graph has at least one cycle)
#
#     mark n with a temporary mark
#
#     for each node m with an edge from n to m do
#         visit(m)
#
#     mark n with a permanent mark
#     add n to head of L
#
# /* from https://en.wikipedia.org/wiki/Topological_sorting#Depth-first_search */
sub reachable
{
	my ($graph, @node) = @_;
	my (%count, @list);
	my (@paths, @stop);
	# Stack trace
	@paths = ([]) x @node;
	# Bunch of sentinels
	@stop = (!!0) x @node;
	while (@node) {
		my $node = pop @node;
		my $path = pop @paths;
		my $stop = pop @stop;
		my $count = \$count{$node};

		# @@@ corresponds to bottom half of visit()
		if ($stop) {
			# We've visited all children; STOP and return.
			push @list, $node;
			$$count = 2;
			next;
		}
		# @@@ corresponds to top half of visit()
		$$count ||= 0;
		if ($$count == 2) {
			# Ok?  So $node has been emitted.  No biggie,
			# though it would be unwise to walk this again.
			next;
		}
		if ($$count == 1) {
			# Once of the children from $node led us all
			# the way back to it; there is a cycle in the
			# graph and it cannot be topologically sorted.
			my @path;
			foreach (reverse @$path) {
				push @path, $_;
				last if $_ eq $node;
			}
			die "Cyclic graph eats its own tail at ",
			join ' => ', reverse $node, @path;
		}
		# $count is nil; this is a fresh node
		{
			# Make sure whoever gets here GETS it.  It'd
			# take a while anyways; the children would have
			# all been emitted in the next part of the stack.
			push @node, $node;
			push @paths, $path;
			push @stop, !!1;

			my @path = (@$path, $node);
			foreach (@{$graph->{$node} // []}) {
				push @node, $_;
				push @paths, \@path;
				push @stop, !!0;
			}
		}
	}
	@list;
}

# Maintain nodes in the current graph and the rebased graph
my ($this, $that);
my ($past, $last);

my $i = 1; foreach (@walk) {
	$this = $_;
	$that = $REPLACE{$this} // $this;
	print STDERR "WALK $_ ($i of @{[0+@walk]})\r" if -t STDERR;

	open my $tempfh, '+>', \(my $mem = "") or die "<:memory: error: $!";
	print { $tempfh } `git cat-file commit $that`;

	foreach my $past (@{$parents{$this} // []}) {
		if (($last = $REPLACE{$past} // $past) ne $past) {
			replace_header($tempfh, \$mem, "parent $past", "parent $last");
		}
	}

	seek $tempfh, 0, SEEK_SET;
	$. = 0;
	while (<$tempfh>) {
		chomp;
		last unless 1 .. /^$/;
		if (exists $AUTHOR{$this} && (my $new = $_) =~
			s{^author .+ <[^>]*> (\d+ [-+]\d{4})$}{author $AUTHOR{$this} $1})
		{
			replace_header($tempfh, \$mem, $_, $new);
			last;
		}
		if ((my $new = $_) =~
			s{^author Claude Opus 5\.5 \(Cloud\) <noreply\@anthropic\.com> }
			 {author Claude Opus 5.5 (Cloud) <claude\@anthropic.com> })
		{
			replace_header($tempfh, \$mem, $_, $new);
			last;
		}
	}

	my $content = get_all_content($tempfh);
	# Most contents remain untouched, so probably
	# do the check first to avoid pipe overhead...
	my $newbody = $content;
	# %REPLACE at the current instant should be just
	# right.  (If a commit was ever able to mention a
	# "future" commit, well.... let's just say, it
	# wouldn't be our job to panic over anyways. :x)
	while (my ($SK, $SV) = each %REPLACE) {
		$newbody =~ s/\Q$SK\E/$SV/ig;
	}
	unless ($newbody eq $content) {
		replace_content($tempfh, \$mem, $newbody);
	}

	seek $tempfh, 0, SEEK_SET;
	$that = hash commit => <$tempfh>;
	$REPLACE{$this} = $that;
} continue {
	$i += 1;
}
print STDERR "\n" if -t STDERR;

# Now that every commit has been rewritten, rebuild the annotated tag
# objects so they keep pointing at a tag (with their original tagger
# and message intact) instead of getting peeled down to a bare commit.
foreach my $sha (keys %refs) {
	rewrite_tag($sha) if $is_tag{$sha};
}

foreach (sort keys %REPLACE) {
	my ($this, $that) = ($_, $REPLACE{$_});
	if ($this ne $that) {
		print "REPLACE $this WITH $that\n";
	}
}
my @refs = sort {
	$a->[1] cmp $b->[1]
	|| $a->[0] cmp $b->[0]
} map [ $_ => $refs{$_} ], keys %refs;
foreach my $refv (@refs) {
	my ($sha, $ref) = @$refv;
	print $REPLACE{$sha}, " ", $ref, "\n";
}

sub replace_header
{
	local $.;
	my ($tempfh, $memptr, $spec, $line) = @_;
	chomp $line;
	seek $tempfh, 0, SEEK_SET;
	my @buffer;
	# Reset the input line counter.  Note that
	# simply unsetting $. is useless.
	$. = 0;
	while (<$tempfh>) {
		chomp (my $canon_line = $_);
		if (1 .. /^$/) {
			# If there is a space, consider it a full-line match.
			if ($spec =~ / /) {
				next unless $canon_line eq $spec;
			}
			else {
				# Must be a field name (and not any prefix!)
				next unless /\A\Q$spec\E ?/;
			}
			$_ = "$line$/";
		}
	}
	continue {
		push @buffer, $_;
	}
	$$memptr = '';
	seek $tempfh, 0, SEEK_SET;
	print { $tempfh } $_ for @buffer;
}

sub replace_content
{
	local $.;
	my ($tempfh, $memptr, @content) = @_;
	seek $tempfh, 0, SEEK_SET;
	my @buffer;
	$. = 0;
	while (<$tempfh>) {
		last unless 1 .. /^$/;
	}
	continue {
		push @buffer, $_;
	}
	push @buffer, @content;
	seek $tempfh, 0, SEEK_SET;
	$$memptr = '';
	print { $tempfh } $_ for @buffer;
}

sub get_all_content
{
	local $.;
	local $/ = $/;
	my ($tempfh) = @_;
	seek $tempfh, 0, SEEK_SET;
	$. = 0;
	my $content = '';
	while (<$tempfh>) {
		unless (1 .. /^$/) {
			$content .= $_;
			last;
		}
	}
	undef $/;
	my $morecontent = <$tempfh>;
	$content .= $morecontent if defined $morecontent;
	return $content;
}

sub rewrite_tag
{
	my ($sha) = @_;
	return $REPLACE{$sha} if exists $REPLACE{$sha};
	my @lines = `git cat-file tag $sha`;
	$lines[0] =~ /^object ([0-9a-f]{40})\n\z/
		or die "tag $sha: malformed object header: $lines[0]";
	my $old = $1;
	my $new = $REPLACE{$old};
	unless (defined $new) {
		# The tag points at another tag (or at something that
		# never showed up in the commit walk); recurse/fall back.
		chomp(my $type = `git cat-file -t $old`);
		$new = $type eq 'tag' ? rewrite_tag($old) : $old;
	}
	$lines[0] = "object $new\n";
	return $REPLACE{$sha} = hash tag => @lines;
}

sub get_committer_date
{
	local $.;
	local $/ = $/;
	my ($tempfh) = @_;
	seek $tempfh, 0, SEEK_SET;
	$. = 0;
	while (<$tempfh>) {
		last unless 1 .. /^$/;
		if (/^committer .+ <.*> ([0-9]+)/) {
			return $1;
		}
	}
	die "no committer date???";
}

