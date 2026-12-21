#!perl
#
# t/order.t - the order of the names of a redo-ifchange

use strict;
use warnings;
use Test::More tests => 4;
use RdKw::WwW::SiteConf::Builder::Redo;

my $class = 'RdKw::WwW::SiteConf::Builder::Redo';

# page needs tmp, which needs a; b needs nothing.  JdeBP's redo would
# make `a' twice if a redo-ifchange named it after `tmp'.
my $true = [ [ [ text => 'true', 'x' ] ] ];
my $plan = {
	prog => 'test', args => [], D => { e => '.ok' }, dirs => [],
	order => [ qw( a b tmp page ) ],
	node => {
		a => { bpath => 'site/a', deps => [ 'in/a' ], recipe => $true },
		b => { bpath => 'site/b', deps => [ 'in/b' ], recipe => $true },
		tmp => { bpath => 'site/tmp', deps => [ 'site/a', 'in/t' ],
			kids => [ 'a' ], recipe => $true },
		page => { bpath => 'site/page', deps => [ 'site/tmp', 'in/p', 'site/b', 'site/a' ],
			kids => [ qw( tmp b a ) ], recipe => $true },
	},
};

# ifchange returns the names of the redo-ifchange of the .do `do', for
# the default goal (all.do) of `files'.
sub ifchange
{
	my ($do, @files) = @_;
	local $plan->{goals} = [ { name => 'all', default => ',', files => \@files } ];
	my %f = map { ($_->[0], $_->[1]) } $class->emit($plan, 'all.do');
	($f{$do} =~ /^redo-ifchange (.*)$/m)[0];
}

is(ifchange('all.do', qw( page a tmp )), '"$d"site/a "$d"site/tmp "$d"site/page',
	'a goal names each file after the files of its list that it takes to make it');
is(ifchange('site/page.do', qw( page )), '"$d"in/p "$d"site/b "$d"site/a "$d"site/tmp',
	'... and so does a target, with each name as early as that allows');
is(ifchange('all.do', qw( page a )), '"$d"site/a "$d"site/page',
	'... also for a file it takes by way of one that is not in the list');
is(ifchange('all.do', qw( b a tmp page )), '"$d"site/b "$d"site/a "$d"site/tmp "$d"site/page',
	'a list that is in that order already keeps it');
