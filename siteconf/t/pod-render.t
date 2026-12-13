#!perl
#
# t/pod-render.t - run the rewrite() example of Render.pod
# the way a reader would: copy the verbatim block and close
# it over the renderer's %O and option names.
#
# This test is optional, since it is documentation only.

use strict;
use warnings;
use Test::More;
use File::Spec;
use FindBin;

sub slurp
{
	local $/;
	open my $fh, '<', shift or return;
	defined (my $doc = <$fh>) or do {
		local $!;
		close $fh;
		return;
	};
	close $fh or return;
	$doc;
}

my $pod = File::Spec->catfile($FindBin::Bin, File::Spec->updir,
	split '/', 'lib/RdKw/WwW/SiteConf/Render.pod');

my $doc;
unless (defined ($doc = slurp($pod))) {
	my $eaugh = "cannot slurp $pod: $!";
	$!{ENOENT} && !$ENV{AUTHOR_TESTING}
		? plan skip_all => $eaugh
		: die $eaugh . "\n";
}

my ($code) = ($doc =~ m{^    (sub rewrite\n.*?^    \})$}ms)
	or die "rewrite example not found in $pod\n";
$code =~ s/^    //gm;

# The lexicals the example closes over, as the stock renderer
# declares them.
my %O;
my ($site_url, $base_url);
my $rewrite = eval "$code; \\&rewrite";
defined $rewrite or die "rewrite example does not compile: $@\n";

my @web = (
	# [uri, rewritten]
	['usage.html',        'usage'],
	['../usage.html',     '../usage'],
	['../index.html',     '..'],
	['our/index.html',    'our/'],
	['/index.html',       '/'],
	['foo/../index.html', 'foo/..'],
	['../../index.html',  '../..'],
	# A root-level page linking the root index collapses to ".".
	['index.html',        '.'],
	# No .html stripped: left alone.
	['/base/',            '/base/'],
	['',                  ''],
);

my @file = (
	['usage.html',    'usage.html'],
	['../index.html', '../index.html'],
);

plan tests => 1 + @web + @file + 2;

unlike($code, qr/\(\?<[=!]/, 'the example uses no lookbehind');

$O{$site_url = 'www/site_url'} = 'https://example.org';
for my $case (@web) {
	my ($uri, $want) = @$case;
	is($rewrite->($uri), $want, "rewrite('$uri')");
}

$O{$site_url} = 'file:///home/me/public_html';
for my $case (@file) {
	my ($uri, $want) = @$case;
	is($rewrite->($uri), $want, "file: rewrite('$uri')");
}

# Without a site_url, nothing is rewritten, and nothing warns.
$O{$site_url} = undef;
{
	my @warn;
	local $SIG{__WARN__} = sub { push @warn, @_ };
	is($rewrite->('usage.html'), 'usage.html', 'undef site_url: rewrite(\'usage.html\')');
	is_deeply(\@warn, [], '... without a warning');
}
