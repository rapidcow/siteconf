#!perl
#
# t/configure.t - configure script test

use strict;
use warnings;
use Test::More;
use FindBin;
use lib "$FindBin::Bin/lib";
use E2E qw( capture );
use TestPaths qw( script_path perl5lib fs_surprise );

use Cwd ();
use RdKw::WwW::SiteConf::Builder ();
use File::Temp qw( tempdir );

my $script = script_path();
eval { require File::ShareDir; 1; }
	or plan skip_all => 'File::ShareDir required, as by siteconf';
plan tests => 177;
local $ENV{PERL5LIB} = perl5lib();
my $tmp = tempdir(CLEANUP => 1);
chdir $tmp or die $!;

sub slurp { open my $fh, '<:encoding(UTF-8)', $_[0] or die "$_[0]: $!"; local $/; <$fh>; }

sub run {
	my $out = capture({ stderr => 1 }, $^X, @_);
	($? >> 8, $out);
}

my ($status, $out) = run($script, 'init');
is($status, 0, 'init') or diag $out;

($status, $out) = run('configure', '-q');
is($status, 0, 'no -DB') or diag $out;
ok(-d 'MY', 'in the source tree');

($status, $out) = run('configure', '-q', '-DB=out');
isnt($status, 0, 'a missing ${B} is an error') or diag $out;
like($out, qr/^E: cannot chdir to \$\{B\}/, 'reports the reason');
ok(!-e 'out', 'and made nothing');

($status, $out) = run('configure', '-q', '-DB=a/b/c');
isnt($status, 0, 'a missing nested ${B} is an error too');
like($out, qr/^E: cannot chdir to \$\{B\}/, 'reports the reason');
ok(!-e 'a', 'and made nothing');

# configure formats paths according to CodeSets: under
# diag ascii, what is not ASCII is \x{...} (the name is UTF-8 bytes).
# The file system code set is pinned, so that the locale cannot affect it;
# the file system itself still does, so ask it first.
SKIP: {
	my $why = fs_surprise("r\xc3\xa9");
	skip "file system: $why", 2 if defined $why;
	($status, $out) = run('configure', '-Cargv:UTF-8,stderr:UTF-8,diag:ascii,filesys:UTF-8', '-q', "-DB=r\xc3\xa9/x");
	isnt($status, 0, 'a missing ${B} is an error, even if it is not encodeable');
	like($out, qr/^E: cannot chdir .*/, '... formatted in ASCII under diag ascii');
}

($status, $out) = run('configure', '-q', '-DB=');
isnt($status, 0, 'an empty -DB is an error');
like($out, qr/^E: \$\{B\} may not be empty\.$/m, '... and reports the error');
($status, $out) = run('configure', '-q', '-Da=');
like($out, qr/^E: \$\{a\} may not be empty\.$/m, 'so is an empty -Da');
($status, $out) = run('configure', '-q', '--reset');
like($out, qr/Unknown option: reset/, '--reset is gone');

mkdir "$tmp/abs" or die "mkdir: $!";
($status, $out) = run('configure', "-DB=$tmp/abs");
is($status, 0, 'an absolute -DB') or diag $out;
# The `\' of a Windows path has it quoted, as configure quotes for sh.
my $abs = RdKw::WwW::SiteConf::Builder::shell_quote("$tmp/abs");
like($out, qr/^To generate build script, run: \S+ -g -B \Q$abs\E$/m,
	'... is told to the user as it was given');

($status, $out) = run('configure', '-q', '--mkpath');
isnt($status, 0, '--mkpath is gone');
like($out, qr/Unknown option: mkpath/, '... and is reported as unknown');

($status, $out) = run('configure', '-h');
unlike($out, qr/Use of uninit/, 'no warnings');
($status, $out) = run($script, 'init', '-o', 'help-cfg', '-Dx=', '-Oy=0');
is($status, 0, 'init with empty and zero defaults') or diag $out;
($status, $out) = run('help-cfg', '-h');
is($status, 0, 'configure -h with empty and zero defaults') or diag $out;
like($out, qr/^\s+-Dx\s+\(default: ""\)$/m, 'empty default is shown in -h');
like($out, qr/^\s+-Oy\s+\(default: 0\)$/m, 'zero default is shown in -h');
like($out, qr/^\s+-h\s+This help message \(alias: --help, -\?\)$/m,
	'undef default is hidden in -h');

# -M with the version of the perl that runs us: configure uses it, and runs.
{
	my $n = 0;
	foreach my $want ($], sprintf('%vd', $^V), sprintf('v%vd', $^V)) {
		$n++;
		($status, $out) = run($script, 'init', '-o', "perl-$n", "-M$want");
		is($status, 0, "init -M$want") or diag $out;
		like(slurp("perl-$n"), qr/^use \Q$want\E;$/m, "... configure uses $want");
		($status, $out) = run("perl-$n", '-q');
		is($status, 0, "... and runs under perl $want") or diag $out;
	}
	# A perl that is one minor version later is too new for us.
	my ($rev, $ver) = split /\./, sprintf('%vd', $^V);
	my $next = sprintf 'v%d.%d.0', $rev, $ver + 1;
	($status, $out) = run($script, 'init', '-o', 'perl-next', "-M$next");
	is($status, 0, "init -M$next") or diag $out;
	($status, $out) = run('perl-next', '-q');
	isnt($status, 0, "... configure fails under perl $^V");
	like($out, qr/\Q$next\E required/, '... and says which perl it needs');
}

# --- c, the cache: -Dc, then -Sc, then temp
sub cof {
	my ($dir) = @_;
	open my $fh, '<', "$dir/MY/config.mk" or return "(no config.mk)";
	local $/; my $t = <$fh>;
	$t =~ /^c=\t(.*)$/m ? $1 : '(absent)';
}
{
	mkdir 'cc' or die; my $here = Cwd::getcwd();
	chdir 'cc' or die;
	($status, $out) = run($script, 'init');
	is($status, 0, 'init for c') or diag $out;
	run('configure', '-q');
	is(cof('.'), 'temp', 'c is always written, and is temp by default');
	run('configure', '-q', '-Db=pub');
	is(cof('.'), 'temp', '... whatever b is');
	run('configure', '-q', '-Dc=cache');
	is(cof('.'), 'cache', '-Dc');
	run('configure', '-q', '-Dc');
	is(cof('.'), 'temp', '-Dc alone is the default again');
	($status, $out) = run('configure', '-q', '-Dc=/abs');
	isnt($status, 0, 'c is relative');
	like($out, qr/\$\{c\} must be a relative path/, '... and reports the error');
	foreach my $k (qw( b c )) {
		foreach my $v ('..', 'x/../..') {
			($status, $out) = run('configure', '-q', "-D$k=$v");
			isnt($status, 0, "-D$k=$v is refused");
			like($out, qr/\$\{$k\} may not climb out of the build directory/,
				'... and reports the error');
		}
	}

	chdir $here or die; mkdir 'cs' or die; chdir 'cs' or die;
	($status, $out) = run($script, 'init', '-Sc=scache');
	is($status, 0, '-Sc is allowed') or diag $out;
	run('configure', '-q', '-Db=q');
	is(cof('.'), 'scache', '-Sc is the default');
	run('configure', '-q', '-Dc=dd');
	is(cof('.'), 'dd', '-Dc over -Sc');
	($status, $out) = run($script, 'init', '-f', '-Sc=/abs');
	isnt($status, 0, '-Sc is relative too');
	foreach my $k (qw( b c )) {
		($status, $out) = run($script, 'init', '-f', "-S$k=x/../..");
		isnt($status, 0, "-S$k=x/../.. is refused");
		like($out, qr/-S$k may not climb out of the build directory/, '... and reports the error');
	}
	($status, $out) = run($script, 'init', '-f', '-Sc=');
	like($out, qr/-Sc may not be empty/, '-Sc may not be empty');
	chdir $here or die;
}

# --- ${A} and ${B} come from the command line alone, in order; the
# rest is applied to what ${B}/MY has saved
{
	my $here = Cwd::getcwd();
	mkdir 'two' or die; chdir 'two' or die;
	mkdir $_ or die for qw( b1 b2 );
	($status, $out) = run($script, 'init', '-SB=b1');
	is($status, 0, 'init (two passes)') or diag $out;
	run('configure', '-q', '-DB=b2', '-Dx=1');
	ok(-f 'b2/MY/config.mk' && !-e 'b1/MY', '-DB picks the build directory');
	($status, $out) = run('configure', '-q', '-DB=b2', '-D', '', '-Dy=2');
	is($status, 0, 'a root reset after -DB') or diag $out;
	ok(-f 'b1/MY/config.mk', '... resets ${B} to its default, too');
	run('configure', '-q', '-Dz=3', '-DB=b2');
	like(slurp('b2/MY/config.mk'), qr/^x=\t1$/m, '-DB after -D: saved values are kept');
	like(slurp('b2/MY/config.mk'), qr/^z=\t3$/m, '... and new ones added');
	run('configure', '-q', '-DB=b2', '-Dx');
	unlike(slurp('b2/MY/config.mk'), qr/^x=/m, '-Dx alone removes a saved x without a default');
	chdir $here or die;
}

# --- sidecars: MY/config.km and MY/option.km, and MY/var and MY/opt
{
	my $here = Cwd::getcwd();
	mkdir 'side' or die; chdir 'side' or die;
	($status, $out) = run($script, 'init', '-Dbin.python@=python3', '-Owww@', '-Odirty!');
	is($status, 0, 'init with sidecars') or diag $out;
	($status, $out) = run('configure', '-Owww.title=T', '-Odirty.x=1');
	is($status, 0, 'configure with sidecars') or diag $out;
	is(slurp('MY/var/bin/python'), "python3\n", 'a selected definition has a file');
	is(slurp('MY/opt/www/title'), "T\n", 'a selected option has a file');
	ok(!-e 'MY/opt/dirty', '... and the rest has none');
	like($out, qr/^Wrote `?MY\/opt\/www\/title'?$/m, '... which is reported');
	is(slurp('MY/option.km'), "www=\t1\ndirty=\t0\n", 'MY/option.km starts from the defaults');
	like($out, qr/^Wrote `?MY\/option\.km'?$/m, '... which is reported');
	($status, $out) = run('configure', '-Owww!', '-Odirty.x@');
	ok(!-e 'MY/opt/www', 'a sidecar turned off removes the files');
	like($out, qr/^Removed `?MY\/opt\/www\/title'?$/m, '... which is reported');
	like($out, qr/^Removed `?MY\/opt\/www\/'?$/m, '... and so is the directory');
	is(slurp('MY/opt/dirty/x'), "1\n", '... and one turned on writes them');
	is(slurp('MY/option.km'), "www=\t0\ndirty=\t0\ndirty.x=\t1\n",
		'MY/option.km has every record');
	like($out, qr/^Updated `?MY\/option\.km'?$/m, '... which is reported');
	unlink 'MY/option.km' or die $!;
	run('configure', '-q');
	is(slurp('MY/opt/www/title'), "T\n", 'without MY/option.km, the defaults');
	is(slurp('MY/option.km'), "www=\t1\ndirty=\t0\n", '... and MY/option.km has them');
	is(slurp('MY/opt/dirty/x'), "1\n", '... but no saved map names the old file, so it stays');
	unlink 'MY/opt/dirty/x' or die $!;
	rmdir 'MY/opt/dirty' or die $!;

	# An alias moves the file of a name, relative to MY/opt.
	($status, $out) = run('configure', '-Owww.title{heading}');
	is($status, 0, 'configure with an alias') or diag $out;
	is(slurp('MY/opt/heading'), "T\n", 'the alias names the file');
	ok(!-e 'MY/opt/www', '... and the old file is removed');
	is(slurp('MY/option.km'), "www=\t1\nwww.title=\t,heading\ndirty=\t0\n",
		'MY/option.km has the alias');
	like($out, qr/^Updated `?MY\/option\.km'?$/m, '... which is reported');
	($status, $out) = run('configure');
	unlike($out, qr/option\.km/, 'an unchanged MY/option.km is not reported');
	($status, $out) = run('configure', '-Owww!');
	ok(!-e 'MY/opt/heading', 'a parent flag turns the aliased file off');
	is(slurp('MY/option.km'), "www=\t0\nwww.title=\t,heading\ndirty=\t0\n",
		'... and keeps the alias');
	like($out, qr/^Updated `?MY\/option\.km'?$/m, '... which is reported');
	($status, $out) = run('configure', '-O~', '-Owww.title{}');
	is(slurp('MY/opt/www/title'), "T\n", 'a reset of the sidecars restores the default');
	ok(!-e 'MY/opt/heading', '... and removes the rest');
	is(slurp('MY/option.km'), "www=\t1\ndirty=\t0\n", '... and MY/option.km has the defaults');
	like($out, qr/^Updated `?MY\/option\.km'?$/m, '... which is reported');
	($status, $out) = run('configure', '-q', '-O{x}');
	isnt($status, 0, 'the root has no alias');
	like($out, qr/cannot assign alias to the root name/, '... and says so');

	# A root value reset does not read the old values.  A saved map is
	# reported only if its text changes, and a file that no one knew
	# about stays.
	open my $fh, '>', 'MY/opt/stray' or die "MY/opt/stray: $!";
	close $fh or die "MY/opt/stray: $!";
	run('configure', '-q', '-O', '', '-Odirty.y@=1');
	($status, $out) = run('configure', '-D', '', '-O', '', '-Odirty.y@=1');
	is($status, 0, 'a root value reset') or diag $out;
	unlike($out, qr/\.mk/, '... does not report unchanged saved maps');
	ok(-e 'MY/opt/stray', '... and leaves a file that no one knew about');
	is(slurp('MY/opt/dirty/y'), "1\n", '... and keeps the new files');
	chdir $here or die;
}

# A root replacement must not parse the saved map it discards.
{
	my $here = Cwd::getcwd();
	mkdir 'reset' or die; chdir 'reset' or die;
	($status, $out) = run($script, 'init');
	is($status, 0, 'init for unreadable saved maps') or diag $out;
	foreach my $case (
		[ D => 'config.mk', '' ], [ O => 'option.mk', '' ],
		[ D => 'config.km', '~' ], [ O => 'option.km', '~' ],
	) {
		my ($kind, $name, $reset) = @$case;
		run('configure', '-q');
		my $file = "MY/$name";
		open my $fh, '>', $file or die "$file: $!";
		print {$fh} "missing equals sign\n";
		close $fh or die "$file: $!";
		($status, $out) = run('configure', '-q');
		isnt($status, 0, "$file cannot be parsed without a reset");
		my ($before, $after) = ($name =~ /\.mk\z/)
			? ('before=1', 'after=2') : ('before@', 'after!');
		($status, $out) = run('configure', '-q', "-$kind$before",
			"-$kind", $reset, "-$kind$after");
		is($status, 0, "-$kind '$reset' skips reading $file") or diag $out;
		my $saved = slurp($file);
		unlike($saved, qr/^before=/m, "$file discards arguments before the reset");
		like($saved, qr/^after=\t[02]$/m, "$file keeps arguments after the reset");
	}
	# A root flag keeps the aliases under it, so it reads the saved map.
	foreach my $case ([ D => 'config.km', '@' ], [ O => 'option.km', '!' ]) {
		my ($kind, $name, $flag) = @$case;
		my $file = "MY/$name";
		open my $fh, '>', $file or die "$file: $!";
		print {$fh} "missing equals sign\n";
		close $fh or die "$file: $!";
		($status, $out) = run('configure', '-q', "-$kind", $flag);
		isnt($status, 0, "-$kind '$flag' reads $file");
		unlink $file or die "$file: $!";
	}
	chdir $here or die;
}

# --- a regenerated configure: its new option defaults join what is
# saved, and -O alone keeps only the defaults
{
	my $here = Cwd::getcwd();
	mkdir 'regen' or die; chdir 'regen' or die;
	($status, $out) = run($script, 'init', '-Obase_url=', '-Osite_url=https://example.org');
	is($status, 0, 'init with options at the root') or diag $out;
	run('configure', '-q');
	($status, $out) = run($script, 'init', '-f',
		'-Owww.base_url=', '-Owww.site_url=https://example.org');
	is($status, 0, 'init again with the options under www') or diag $out;
	($status, $out) = run('configure', '-q');
	is($status, 0, 'configure after init again') or diag $out;
	like(slurp('MY/option.mk'), qr/^www\.site_url=\thttps:\/\/example\.org$/m,
		'a new option default is saved');
	like(slurp('MY/option.mk'), qr/^site_url=\thttps:\/\/example\.org$/m,
		'... next to the saved options');
	($status, $out) = run('configure', '-q', '-O');
	is($status, 0, 'configure -O') or diag $out;
	like(slurp('MY/option.mk'), qr/^www\.base_url=\t$/m, '-O keeps an empty default');
	like(slurp('MY/option.mk'), qr/^www\.site_url=\thttps:\/\/example\.org$/m,
		'... and the other default');
	unlike(slurp('MY/option.mk'), qr/^base_url=/m, '... and removes base_url');
	unlike(slurp('MY/option.mk'), qr/^site_url=/m, '... and site_url');
	chdir $here or die;
}

# --- the web preset: no URL by default, and parse_base on what is given
SKIP: {
	eval { require Template; require RdKw::WwW::GenLib; 1; }
		or skip 'the web preset needs Template and RdKw::WwW::GenLib', 13;
	my $here = Cwd::getcwd();
	mkdir 'web' or die; chdir 'web' or die;
	($status, $out) = run($script, 'init', '-P', 'web', '-o', 'render:/dev/null');
	is($status, 0, 'init -P web') or diag $out;
	like(slurp('configure'), qr/^our %Od = \(\s*\);$/m, '... gives no URL by default');
	($status, $out) = run('configure', '-q');
	is($status, 0, 'configure without www.site_url: the URL options are optional') or diag $out;
	($status, $out) = run('configure', '-q', '-Owww.site_url=https://example.test/~me/');
	is($status, 0, 'www.base_url is the path of www.site_url') or diag $out;
	like(slurp('MY/option.mk'), qr/^www\.base_url=\t\/~me\/$/m, '... and is saved so');
	# The saved www.site_url has no path: it is normalized.
	($status, $out) = run('configure', '-q', '-Owww.site_url=https://example.test/~me/',
		'-Owww.base_url=/');
	like($out, qr/inconsistent with base_url/, 'www.base_url=/ is a path like any other');
	($status, $out) = run('configure', '-q', '-Owww.site_url=', '-Owww.base_url=/stuff/');
	is($status, 0, 'an empty www.site_url, with a www.base_url') or diag $out;
	like(slurp('MY/option.mk'), qr/^www\.site_url=\t$/m, '... is saved empty');
	($status, $out) = run('configure', '-q', '-Owww.base_url');
	like($out, qr/cannot be inferred/, 'an empty www.site_url without www.base_url: fails');
	($status, $out) = run('configure', '-q', '-Owww.site_url', '-Owww.base_url=/~me/');
	is($status, 0, 'a www.base_url without www.site_url') or diag $out;
	like(slurp('MY/option.mk'), qr/^www\.base_url=\t\/~me\/$/m, '... is saved');
	like(slurp('MY/option.mk'), qr/^www\.site_url=\t\$\{\.UNDEF\}$/m, '... with an undef www.site_url');
	($status, $out) = run('configure', '-q');
	is($status, 0, '... which configure takes again') or diag $out;
	chdir $here or die;
}

# --- values: what a line cannot hold is ${U+XXXX}, and -D uses the same escapes
{
	my $here = Cwd::getcwd();
	mkdir 'esc' or die; chdir 'esc' or die;
	($status, $out) = run($script, 'init');
	is($status, 0, 'init (escapes)') or diag $out;

	($status, $out) = run('configure', '-q', '-Dx=a b', '-Dy=my dir/sub dir', '-Dz=a${U+20}b',
		"-Dnl=a\nb", '-Dlead= x', "-Oo=t\tab");
	is($status, 0, 'configure with escapes') or diag $out;
	my $conf = slurp('MY/config.mk');
	like($conf, qr/^x=\ta b$/m, '${U+20} in -D is a space; a lone one is written as it is');
	like($conf, qr/^y=\tmy dir\/sub dir$/m, 'a space between others stays');
	like($conf, qr/^z=\ta\$\{\$\}\{U\+20\}b$/m, '${$} before { is a literal $, and written so');
	like($conf, qr/^nl=\ta\$\{U\+000A\}b$/m, 'a newline is written as an escape, not refused');
	like($conf, qr/^lead=\t\$\{U\+0020\}x$/m, 'a space at the end is too');
	like(slurp('MY/option.mk'), qr/^o=\tt\$\{U\+0009\}ab$/m, 'so is a tab in -O');
	($status, $out) = run('configure', '-q');
	is($status, 0, 'configure again, from what was saved') or diag $out;
	like(slurp('MY/config.mk'), qr/^nl=\ta\$\{U\+000A\}b$/m, '... and it reads and writes back the same');

	($status, $out) = run('configure', '-q', '-Ddab=${U+110000}');
	cmp_ok($status, '==', 0, "everything is okay");
	like(slurp('MY/config.mk'), qr/^dab=\t\$\{\$\}\{U\+110000\}$/m, '... because escapes are not interpreted >:]');
	chdir $here or die;
}

# --- F and R are paths from ${A}: `siteconf -g' in ${B} and
# `cd ${A} && siteconf -g -B ${B}' read the same files.  The decoys in
# ${B} are what the current directory would have found.
{
	my $here = Cwd::getcwd();
	mkdir $_ or die "mkdir $_: $!" for qw( fr fr/html fr/alt fr/build );
	chdir 'fr' or die;
	($status, $out) = run($script, 'init');
	is($status, 0, 'init (F and R)') or diag $out;
	my %file = (
		'Makefile.in' => "a.txt b.txt:\n\tcp \${<} \${@}\n",
		'MANIFEST' => "MAKE all\n\tNEED a.txt\n",
		'alt/rules.in' => "b.txt:\n\tcp \${<} \${@}\n",
		'alt/MANIFEST' => "MAKE alt\n\tNEED b.txt\n",
		'html/a.txt' => "# NEED: \${R}\n# NEED: \${F}\na\n",
		'html/b.txt' => "# NEED: \${R}\n# NEED: \${F}\nb\n",
		'build/Makefile.in' => "decoy:\n",
		'build/MANIFEST' => "MAKE decoy\n\tNEED decoy\n",
	);
	foreach my $name (sort keys %file) {
		open my $fh, '>', $name or die "$name: $!";
		print $fh $file{$name};
		close $fh or die "$name: $!";
	}

	($status, $out) = run('configure', '-DB=build');
	is($status, 0, 'configure from ${A}') or diag $out;
	like($out, qr/^To generate build script, run: \S+ -g -B build$/m,
		'... is told to run siteconf -g -B in ${A}');
	chdir $here or die;
	($status, $out) = run('fr/configure', '-DA=fr', '-DB=build');
	is($status, 0, 'configure from outside ${A}') or diag $out;
	like($out, qr/^To generate build script, run: \( cd fr && \S+ -g -B build \)$/m,
		'... is told to cd to -DA, then run siteconf -g -B with -DB');

	foreach my $alt ([], [ '-F', 'alt/MANIFEST', '-R', 'alt/rules.in' ]) {
		my $what = @$alt ? "-F and -R" : 'the configured F and R';
		my %got;
		foreach my $from ([ 'fr/build' ], [ 'fr', '-B', 'build' ]) {
			my ($dir, @B) = @$from;
			unlink 'fr/build/Makefile', 'fr/build/MY/MANIFEST';
			chdir $dir or die "$dir: $!";
			($status, $out) = run($script, '-g', '-q', '-G', 'make', @B, @$alt);
			chdir $here or die;
			is($status, 0, "$what: " . join(" ", "siteconf -g", @B) . " in $dir") or diag $out;
			$got{$dir} = join "\0", map { slurp($_) } 'fr/build/Makefile', 'fr/build/MY/MANIFEST';
		}
		is($got{'fr/build'}, $got{fr}, "$what: the same build file from either directory");
		unlike($got{fr}, qr/decoy/, "$what: nothing is read from the build directory");
		my $R = @$alt ? 'alt/rules.in' : 'Makefile.in';
		my $F = @$alt ? 'alt/MANIFEST' : 'MANIFEST';
		like($got{fr}, qr/^[^#\n]*:.*\.\.\/\Q$R\E\b/m, "$what: \${R} in a header is a path from \${A}");
		like($got{fr}, qr/^[^#\n]*:.*\.\.\/\Q$F\E\b/m, "$what: \${F} in a header is a path from \${A}");
	}

	chdir 'fr/build' or die;
	my $list = capture($^X, $script, '-l', '-B', '.', '-F', 'MANIFEST');
	is($?, 0, 'siteconf -l -B . -F MANIFEST in ${B}') or diag $list;
	chdir $here or die;
	is($list, "a.txt\n", '... reads -F from ${A}');
}
