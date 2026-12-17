#!perl
#
# t/e2e-make.t - siteconf -i, ./configure, siteconf -g, make; on t/fixture/web
# (and, since nothing about it is particular to make, the diagnostics)

use strict;
use warnings;
use Test::More;
use FindBin;
use lib "$FindBin::Bin/lib";
use E2E qw( run slurp lines capture );
use TestDiag qw( fold );
use TestPaths qw( executable );

use Config;
use Cwd ();
use File::Find;
use File::Path qw( make_path );
use File::Spec;
use File::Temp qw( tempdir );

my $script = E2E::setup();
my $make = E2E::make();

plan tests => 69;

run('siteconf -i', $^X, $script, qw( -i -P web -Owww.site_url=https://example.test/ -SB=build
	-MRdKw::WwW::GenLib=0 ));
ok(executable('configure'), 'configure is executable');
my $text = slurp('configure');
my $again = do { run('siteconf -i again', $^X, $script,
	qw( -i -P web -Owww.site_url=https://example.test/ -SB=build
	-MRdKw::WwW::GenLib=0 -o configure.2 ));
	slurp('configure.2'); };
is($again, $text, 'configure is generated deterministically');

# a missing Template (not core) is reported by configure, not later
{
	my $stub = tempdir(CLEANUP => 1);
	open my $fh, '>', "$stub/Template.pm" or die;
	print $fh "die 'not here';\n1;\n";
	close $fh;
	local $ENV{PERL5LIB} = "${stub}$Config{path_sep}$ENV{PERL5LIB}";
	my $out = capture({ stderr => 1 }, $^X, './configure');
	isnt($?, 0, 'configure without Template fails');
	like($out, qr/E: failed to load Template: not here.*\nE: 1 module missing/, '... and reports the error');
}
# a Template that lacks a module of its own is not reported as missing
{
	my $stub = tempdir(CLEANUP => 1);
	open my $fh, '>', "$stub/Template.pm" or die;
	print $fh "use RdKw::Nope::Dep;\n1;\n";
	close $fh;
	local $ENV{PERL5LIB} = "${stub}$Config{path_sep}$ENV{PERL5LIB}";
	my $out = capture({ stderr => 1 }, $^X, './configure');
	isnt($?, 0, 'configure with a broken Template fails');
	like($out, qr/E: failed to load Template: Can't locate RdKw\/Nope\/Dep\.pm in \@INC/, '... and reports the module that Template lacks');
}

mkdir 'build' or die "mkdir: $!";
like(run('./configure', $^X, './configure'), qr/Wrote (?:`MY\/config\.mk'|MY\/config\.mk)/, 'configure');
my $quiet = run('./configure again', $^X, './configure');
unlike($quiet, qr/Wrote|Updated|Removed/, 'reconfiguring changes nothing');
like(slurp('build/MY/config.mk'), qr/^A=\t\.\.$/m, 'A seen from build');
like(slurp('build/MY/option.mk'), qr/^www.site_url=\thttps:\/\/example\.test$/m, 'O');
unlike(slurp('build/MY/option.mk'), qr/^[abAB]=/m, 'O has no D');

# A is seen from where configure is run, not from where it lives
{
	my $src = Cwd::getcwd();
	my $other = tempdir(CLEANUP => 1);
	mkdir "$src/$_" or die "mkdir $_: $!" for qw( build-da build-cwd build-rel );
	system('cp', 'configure', "$other/configure") == 0 or die "cp: $?";
	run('configure -DA', $^X, "$other/configure", '-q', "-DA=$src", '-DB=build-da');
	like(slurp("$src/build-da/MY/config.mk"), qr/^A=\t\Q$src\E$/m, 'absolute -DA is recorded as is');
	ok(!-e "$other/MY" && !-e "$other/build-da", '-DA: nothing made next to that configure');
	run('elsewhere/configure', $^X, "$other/configure", '-q', '-DB=build-cwd');
	ok(-f "$src/build-cwd/MY/config.mk", 'default A is the current directory');
	ok(!-e "$other/build-cwd", '... not where configure is');
	chdir $other or die;
	run('configure -DA relative', $^X, './configure', '-q', '-DA=' . File::Spec->abs2rel($src), '-DB=build-rel');
	chdir $src or die;
	ok(-f "$src/build-rel/MY/config.mk", 'relative -DA is seen from the current directory');
	like(slurp("$src/build-rel/MY/config.mk"), qr/^A=\t\.\.$/m, '... and recorded as seen from build');
	my $abs = tempdir(CLEANUP => 1);
	run('configure -DB absolute', $^X, './configure', '-q', "-DA=$src", "-DB=$abs");
	like(slurp("$abs/MY/config.mk"), qr/^B=\t\Q$abs\E$/m, 'absolute -DB is recorded as is');
	like(slurp("$abs/MY/config.mk"), qr/^A=\t\Q$src\E$/m, '... and so is absolute -DA');
}

my $err = run('siteconf -g', $^X, $script, qw( -g -G make -B build -Sclean=clean -t all -t basic ));
like(fold($err), qr/WANTs `extra\/index\.html' \(in MANIFEST line \d+\), but cannot be made/, 'WANT with a missing need is dropped');
like(fold($err), qr/WANTs `ghost\.html' \(in MANIFEST line \d+\), but cannot be made/, 'WANT without a rule is dropped');
unlike(slurp('build/Makefile'), qr/^include\b/m, 'the Makefile includes nothing: it contains all expanded values');
like(slurp('build/MY/MANIFEST'), qr/\A.*^MAKE all\n\tNEED index\.html\n\tNEED sub\/index\.html\n\tNEED robots\.txt\n/ms,
	'MY/MANIFEST');
like(slurp('build/MY/MANIFEST'), qr/^MAKE basic\n(?:.*\n)*?\tNEED sub\/index\.html/m, 'WANT that can be had is kept');
# (what was dropped is a comment, and so is not listed: only what is made)
my $listed = run('siteconf -l, of what was resolved', $^X, $script,
	qw( -l -B /dev/null -F build/MY/MANIFEST -t all ));
is($listed, join('', map { "$_\n" } (slurp('build/MY/MANIFEST') =~ /^MAKE all\n((?:[#\t].*\n)*)/m)[0] =~ /^\tNEED (\S+)$/mg),
	'... is what it NEEDs');
unlike($listed, qr/extra\/index\.html|ghost\.html/, '... and not what was dropped');
unlike($err = run('siteconf make (alias)', $^X, $script, qw( make -B build -Sclean=clean -t all -t basic )),
	qr/Wrote|Updated|Removed/, 'regenerating changes nothing');

run('make basic', $make, '-C', 'build', 'basic');
ok(-f 'build/site/sub/index.html', 'basic: sub built');
ok(!-e 'build/site/robots.txt', 'basic: only the subset');
ok(-f 'build/site/style.css', 'basic: and what index.html needs from ${b}');
like(slurp('build/site/sub/index.html'), qr/path=sub\/index\.html/, 'path');
like(slurp('build/site/sub/index.html'),
	qr/rel="canonical" href="https:\/\/example\.test\/sub\/index\.html"/, 'locate from path');
like(slurp('build/site/index.html'), qr/out=site .*site=https:\/\/example\.test/s, 'D and O');
like(slurp('build/site/sub/index.html'), qr/href="\.\.\/index\.html"/, 'locate');

run('make (default goal)', $make, '-C', 'build');
ok(-f 'build/site/robots.txt', 'all');
my $nothing = run('make again', $make, '-C', 'build');
# GNU make reports the dependency cycle; bmake produces no output.
# In either case, no recipe should run.
unlike($nothing, qr/\brender\b|\bcp\b|\bmkdir\b/, 'incremental');

# an option changes => the pages are rendered anew; a definition is not.
sleep 1;
run('reconfigure', $^X, './configure', '-Owww.site_url=https://other.test/');
run('make after -O', $make, '-C', 'build');
like(slurp('build/site/index.html'), qr/other\.test/, 'options reach the pages');

run('make clean', $make, '-C', 'build', 'clean');
ok(!-e 'build/site/index.html', 'clean');

# a NEED that cannot be had is fatal
open my $fh, '>>', 'MANIFEST' or die;
print $fh "MAKE broken\n\tNEED ghost.html\n\tNEED extra/index.html\n";
close $fh;
my $bad = capture({ stderr => 1 }, $^X, $script, qw( -g -q -B build -t broken ));
isnt($?, 0, 'NEED of the missing is fatal');
like($bad, qr/goal `broken' NEEDs `ghost\.html'.*\n(?:.*\n)*?.*goal `broken' NEEDs `extra\/index\.html'.*\n(?:.*\n)*?.*2 problems/,
	'all problems are reported at once');

# b = `.': the build dir is the target tree, the root is above it, and
# MY goes in the build dir and nowhere else
{
# <top>/etc/nginx is the root (A) with sites-maker/ in it, where we are;
# the build dir (B) is sites-available/, and sites/ (a) is made into it (b = .)
my $top = tempdir(CLEANUP => 1);
my $A = "$top/etc/nginx";
my @conf = qw( ubuntu/www.conf ubuntu/ns1.conf rpi/default.conf );
make_path("$A/sites-maker", "$A/sites-available",
	map { (my $fn = $_) =~ s{/[^/]*\z}{}; "$A/sites/$fn"; } @conf);
sub put
{
	my ($file, $text) = @_;
	open my $fh, '>', $file or die "$file: $!";
	print $fh $text;
	close $fh or die;
}
put("$A/sites/$_", lines(HAVE => ["\${A}/\${a}/$_"], NEED => ['${A}/render']) . "server $_\n") for @conf;
put("$A/render", <<'EOF');
open my $in, '<', "sites/$ARGV[0]" or die "$ARGV[0]: $!";
open my $out, '>', $ARGV[1] or die "$ARGV[1]: $!";
print $out "rendered: $_" while <$in>;
EOF
put("$A/sites-maker/MANIFEST", "MAKE all\n" . join '', map { "\tNEED $_\n" } @conf);
put("$A/sites-maker/Makefile.in", join(' ', @conf) . ": \${A}/render\n"
	. "\tcd \${A:Q} && \${^X:Q} render \${\@:Q} \${B:Q}/\${b:Q}/\${\@:Q}\n");
chdir "$A/sites-maker" or die;

run('siteconf -i', $^X, $script, qw( -i -q -SA=.. -SB=sites-available -Sa=sites -Sb=.
	-DR=sites-maker/Makefile.in -DF=sites-maker/MANIFEST ));
run('./configure', $^X, './configure', '-q');
run('siteconf -g', $^X, $script, qw( -g -q -G make -B ../sites-available ));

like(slurp("$A/sites-available/MY/config.mk"), qr/^b=\t\.$/m, 'b is the build dir');
my @my;
find({ wanted => sub { push @my, $File::Find::name if -d && m{/MY\z} }, no_chdir => 1 }, $top);
# File::Find on MSWin32 writes `/' where $top has `\'.
is_deeply([ map { File::Spec->canonpath($_) } @my ],
	[ File::Spec->canonpath("$A/sites-available/MY") ], 'MY is made in the build dir and nowhere else');
ok(!-e "$A/MY" && !-e "$top/etc/MY" && !-e "$A/sites-maker/MY", '... not above it, not here');

run('make', $make, '-C', "$A/sites-available");
for my $f (@conf) {
	like(slurp("$A/sites-available/$f"), qr/^rendered: server \Q$f\E$/m, "b = `.': $f made");
}
my $nothing = run('make again', $make, '-C', "$A/sites-available");
unlike($nothing, qr/\brender\b|\bcp\b|\bmkdir\b/, '... and not made again');
}

E2E::done();
