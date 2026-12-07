#!perl
#
# t/e2e-ninja.t - siteconf -i, ./configure,
# siteconf -g -G ninja, ninja; on siteconf's t/fixture/web

use strict;
use warnings;
use Test::More;
use FindBin;
use lib "$FindBin::Bin/lib";

use File::Spec;

use E2E;
use Tools qw( ninja_cmd );

# The rules in build.ninja are POSIX sh commands, and ninja on MSWin32
# runs each command without a shell.
plan skip_all => "build.ninja needs a POSIX sh" if $^O eq 'MSWin32';

my $script = E2E::setup();
my $ninja = ninja_cmd();
my $null = File::Spec->devnull;
system("$ninja --version >$null 2>&1") == 0 or plan skip_all => "no ninja";
plan tests => 13;

run('siteconf -i', $^X, $script, qw( -i -P web -Owww.site_url=https://example.test/ -SB=build -q
	-MRdKw::WwW::GenLib=0 ));
mkdir 'build' or die "mkdir: $!";
run('./configure', $^X, './configure', '-q');

run('siteconf -g -G ninja', $^X, $script, qw( -g -q -G ninja -B build -t all -t basic ));
run('ninja basic', $ninja, '-C', 'build', 'basic');
ok(-f 'build/site/sub/index.html', 'ninja basic: sub built');
ok(!-e 'build/site/robots.txt', 'ninja basic: only the subset');
like(slurp('build/site/sub/index.html'), qr/path=sub\/index\.html/, 'ninja: path');
like(run('ninja again', $ninja, '-C', 'build', 'basic'), qr/no work to do/, 'ninja: incremental');
run('ninja (default goal)', $ninja, '-C', 'build');
ok(-f 'build/site/robots.txt', 'ninja all');
run('ninja -t clean', $ninja, '-C', 'build', '-t', 'clean');
ok(!-e 'build/site/index.html', 'ninja clean');

E2E::done();
