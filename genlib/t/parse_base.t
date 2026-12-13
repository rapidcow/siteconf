#!perl
#
# t/parse_base.t - MY/*.mk, HAVE/NEED/WANT headers, base_url, TT2 stash

use utf8;
use 5.006;
use strict;
use warnings;
use Test::More tests => 30;

use File::Temp qw( tempdir );

use RdKw::WwW::GenLib qw( parse_base );

# --- parse_base
{
	my %O = (site_url => 'https://example.test/x/?y#z', base_url => '');
	ok(eval { parse_base(@O{qw( site_url base_url )}); 1; }, 'inherits path') or diag $@;
	is($O{base_url}, '/x/', 'base_url inherited');
	is($O{site_url}, 'https://example.test', 'site_url is host only');
	ok(!ref $O{site_url}, 'site_url is a plain string');

	%O = (site_url => 'https://example.test/x/', base_url => '/y/');
	ok(!eval { parse_base(@O{qw( site_url base_url )}); 1; }, 'path in site_url vs. base_url');
	%O = (site_url => 'example.test', base_url => '/');
	ok(!eval { parse_base(@O{qw( site_url base_url )}); 1; }, 'no scheme');
	%O = (site_url => 'gemini://example.test', base_url => '/');
	ok(eval { parse_base(@O{qw( site_url base_url )}); 1; }, 'non-www scheme') or diag $@;
	is($O{site_url}, 'gemini://example.test', 'non-www site_url');
	%O = (base_url => '');
	ok(!eval { parse_base(@O{qw( site_url base_url )}); 1; }, 'missing site_url');
	like($@, qr/\Aparse_base: missing site_url\n\z/, 'default prog');
	%O = ();
	ok(!eval { parse_base(@O{qw( site_url base_url )}); 1; }, 'missing site_url and base_url');
	like($@, qr/missing site_url/, '... complains of site_url');
	%O = (base_url => '/~me/');
	ok(eval { parse_base(@O{qw( site_url base_url )}); 1; }, 'base_url alone') or diag $@;
	is_deeply([ @O{qw( site_url base_url )} ], [ undef, '/~me/' ], '... leaves site_url undef');
	%O = (base_url => '~me/');
	ok(!eval { parse_base(@O{qw( site_url base_url )}); 1; }, 'base_url alone is checked');
	like($@, qr/must begin with a slash/, '... for its leading slash');
	%O = ();
	eval { parse_base(@O{qw( site_url base_url )}, prog => 'E'); 1; };
	like($@, qr/\AE: [^\n]*\n\z/, 'prog supplies the error prefix');

	my ($site, $base) = ('https://example.test/x/', undef);
	ok(eval { parse_base($site, $base); 1; }, 'scalars, base_url undef') or diag $@;
	is_deeply([ $site, $base ], [ 'https://example.test', '/x/' ],
		'both arguments are replaced');
	my @args = ('https://example.test', '/', prog => 'P');
	parse_base(@args);
	is_deeply(\@args, [ 'https://example.test', '/', prog => 'P' ],
		'options are left alone');

	# A base_url of `/' is a path like any other.
	($site, $base) = ('https://example.test/x/', '/');
	like(eval { parse_base($site, $base); 1; } ? '' : $@,
		qr/inconsistent with base_url/, 'base_url / with another path in site_url: fails');
	($site, $base) = ('https://example.test/', '/');
	ok(eval { parse_base($site, $base); 1; }, 'base_url / with the path / in site_url')
		or diag $@;
	($site, $base) = ('https://example.test', '/~me/');
	ok(eval { parse_base($site, $base); 1; }, 'site_url without a path takes any base_url')
		or diag $@;
	is($base, '/~me/', '... as it is');
	($site, $base) = ('https://example.test', '');
	like(eval { parse_base($site, $base); 1; } ? '' : $@,
		qr/cannot be inferred/, 'an empty base_url, and no path to infer it from: fails');
	($site, $base) = ('https://example.test', '/~me');
	like(eval { parse_base($site, $base); 1; } ? '' : $@,
		qr/lacks a trailing slash/, 'base_url without a trailing slash: fails');

	# An empty site_url: links are relative to the origin.
	($site, $base) = ('', '/path/to/stuff/');
	ok(eval { parse_base($site, $base); 1; }, 'an empty site_url') or diag $@;
	is_deeply([ $site, $base ], [ '', '/path/to/stuff/' ], '... stays empty');
	($site, $base) = ('', undef);
	like(eval { parse_base($site, $base); 1; } ? '' : $@,
		qr/cannot be inferred/, '... but needs a base_url');
	($site, $base) = ('/path/to/stuff/', undef);
	like(eval { parse_base($site, $base); 1; } ? '' : $@,
		qr/no URI scheme/, 'a site_url that is a path: fails');
}
