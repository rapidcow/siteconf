package RdKw::WwW::SiteConf::Builder::Bmake;

use 5.008;
use strict;
use warnings;

use version 0.9913;
our $VERSION = '0.03_00';
$VERSION = version->parse( $VERSION );

use RdKw::WwW::SiteConf::Builder::Make ();
our @ISA = qw( RdKw::WwW::SiteConf::Builder::Make );

=head1 NAME

WwW::SiteConf::Builder::Bmake - bmake Makefile backend for siteconf

=head1 SYNOPSIS

    $siteconf->generate('bmake');   # siteconf -g -G bmake

=head1 DESCRIPTION

The very Makefile of L<RdKw::WwW::SiteConf::Builder::Make>, for bmake
(the make of NetBSD, and of FreeBSD as C<make>).  Make already writes
what bmake reads: it names files as bmake can (bmake reads a dependency
line twice, so that not even C<$$> is a C<$>).  So this is that
Makefile, without C<.POSIX:>, and the printed build command uses
C<bmake>.

=head1 METHODS

Those of L<RdKw::WwW::SiteConf::Builder::Make/Methods>, which change
with siteconf too.

=cut

# bmake is not POSIX here: no .POSIX:, and it takes -C.
sub _posix { 0; }

1;

=head1 SEE ALSO

L<RdKw::WwW::SiteConf::Builder>, L<RdKw::WwW::SiteConf/generate>.

=cut
