#!perl
#
# t/00-load.t - basic load

use 5.008;
use strict;
use warnings;
use Test::More tests => 10;
use FindBin;
use lib "$FindBin::Bin/lib";
use Tools qw( describe make_cmd bmake_cmd gmake_since );

BEGIN {
	my @module = qw(
		RdKw::WwW::SiteConf
		RdKw::WwW::SiteConf::App
		RdKw::WwW::SiteConf::Builder
		RdKw::WwW::SiteConf::Builder::Bmake
		RdKw::WwW::SiteConf::Builder::Gmake
		RdKw::WwW::SiteConf::Builder::Make
		RdKw::WwW::SiteConf::Makefile
		RdKw::WwW::SiteConf::Manifest
		RdKw::WwW::SiteConf::Misc
		RdKw::WwW::SiteConf::Modifiers
	);
	foreach my $module (@module) {
		use_ok( $module ) or BAIL_OUT;
	}
}
diag( "Testing RdKw::WwW::SiteConf $RdKw::WwW::SiteConf::VERSION, Perl $], $^X" );
# The programs that t/e2e-*.t run:
diag( describe('make ($MAKE)', make_cmd()) );
diag( describe('BSD make ($BSD_MAKE)', bmake_cmd()) );
diag( describe('GNU make ($GNU_MAKE)', gmake_since(0, 0), q(--version)) );
