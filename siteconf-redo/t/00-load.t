#!perl
#
# t/00-load.t - basic load

use 5.008;
use strict;
use warnings;
use Test::More tests => 2;
use Config ();
use FindBin;
use lib "$FindBin::Bin/lib";
use Tools qw( which describe redo_bin redo_sh sh_runs );

BEGIN { use_ok('RdKw::WwW::SiteConf::Builder::Redo') or BAIL_OUT; }
ok(eval { RdKw::WwW::SiteConf::Builder->VERSION('0.03_00'); 1; }, 'RdKw::WwW::SiteConf::Builder 0.03_00 or later')
	or diag($@);
diag( "Testing RdKw::WwW::SiteConf::Builder::Redo $RdKw::WwW::SiteConf::Builder::Redo::VERSION, Perl $], $^X" );
# The programs that t/e2e-redo.t runs: redo, and what a .do runs.
my ($redo, $dir) = redo_bin();
diag( defined $redo ? describe('redo ($REDO)', $redo) : "redo: $dir" );
diag( describe('redo-ifchange ($REDO_IFCHANGE)', 'redo-ifchange') ) if defined $redo;
# The #! of a .do: the kernel finds its first word.  Whether it runs
# checks more than the file location: on Termux, exec finds /usr/bin/env, as
# termux-exec redirects, but stat does not.
my $sh = redo_sh();
my $label = 'sh ($REDO_SH)';
diag( !sh_runs($sh) ? "$label: $sh: does not run (exec fails)"
	: defined which($sh) ? describe($label, $sh) . ($sh =~ /\s/ ? ", as in: $sh" : q())
	: "$label: $sh: exec ok (though stat fails)" );
