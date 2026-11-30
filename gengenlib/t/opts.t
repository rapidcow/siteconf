#!perl
#
# t/option.t - command-line option parsing

use 5.008;
use strict;
use warnings;
use Test::More;  # plan TODO

use RdKw::WwW::GenGenLib qw( parse_opts write_mdir );

{
	# -Owww@ -Owww/base_url!=/ -Owww/site_url=...
	my %Od = ( 'www/base_url' => '/',
	           'www/site_url' => 'http://example.org' );
	my %OK = ( 'www' => 1, 'www/base_url' => 0 );
	my %spec = ();
	my (%O, %Ok);
	parse_opts(\%O, \%Ok, "www!", "O", \%Od, \%OK, spec => \%spec);
	is_deeply(\%O, {}, '%O: www unset');
	is_deeply(\%Ok, { 'www' => 0 }, '%Ok: www !');
	is_deeply(\%spec, { 'www' => [ 0, undef ] }, '%spec: www ! unset');
}

done_testing;
