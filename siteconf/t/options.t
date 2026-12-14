#!perl
#
# t/options.t - -S of siteconf -g: the options of the generators

use strict;
use warnings;
use Test::More tests => 55;

use Config;
use File::Path qw( make_path );
use File::Temp qw( tempdir );
use FindBin;
use lib "$FindBin::Bin/lib";
use E2E qw( capture );
use TestPaths qw( script_path perl5lib );
BEGIN { $ENV{LANGUAGE} = 'C'; }
use RdKw::WwW::GenGenLib qw( write_make );
use RdKw::WwW::SiteConf;
use RdKw::WwW::SiteConf::Builder ();
use RdKw::WwW::SiteConf::Builder::Make;
use RdKw::WwW::SiteConf::Builder::Gmake;
use RdKw::WwW::SiteConf::Builder::Bmake;

my $script = script_path();

my $plan = {
	prog => 'test', D => {}, clean => [],
	goals => [ { name => 'all', files => [ 'site/x/y' ] } ],
	dirs => [
		{ dir => 'site', marker => 'site/.ok', deps => [] },
		{ dir => 'site/x', marker => 'site/x/.ok', deps => [ 'site/.ok' ] },
	],
	order => [ 'site/x/y' ],
	node => { 'site/x/y' => { bpath => 'site/x/y', deps => [ 'html/y', 'site/x/.ok' ], recipe => [] } },
};
sub emit { my ($class, %opt) = @_; $class->_text({ %$plan, opt => \%opt }); }

# --- -Sorder
unlike(emit('RdKw::WwW::SiteConf::Builder::Make', order => 1), qr/ \| /, 'make has no bar, whatever is asked');
unlike(emit('RdKw::WwW::SiteConf::Builder::Make', order => 1), qr/ORDER/, 'and no .ORDER');
like(emit('RdKw::WwW::SiteConf::Builder::Gmake'), qr!^site/x/y: html/y site/x/\.ok$!m, 'gmake: by default a marker is a prerequisite');
for my $off ([ order => 0 ], [ order => '' ], [ order => undef ]) {
	my $v = defined $off->[1] ? "`$off->[1]'" : 'undef';
	like(emit('RdKw::WwW::SiteConf::Builder::Gmake', @$off), qr!^site/x/y: html/y site/x/\.ok$!m, "gmake: order=$v does nothing");
}
my $gmake = emit('RdKw::WwW::SiteConf::Builder::Gmake', order => 1);
like($gmake, qr!^site/x/y: html/y \| site/x/\.ok$!m, 'gmake -Sorder=1: a marker is after the bar');
like($gmake, qr!^site/x/\.ok: \| site/\.ok$!m, '... so is the marker of a parent');

# --- -G make is POSIX: .POSIX: after the header, and no -C to build
like(emit('RdKw::WwW::SiteConf::Builder::Make'), qr/^#\n\.POSIX:\n\.PHONY: /m, 'make: .POSIX: after the header');
unlike(emit('RdKw::WwW::SiteConf::Builder::Gmake'), qr/\.POSIX/, '... but not gmake');
unlike(emit('RdKw::WwW::SiteConf::Builder::Bmake'), qr/\.POSIX/, '... nor bmake');
is_deeply([ RdKw::WwW::SiteConf::Builder::Make->build_command('make', 'build', undef, 'all') ],
	[ qw[ ( cd build && make all ) ] ], 'make: cd to the build directory, as POSIX make has no -C');
is_deeply([ RdKw::WwW::SiteConf::Builder::Gmake->build_command('gmake', 'build', undef, 'all') ],
	[ qw( gmake -C build all ) ], '... but gmake has -C');
is_deeply([ RdKw::WwW::SiteConf::Builder::Make->build_command('make', '.', 'M', undef) ],
	[ qw( make -f M ) ], '... and in the build directory, neither');

# --- what a generator knows
is_deeply([ RdKw::WwW::SiteConf::Builder::Make->options ],
	[qw( clean purge arg_max mkpath cmd.mkdir cmd.mkdir_p cmd.rm_f cmd.touch )], 'make: what it knows');
is_deeply([ sort RdKw::WwW::SiteConf::Builder::Gmake->options ],
	[qw( arg_max clean cmd.mkdir cmd.mkdir_p cmd.rm_f cmd.touch mkpath order purge )], 'gmake: the same, and order');

# --- -Smkpath, and the commands of -Scmd_*
my $make = 'RdKw::WwW::SiteConf::Builder::Make';
like(emit($make), qr!^site/x/\.ok: site/\.ok\n\t\[ -d site/x \] \|\| mkdir -- site/x\n\t\@> site/x/\.ok\n!m,
	'by default, a marker: mkdir --, then @>');
for my $off ([ mkpath => 0 ], [ mkpath => '' ], [ mkpath => undef ]) {
	my $v = defined $off->[1] ? "`$off->[1]'" : 'undef';
	is(emit($make, @$off), emit($make), "mkpath=$v is the default");
}
my $mk = emit($make, mkpath => 1);
unlike($mk, qr/\.ok/, '-Smkpath=1: no markers');
like($mk, qr!^site/x/y: html/y\n\tmkdir -p -- site/x\n!m, '... and the recipe makes its directory');
like(emit($make, mkpath => 1, 'cmd.mkdir_p' => "\t-\@ mkdir -p -v -- \n"),
	qr!^\t-\@mkdir -p -v -- site/x\n!m, '-Scmd.mkdir_p: blanks at the ends go, and the prefix is the line\'s');
like(emit($make, 'cmd.mkdir' => '@mkdir --', 'cmd.touch' => 'touch --'),
	qr!^\t\@\[ -d site \] \|\| mkdir -- site\n\ttouch -- site/\.ok\n!m, '-Scmd.mkdir, -Scmd.touch');
like(emit($make, 'cmd.mkdir' => q(sh -c 'mkdir -- "$1"' sh)), qr!\|\| sh -c 'mkdir -- "\$\$1"' sh site\n!,
	'a $ is the shell\'s');
{
	local $plan->{clean} = [ { name => 'clean', files => [ 'site/x/y', '$z' ] } ];
	like(emit($make, 'cmd.rm_f' => '+rm -f'), qr!^clean:\n\t\+rm -f site/x/y '\$\$z'\n!m, '-Scmd.rm_f');
	like(emit($make, 'cmd.rm_f' => '@rm', arg_max => 1), qr!^clean:\n\t\@rm site/x/y\n\t\@rm '\$\$z'\n!m,
		'... on each line');
}
# --- a plan with the host paths of MSWin32, which have `\' between
# directories (the markers are `/.ok' after one): `/' in the build file
{
	local $RdKw::WwW::SiteConf::Builder::BACKSLASH_DIRS = 1;
	my $win = {
		%$plan,
		goals => [ { name => 'all', files => [ 'x/y' ] } ],
		dirs => [
			{ dir => 'site', marker => 'site/.ok', deps => [] },
			{ dir => 'site\\x', marker => 'site\\x/.ok', deps => [ 'site/.ok' ] },
		],
		order => [ 'x/y' ],
		node => { 'x/y' => { bpath => 'site\\x\\y', deps => [ 'html\\y', 'site\\x/.ok' ], recipe => [] } },
	};
	my $text = sub { my ($class, %opt) = @_; $class->_text({ %$win, opt => \%opt }); };
	is($text->($make), emit($make), 'MSWin32: make has `/\' between directories');
	is($text->($make, mkpath => 1), emit($make, mkpath => 1), '... also with -Smkpath=1');
	is($text->('RdKw::WwW::SiteConf::Builder::Gmake', order => 1),
		emit('RdKw::WwW::SiteConf::Builder::Gmake', order => 1), '... and so has gmake');
}

for ([ 'cmd.rm_f' => " \t\n", qr/^E: -Scmd.rm_f: no command to run$/m, 'blanks are no command' ],
	[ 'cmd.touch' => '@', qr/^E: -Scmd.touch: no command to run$/m, 'nor is a prefix alone' ],
	[ 'cmd.mkdir' => "mkdir\n--", qr/^E: -Scmd.mkdir: a command is one line, and this one has U\+000A in it$/m, 'a line break' ],
	[ 'cmd.mkdir_p' => "mkdir\r-p", qr/U\+000D/, '... or a carriage return' ]) {
	my ($k, $v, $re, $what) = @$_;
	like(eval { emit($make, $k => $v); ''; } || $@, $re, $what);
}

# --- generate: no rule unless asked for, and unused options are reported
my $dir = tempdir(CLEANUP => 1);
make_path("$dir/html", "$dir/MY");
for my $f (qw( x html/a.css )) { open my $fh, '>', "$dir/$f" or die; close $fh; }
open my $fh, '>', "$dir/Makefile.in" or die;
print $fh "a.css: \${A}/x\n\tcp \${a}/\${\@} \${B}/\${b}/\${\@}\n";
close $fh or die;
open $fh, '>', "$dir/MANIFEST" or die; print $fh "MAKE all\n\tNEED a.css\n"; close $fh or die;
write_make("$dir/MY/config.mk", { A => '.', B => '.', a => 'html', b => 'site', c => 'site',
	R => "$dir/Makefile.in", F => "$dir/MANIFEST", e => '.ok' }, prog => 'test');

# Capture diagnostics produced while generating a build file.
sub generate_stderr
{
	my ($G, %arg) = @_;
	my $err = '';
	{
		local *STDERR;
		open STDERR, '>', \$err or die;
		RdKw::WwW::SiteConf->new(B => $dir, %arg)->generate($G);
	}
	$err;
}
like(generate_stderr(q(make), S => { order => 1 }), qr/-Sorder="1": unused by generator make/, q(make does not know order));
unlike(generate_stderr(q(make), S => { order => undef }), qr/unused/, q(but an option without a value produces no warning));
unlike(generate_stderr(q(make), S => { order => 1 }, quiet => 1), qr/unused/, q(-q silences it));
like(generate_stderr('make', S => { frob => 1 }), qr/-Sfrob="1": unused by generator make/, 'nobody knows frob');
unlike(generate_stderr('make', S => { clean => 'purge' }), qr/unused/, 'make knows clean');
unlike(generate_stderr('make', S => { cmd => undef }), qr/unused|cmd/, 'cmd without a value: no warning');

# --- the generators: by name (Builder::Name), and what they may not be
sub gen_error { my ($G, $o) = @_; eval { RdKw::WwW::SiteConf->new(B => $dir, quiet => 1)->generate($G, $o); 1; } ? '' : $@; }
my $lib = tempdir(CLEANUP => 1);
make_path("$lib/RdKw/WwW/SiteConf/Builder");
sub backend { open my $fh, '>', "$lib/RdKw/WwW/SiteConf/Builder/$_[0].pm" or die; print $fh $_[1]; close $fh or die; }
# one that is there, but broken; one that writes many files, in
# directories of their own; and one that -G cannot name
backend(Broken => "package RdKw::WwW::SiteConf::Builder::Broken; die qq(broken here\\n);\n");
backend(Many => <<'PM');
package RdKw::WwW::SiteConf::Builder::Many;
sub options { () }
sub default_output { undef }
sub emit { ([ 'd/e/one.do', "1\n" ], [ 'two.do', "2\n" ]) }
sub build_command { ('many') }
1;
PM
backend(Odd_one => "1;\n");
# one that is there, but lacks a module of its own
backend(NeedsDep => "package RdKw::WwW::SiteConf::Builder::NeedsDep; use RdKw::Nope::Dep; 1;\n");
local @INC = ($lib, @INC);

like(gen_error('Make'), qr/invalid generator name: `Make'$/, 'a name -G cannot have');
like(gen_error('foo-2x'), qr/invalid generator name: `foo-2x'/, 'a part of a name begins with a letter');
like(gen_error('nope'), qr/unknown generator: `nope' \(is RdKw::WwW::SiteConf::Builder::Nope installed\?\)/,
	'a generator that is not installed');
my @gen = do {
	local @INC = ($lib);
	RdKw::WwW::SiteConf::Builder::generators();
};
is(join(' ', map { $_->[0] } @gen),
	'broken many needs-dep', 'the generators are those installed that -G can name');
is_deeply([ map { $_->[0] } @gen ], [ sort map { $_->[0] } @gen ], '... in order');
is((map { $_->[1] } grep { $_->[0] eq 'many' } @gen)[0], "$lib/RdKw/WwW/SiteConf/Builder/Many.pm", '... with the file of each');
like(gen_error('broken'), qr/broken here/, 'a broken generator is not misreported as missing');
like(gen_error('needs-dep'), qr/\ACan't locate RdKw\/Nope\/Dep\.pm in \@INC/, '... nor is one that lacks a module of its own');
like(generate_stderr('many'), qr/Wrote d\/e\/one\.do\n.*Wrote two\.do\n.*To build, run: many$/s, 'many files, and what to run');
ok(-f "$dir/d/e/one.do" && -f "$dir/two.do", '... are written, directories and all');
like(gen_error('many', 'x'), qr/generator many writes a file for each target, and cannot name them `x'/,
	'... and has no output path');
# (write_file writes by way of a temporary file of its own, so a file
# called tmp-x.do is only that)
backend(Tmp => <<'PM');
package RdKw::WwW::SiteConf::Builder::Tmp;
sub options { () }
sub default_output { undef }
sub emit { ([ 'd/tmp-x.do', "1\n" ], [ 'd/x.do', "2\n" ]) }
sub build_command { ('tmp') }
1;
PM
is(gen_error("tmp") . join('', map { open my $fh, '<', "$dir/d/$_" or die; <$fh>; } qw( tmp-x.do x.do )),
	"1\n2\n", 'x.do and tmp-x.do are each written');

# --- siteconf -VV lists the generators and the codesets; -VVV where
# each generator is
{
	local $ENV{PERL5LIB} = join $Config{path_sep}, $lib, perl5lib();
	# Keep module loading available, but restrict discovery to the fixtures.
	mkdir "$lib/Local" and open my $fh, '>', "$lib/Local/Patch.pm" or die;
	print $fh <<\PM;
package Local::Patch;
use RdKw::WwW::SiteConf::Builder ();
sub import
{
	my ($class, $lib) = @_;
	my $present = \&RdKw::WwW::SiteConf::Builder::generators;
	*RdKw::WwW::SiteConf::Builder::generators = sub {
		local @INC = ($lib);
		$present->();
	};
}
1;
PM
	close $fh or die;
	my $vv = capture({ stderr => 1 }, $^X, "-MLocal::Patch=$lib", $script, '-VV');
	like($vv, qr/^generator broken many needs-dep tmp$/m, '-VV: the generators');
	like($vv, qr/^argv:\S* env:\S* filesys:/m, '... and the codesets');
	# -VVV writes the path "quoted", in which `\' is `\\'.
	(my $quoted = $lib) =~ s/\\/\\\\/g;
	like(capture({ stderr => 1 }, $^X, "-MLocal::Patch=$lib", $script, '-VVV'),
		qr/^generator many "\Q$quoted\E\/RdKw\/WwW\/SiteConf\/Builder\/Many\.pm"$/m,
		'-VVV: where each generator is');
}
