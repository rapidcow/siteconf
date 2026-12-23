#!perl
#
# t/init.t - siteconf -i: configure/render generation

use strict;
use warnings;
use Test::More;
use FindBin;
use lib "$FindBin::Bin/lib";
use E2E qw( capture );
use TestPaths qw( script_path perl5lib fs_surprise executable );

use Config;
use Cwd qw(getcwd);
use Encode ();
use Encode::Locale ();
use File::Basename qw(basename);
use File::Path qw(make_path);
use File::Spec;
use File::Temp qw(tempdir);
use RdKw::WwW::GenGenLib qw( read_make read_deps subs_dep );
use RdKw::WwW::SiteConf::Builder ();

my $root = getcwd();
my $script = script_path();
plan tests => 248 + 27 + 17 + 3 + 17 + 9 + 16 + 11;
local $ENV{PERL5LIB} = perl5lib();
my $tmp = tempdir(CLEANUP => 1);
# siteconf init reports the renderer by its host path.
my $render_page = File::Spec->canonpath('project/bin/render-page');
chdir $tmp or die $!;
make_path('tools', 'bin', 'project');

sub invoke {
	my $out = capture({ stderr => 1 }, $^X, $script, @_);
	return ($? >> 8, $out);
}
sub invoke_configure {
	my $out = capture({ stderr => 1 }, $^X, @_);
	return ($? >> 8, $out);
}
sub slurp {
	open my $fh, '<', $_[0] or die "$_[0]: $!";
	local $/; <$fh>;
}

# Output paths are relative to the current directory; render, relative to the project root.
my ($status, $out) = invoke('init', '-P', 'web', '-SA=project',
	'-o', 'configure:tools/setup', '-o', 'render:bin/render-page');
isnt($status, 0, 'render cannot go in a directory that is not there');
make_path('project/bin');
unlink 'tools/setup';
($status, $out) = invoke('init', '-P', 'web', '-SA=project',
	'-o', 'configure:tools/setup', '-o', 'render:bin/render-page');
is($status, 0, 'mapped init succeeds') or diag $out;
ok(executable('tools/setup') && executable('project/bin/render-page'), 'both mapped outputs executable');
ok(!-e 'bin/render-page', 'render mapping is relative to the project root');
like(slurp('tools/setup'), qr/^\tA => "project",$/m, 'root is a default like any other');
my $renderer = slurp('project/bin/render-page');
like($renderer, qr/^# HAVE: bin\/render-page$/m, 'renderer HAVE is its mapped name');
like($renderer, qr/^#\s+cd -- \$\{A:Q\} && \$\{\^X:Q\} bin\/render-page /m, 'Makefile example runs it by that name');
like($renderer, qr/^# bin\/render-page \(render\) - /m, 'renamed renderer retains its script identity');
open my $rh, '>', 'project/bin/render-page' or die $!;
print $rh "custom renderer\n";
close $rh;

($status, $out) = invoke('init', '-P', 'web', '-SA=project',
	'-o', 'configure:/dev/null', '-o', 'render:bin/render-page');
is($status, 0, 'suppressed configure is not a failure');
like($out, qr/Not changing \Q$render_page\E/, 'existing renderer reported');
is(slurp('project/bin/render-page'), "custom renderer\n", 'existing renderer preserved');
ok(!-e 'configure', 'configure suppressed');

# --- -n: nothing is written, and the exit status is as without it
($status, $out) = invoke('init', '-n', '-P', 'web', '-SA=project', '-o', 'configure:tools/nono', '-o', 'render:bin/nono');
is($status, 0, '-n: init succeeds') or diag $out;
like($out, qr/^Would write tools\/nono$/m, '... and reports what it would write');
ok(!-e 'tools/nono' && !-e 'project/bin/nono', '... but writes nothing');
my $setup = slurp('tools/setup');
($status, $out) = invoke('init', '-n', '-Otitle=changed', '-o', 'tools/setup');
is($status, 1, '-n: an existing configure gives status 1');
like($out, qr/^Not changing tools\/setup$/m, '... and is reported');
($status, $out) = invoke('init', '--nono', '-f', '-Otitle=changed', '-o', 'tools/setup');
is($status, 0, '-n -f: an existing configure is no failure') or diag $out;
like($out, qr/^Would overwrite tools\/setup$/m, '... and is reported');
is(slurp('tools/setup'), $setup, '... but stays as it was');
($status, $out) = invoke('init', '-n', '-o', 'nowhere/configure');
isnt($status, 0, '-n: the parent directory must exist');
like($out, qr/cannot create file/, '... and it reports the error');
($status, $out) = invoke('init', '-nq', '-o', 'tools/nono');
is("$status$out", '0', '-nq: only the status');

my $nullmode = (stat '/dev/null')[2];
($status, $out) = invoke('init', '-P', 'web', '-o', 'render:/dev/null');
is($status, 0, 'renderer suppressed') or diag $out;
ok(executable('configure') && !-e 'render', 'only configure written');
is((stat '/dev/null')[2], $nullmode, 'null device permissions untouched');

($status, $out) = invoke('init', '-P', 'web', '-SA=project', '-o', 'configure:/dev/null');
is($status, 0, 'renderer can be written alone');
ok(executable('project/render'), 'default renderer goes in the project root');
my $plain = slurp('project/render');
like($plain, qr/^# HAVE: render$/m, 'default renderer HAVE');
like($plain, qr/^# render - /m, 'default renderer name');

($status, $out) = invoke('init', '-o', 'unused', '-o', 'configure:bin/a:b');
is($status, 0, 'last mapping wins and destination can contain a colon');
ok(executable('bin/a:b') && !-e 'unused', 'correct destination');
($status, $out) = invoke('init', '-o', './literal:colon');
is($status, 0, 'escaped bare colon filename');
ok(executable('literal:colon'), 'bare destination written');
($status, $out) = invoke('init', '-P', 'web', '-o', 'tools/legacy', '-SA=project');
is($status, 0, 'legacy bare output works');
ok(executable('tools/legacy'), 'legacy configure destination');
is(slurp('project/render'), $plain, 'existing default renderer unchanged');

# -DA is a default like the others; -SA and -DA are the same thing.
($status, $out) = invoke('init', '-DA=/some/where', '-o', 'tools/da');
is($status, 0, '-DA is accepted') or diag $out;
like(slurp('tools/da'), qr/^\tA => "\/some\/where",$/m, '-DA is baked in');
($status, $out) = invoke('init', '-SA=x', '-DA=y', '-o', 'tools/sada');
isnt($status, 0, '-SA with -DA is rejected');
like($out, qr/conflicting options: -SA and -DA/, '... and reports the error');
foreach my $arg (qw( -SA@=x -SA! -SA~ )) {
	($status, $out) = invoke('init', $arg, '-o', 'tools/samod');
	isnt($status, 0, "$arg is rejected");
	like($out, qr/\Q$arg\E'?: modifiers are not allowed in -S\./, '... and says so');
}
($status, $out) = invoke('init', '-SB=x', '-Sb=y', '-S', '-SA=z', '-o', 'tools/sempty');
is($status, 0, '-S alone is accepted') or diag $out;
like(slurp('tools/sempty'), qr/^\tB => "\.",$/m, '... and makes -SB the default again');
like(slurp('tools/sempty'), qr/^\tA => "z",$/m, '... but not a later -SA');
like(slurp('tools/sempty'), qr/^# options: -S -SA=z$/m, '... and the options comment drops -SB and -Sb');
foreach my $args ([ '-S', '-DA=y' ], [ '-SA', '-DA=y' ], [ '-SA=x', '-DA' ], [ '-DA=y', '-SA' ]) {
	($status, $out) = invoke('init', '-f', @$args, '-o', 'tools/sempty');
	is($status, 0, "@$args: a restore conflicts with nothing") or diag $out;
}
like(slurp('tools/sempty'), qr/^\tA => "\.",$/m, '... and the later one wins');
($status, $out) = invoke('init', '-SB=x', '-DB=y', '-o', 'tools/sbdb');
isnt($status, 0, '-SB with -DB is rejected');
($status, $out) = invoke('init', '-SA=', '-o', 'tools/empty');
isnt($status, 0, 'empty -SA is rejected');
($status, $out) = invoke('init', '-DA=', '-o', 'tools/empty');
isnt($status, 0, 'empty -DA is rejected');
($status, $out) = invoke('init', '-P', 'web', '-DA=project',
	'-o', 'configure:/dev/null', '-o', 'render:bin/da-render');
is($status, 0, '-DA places render like -SA') or diag $out;
ok(executable('project/bin/da-render'), '... in the project root');

# Existing outputs are skipped independently, without aborting init.
my $configure = slurp('configure');
($status, $out) = invoke('init', '-P', 'web', '-Otitle=changed', '-SA=project',
	'-o', 'render:bin/render-page');
is($status, 1, 'existing configure gives status 1');
is(slurp('configure'), $configure, 'configure is not overwritten by default');
is(slurp('project/bin/render-page'), "custom renderer\n", 'renderer is not overwritten by default');
like($out, qr/^Not changing configure$/m, 'skipped configure reported');
like($out, qr/^Not changing \Q$render_page\E$/m, 'skipped renderer reported');
like($out, qr/You already have configure/, 'missing configure is an error');
like($out, qr/-f to overwrite/, '... that suggests -f');
($status, $out) = invoke('init', '-q', '-P', 'web', '-SA=project', '-o', 'render:bin/render-page');
is($status, 1, 'quiet does not change skipped-configure status');
is($out, '', 'quiet produces no output');

($status, $out) = invoke('init', '-P', 'web', '-SA=project', '-o', 'render:bin/new-render');
is($status, 1, 'skipped configure does not stop renderer creation');
ok(executable('project/bin/new-render'), 'renderer created after skipping configure');
my $new_render = File::Spec->canonpath('project/bin/new-render');
like($out, qr/^Wrote \Q$new_render\E$/m, 'new renderer reported');

($status, $out) = invoke('init', '-P', 'web', '-SA=project', '-o', 'configure:new-configure',
	'-o', 'render:bin/render-page');
is($status, 0, 'skipped renderer does not affect success');
like($out, qr/^Wrote new-configure$/m, 'written configure reported');
unlike($out, qr/You already have/, 'no error for a skipped renderer');

($status, $out) = invoke('init', '-f', '-P', 'web', '-Otitle=changed', '-SA=project',
	'-o', 'render:bin/render-page');
is($status, 0, 'force overwrites existing outputs');
isnt(slurp('configure'), $configure, 'configure replaced');
is(slurp('project/bin/render-page'), $renderer, 'renderer replaced');
like($out, qr/^Overwrote configure$/m, 'configure overwrite reported');
like($out, qr/^Overwrote \Q$render_page\E$/m, 'renderer overwrite reported');
($status, $out) = invoke('init', '-f', '-o', 'brand-new');
is($status, 0, 'force can create a new output');
is($out, "Wrote brand-new\n", 'force does not imply an overwrite');
($status, $out) = invoke('init', '-f', '-q');
is($status, 0, 'quiet force succeeds');
is($out, '', 'quiet suppresses overwrite messages');

for my $flags ([], ['-f'], ['-q']) {
	($status, $out) = invoke('init', @$flags, '-P', 'web',
		'-o', 'configure:/dev/null', '-o', 'render:/dev/null');
	is($status, 0, "fully suppressed output is fine (@$flags)");
	is($out, '', '... and quiet');
}
is((stat '/dev/null')[2], $nullmode, 'force leaves null device permissions alone');

# A renderer name is a literal dependency, even with header or make
# metacharacters, a variable-looking name, or a path outside the root.
for my $name ('a b', '"quoted', "tab\there", 'what?', 'quoted"', 'bin/"x"',
	'what?.pl', 'a"b', '../stuff', '${a}', "no\x{a0}break") {
	SKIP: {
		# Names are characters; the arguments and the file system
		# have them in bytes, encoded with locale and locale_fs.
		my ($arg, $fs) = map {
			eval { Encode::encode($_ => $name, Encode::FB_CROAK() | Encode::LEAVE_SRC()) }
		} qw( locale locale_fs );
		skip "the locale encoding cannot represent <$name>", 3
			unless defined $arg && defined $fs;
		my $why = fs_surprise(basename($fs), 'project');
		skip $why, 3 if defined $why;
		($status, $out) = invoke('init', '-P', 'web', '-SA=project',
			'-o', 'configure:/dev/null', '-o', "render:$arg");
		is($status, 0, "accept render name <$name>") or diag $out;
		my %I = eval { read_deps("project/$name") };
		is($@, '', 'renderer header can be read');
		is(subs_dep(undef, $I{HAVE}), $name, 'HAVE gives back the literal renderer name');
	}
}

# A $ in the name is a $ in its HAVE (and in the rulebook)
($status, $out) = invoke('init', '-P', 'web', '-SA=project',
	'-o', 'configure:/dev/null', '-o', 'render:bin/re$nder');
is($status, 0, 'a render path containing a $') or diag $out;
like(slurp('project/bin/re$nder'), qr/^# HAVE: bin\/re\$\{\$\}nder$/m, '... HAVEs it, escaped');

for my $case (
	[ ['init', '-o', 'unknown:foo'], qr/unknown output name/ ],
	[ ['init', '-o', 'render:'], qr/empty output path/ ],
	[ ['init', '-o', 'render:foo'], qr/preset does not supply/ ],
	[ ['make', '-f'], qr/-f is not permitted in mode -g \(make\)/ ],
) {
	($status, $out) = invoke(@{ $case->[0] });
	isnt($status, 0, "reject @{$case->[0]}");
	like($out, $case->[1], 'useful diagnostic');
}
{
	# subtest: definition and option defaults use configure syntax
	mkdir $_ or die "mkdir $_: $!" for qw( defaults-state repeat-state escaped-state );
	my @args = ('-Dtailwind', '-Dexplicit=', '-Dchain=a=b', '-D', 'separate',
		'-Otheme', '-Oempty=', '-Omessage=hello world', '-Ochain=a=b', '-O', 'separate');
	my ($status, $out) = invoke('init', '-o', 'defaults', @args);
	is($status, 0, 'bare definitions and options accepted') or diag $out;
	like(slurp('defaults'),
		qr/^# options: -Dtailwind -Dexplicit= -Dchain=a=b -Dseparate -Otheme -Oempty= '-Omessage=hello world' -Ochain=a=b -Oseparate$/m,
		'options comment preserves bare names, explicit empties, and values');
	is(system($^X, 'defaults', '-q', '-DB=defaults-state'), 0, 'generated configure runs');
	my %D = read_make('defaults-state/MY/config.mk');
	my %O = read_make('defaults-state/MY/option.mk');
	is_deeply([@D{qw(tailwind explicit chain separate)}], [undef, '', 'a=b', undef], 'definition defaults');
	is_deeply([@O{qw(theme empty message chain separate)}], [undef, '', 'hello world', 'a=b', undef], 'option defaults');
	is_deeply([map { exists $D{$_} ? 1 : 0 } qw(tailwind separate)], [1, 1],
		'bare definitions reserve undef slots');
	is_deeply([map { exists $O{$_} ? 1 : 0 } qw(theme separate)], [1, 1],
		'bare options reserve undef slots');
	($status, $out) = invoke('init', '-o', 'defaults-repeat',
		'-Dtailwind=old', '-Dtailwind', '-Otheme=old', '-Otheme', '-Otheme=new');
	is($status, 0, 'repeated values accepted') or diag $out;
	like(slurp('defaults-repeat'), qr/^# options: -Dtailwind -Otheme=new$/m,
		'options comment keeps only the last argument for a name');
	is(system($^X, 'defaults-repeat', '-q', '-DB=repeat-state'), 0, 'configure with repeated defaults');
	%D = read_make('repeat-state/MY/config.mk');
	%O = read_make('repeat-state/MY/option.mk');
	is_deeply([$D{tailwind}, $O{theme}], [undef, 'new'], 'last value wins, including a bare name');
	is(exists $D{tailwind} ? 1 : 0, 1,
		'repeated bare definition reserves an undef slot');
	# Bare -Dname reserves an undef slot in configure and hides its default in -h.
	mkdir $_ or die "mkdir $_: $!" for qw( slot-state slot-clobber-state slot-child-state );
	($status, $out) = invoke('init', '-o', 'slot-bin', '-Dbin/python3');
	is($status, 0, 'init -Dbin/python3') or diag $out;
	($status, $out) = invoke_configure('slot-bin', '-h');
	like($out, qr/^  -Dbin\.python3$/m, 'reserved undef slot hides default in -h');
	($status, $out) = invoke_configure('slot-bin', '-q', '-DB=slot-state', '-Dbin.python3.x=1');
	isnt($status, 0, 'configure rejects child under reserved undef slot');
	like($out, qr/conflicts with reserved name `bin\/python3'/, '... and says why');
	($status, $out) = invoke_configure('slot-bin', '-q', '-DB=slot-state',
		'-Dbin.python3=/usr/bin/python3');
	is($status, 0, 'configure accepts value for reserved slot') or diag $out;
	($status, $out) = invoke_configure('slot-bin', '-q', '-DB=slot-state', '-Dbin.python3');
	is($status, 0, 'configure resets reserved slot back to undef') or diag $out;
	%D = read_make('slot-state/MY/config.mk');
	is_deeply([exists $D{'bin/python3'} ? 1 : 0, $D{'bin/python3'}], [1, undef],
		'... keeping its undef slot in config.mk');
	($status, $out) = invoke('init', '-o', 'slot-clobber', '-Dbin/python3', '-Dbin');
	is($status, 0, 'init -Dbin/python3 -Dbin') or diag $out;
	($status, $out) = invoke_configure('slot-clobber', '-q', '-DB=slot-clobber-state');
	is($status, 0, '... configure runs') or diag $out;
	%D = read_make('slot-clobber-state/MY/config.mk');
	is_deeply([exists $D{bin} ? 1 : 0, $D{bin}, exists $D{'bin/python3'} ? 1 : 0],
		[1, undef, 0], '... parent reset clobbers child undef slot');
	($status, $out) = invoke('init', '-o', 'slot-child', '-Dbin', '-Dbin/python3');
	is($status, 0, 'init -Dbin -Dbin/python3') or diag $out;
	($status, $out) = invoke_configure('slot-child', '-q', '-DB=slot-child-state');
	is($status, 0, '... configure runs') or diag $out;
	%D = read_make('slot-child-state/MY/config.mk');
	is_deeply([exists $D{'bin/python3'} ? 1 : 0, $D{'bin/python3'}, exists $D{bin} ? 1 : 0],
		[1, undef, 0], '... child undef slot replaces parent undef slot');
	foreach my $case (
		[ [ '-Da/x' ], qr/conflicts with defined name `a'/ ],
		[ [ '-Dbin=1', '-Dbin/python3' ], qr/conflicts with defined name `bin'/ ],
	) {
		($status, $out) = invoke('init', '-o', 'slot-bad', @{ $case->[0] });
		isnt($status, 0, "reject @{ $case->[0] }");
		like($out, $case->[1], '... and reports the conflict');
	}
	# ... and a value escapes characters that cannot appear literally, as in configure
	($status, $out) = invoke('init', '-o', 'escaped', '-Dpath=evil path', '-Oraw=a${U+20}b',
		"-Onl=a\nb", "-Ovuln= a b\t");
	is($status, 0, 'escapes in defaults') or diag $out;
	is(system($^X, 'escaped', '-q', '-DB=escaped-state'), 0, 'configure with escaped defaults');
	%D = read_make('escaped-state/MY/config.mk');
	%O = read_make('escaped-state/MY/option.mk');
	is($D{path}, 'evil path', 'space is space');
	is($O{raw}, 'a${U+20}b', '${U+20} is uninterpreted');
	is($O{nl}, "a\nb", 'newline round-trips');
	is($O{vuln}, " a b\t", 'leading and trailing spaces round-trip');
	($status, $out) = invoke('init', '-o', 'bad-escape', '-Dx=${U+110000}');
	is($status, 0, 'non-Unicode code points pass through');
	for my $kind (qw(D O)) {
		for my $arg ('=value', '@=value') {
			($status, $out) = invoke('init', '-o', 'bad-default', "-$kind", $arg);
			isnt($status, 0, "-$kind rejects an empty name");
			like($out, qr/\Q-$kind\E: empty name/, 'reports the reason');
			ok(!-e 'bad-default', 'writes nothing');
		}
	}
}
{
	# subtest: the options comment drops what a later argument replaces,
	# and keeps the rest in the order given.  Each case is the arguments,
	# the words of the comment, and what else init needs.
	my @cases = (
		[ [qw( -MRdKw::WwW::GenLib=0.0203 -Dx=1 -MRdKw::WwW::GenLib=0.0300 )],
			[qw( -Dx=1 -MRdKw::WwW::GenLib=0.0300 )] ],
		[ [qw( -MRdKw::WwW::GenLib=0.0203 -M-RdKw::WwW::GenLib -Dx=1 )],
			[qw( -M-RdKw::WwW::GenLib -Dx=1 )] ],
		[ [qw( -M5.010 -Dx=1 -Mv5.36 )], [qw( -Dx=1 -Mv5.36 )] ],
		[ [qw( -P web -Ox=1 -P tem )], [qw( -Ox=1 -P tem )],
			[qw( -o render:/dev/null )] ],
		[ [qw( -Owww.base_url=a -Oz=1 -Owww.site_url=b -Owww )], [qw( -Oz=1 -Owww )] ],
		[ [qw( -Owww.base_url=a -Oz=1 -Owww.base_url@ )], [qw( -Oz=1 -Owww.base_url@=a )] ],
		[ [qw( -Owww.base_url@ -Owww.base_url=a -Oz=1 )], [qw( -Owww.base_url@=a -Oz=1 )] ],
		[ [qw( -Owww.a@=1 -Owww! )], [qw( -Owww.a=1 -Owww! )] ],
		[ [qw( -Owww.a=1 -Owww -Owww.a=2 )], [qw( -Owww -Owww.a=2 )] ],
		[ [qw( -Owww.a=1 -Owww~ )], [qw( -Owww.a=1 -Owww~ )] ],
		[ [qw( -Owww.a@ -Owww.a~ )], [qw( -Owww.a~ )] ],
		[ [qw( -Owww -Ox=1 -Owww~ )], [qw( -Ox=1 -Owww -Owww~ )] ],
		[ [qw( -Owww.a=1 -Ox=1 -O )], [qw( -O )] ],
		[ [qw( -SA=x -DA@ -Dy=1 -D~ )], [qw( -SA=x -Dy=1 -D~ )] ],
		[ [qw( -SA=x -Dy=1 -D -SA=z )], [qw( -D -SA=z )] ],
		[ [qw( -Sb=one -Dy=1 -Sb=two )], [qw( -Dy=1 -Sb=two )] ],
		[ [qw( -DA@ -Dy=1 -SA=x )], [qw( -DA@ -Dy=1 -SA=x )] ],
		[ [qw( -DB@{build_root} -Dy=1 )], [qw( -DB@{build_root} -Dy=1 )] ],
		[ [qw( -OB{x} -OB! )], [qw( -OB!{x} )] ],
		[ [qw( -Owww.a{t} -Owww~ )], [qw( -Owww~ )] ],
		[ [qw( -OB~{x}=1 )], [qw( -OB~{x}=1 )] ],
	);
	my $n = 0;
	foreach my $case (@cases) {
		my ($args, $want, $extra) = @$case;
		$extra ||= [];
		$n++;
		my ($status, $out) = invoke('init', '-o', "merge-$n", @$extra, @$args);
		is($status, 0, "init @$args") or diag $out;
		my ($got) = (slurp("merge-$n") =~ /^# options: (.*)$/m);
		is($got, join(' ', map { RdKw::WwW::SiteConf::Builder::shell_quote($_) } @$want),
			"... the options comment is @$want");
		# The comment is the arguments again: init with them writes the same.
		($status, $out) = invoke('init', '-o', "merge-$n-again", @$extra, @$want);
		is($status, 0, "init @$want") or diag $out;
		is(slurp("merge-$n-again"), slurp("merge-$n"), '... writes the same configure');
	}
}
# Keys that Perl cannot read bare are quoted in configure.
{
	my $n = 0;
	foreach my $arg (qw( -O@ -O! -O1x=v -O123=v )) {
		$n++;
		my ($status, $out) = invoke('init', '-o', "bare-$n", $arg);
		is($status, 0, "init $arg") or diag $out;
		my $check = capture({ stderr => 1 }, $^X, '-c', "bare-$n");
		is($?, 0, "... configure compiles") or diag $check;
	}
}
# -Svar.perl, -Svar.perlpath and -Svar.sh: what configure finds when it runs,
# only when they name a definition
{
	mkdir $_ or die "mkdir $_: $!"
		for qw( var-none-state var-named-state var-off-state var-fixed-state var-exe-state );
	my $exe = $^O ne 'VMS' ? $Config{_exe} : '';
	my $perl = $^X . (length $exe && $^X !~ /\Q$exe\E\z/i ? $exe : '');
	my $perlpath = $Config{perlpath} . (length $exe && $Config{perlpath} !~ /\Q$exe\E\z/i ? $exe : '');

	my ($status, $out) = invoke('init', '-o', 'var-none');
	is($status, 0, 'init without -Svar') or diag $out;
	is(system($^X, 'var-none', '-q', '-DB=var-none-state'), 0, '... configure runs');
	my %D = read_make('var-none-state/MY/config.mk');
	is_deeply([ grep { m!\A(?:bin|tools)/! } sort keys %D ], [],
		'... and finds nothing by default');

	($status, $out) = invoke('init', '-o', 'var-named',
		'-Svar.perl=bin.perl', '-Svar/perlpath=bin/perlpath', '-Svar/sh=tools/sh');
	is($status, 0, '-Svar.perl=bin.perl -Svar/perlpath=bin/perlpath -Svar/sh=tools/sh') or diag $out;
	my $var_named = slurp('var-named');
	like($var_named, qr/^# options: -Svar\.perl=bin\.perl -Svar\.perlpath=bin\/perlpath -Svar\.sh=tools\/sh$/m,
		'... in the options comment');
	like($var_named, qr/^\t"bin\/perl" => do \{\n\t\trequire Config;/m,
		'... and indents multiline auto definitions');
	my $check = capture({ stderr => 1 }, $^X, '-c', 'var-named');
	is($?, 0, '... configure compiles') or diag $check;
	is(system($^X, 'var-named', '-q', '-DB=var-named-state'), 0, '... configure runs');
	%D = read_make('var-named-state/MY/config.mk');
	is_deeply([ @D{qw( bin/perl bin/perlpath tools/sh )} ], [ $perl, $perlpath, $Config{sh} ],
		'... and finds the perl, perlpath and shell');
	($status, $out) = invoke_configure('var-named', '--help');
	like($out, qr/-Dbin\.perlpath\s+Configured Perl interpreter/,
		'... and its help describes perlpath');

	# Exercise the _exe suffix branch in configure under a synthetic Config.
	if ($^O ne 'VMS') {
		my $fake_exe = capture({ stderr => 1 }, $^X, '-MConfig',
			'-e', 'BEGIN { my %c = (%Config::Config, _exe => ".exe", perlpath => "/opt/perl/bin/perl"); *Config::Config = \%c; } do "./var-named" or die $@',
			'--', '-q', '-DB=var-exe-state');
		is($?, 0, '... configure runs with synthetic _exe') or diag $fake_exe;
		%D = read_make('var-exe-state/MY/config.mk');
		my $want_x = $^X . ($^X =~ /\.exe\z/i ? '' : '.exe');
		is_deeply([ @D{qw( bin/perl bin/perlpath )} ], [ $want_x, '/opt/perl/bin/perl.exe' ],
			'... and appends _exe to $^X and perlpath');
	} else {
		pass('VMS skips _exe appending') for 1 .. 2;
	}

	($status, $out) = invoke('init', '-o', 'var-off',
		'-Svar.perl=bin.perl', '-Svar.perl',
		'-Svar.perlpath=bin.perlpath', '-Svar.perlpath=',
		'-Svar.sh=bin.sh', '-Svar.sh=');
	is($status, 0, '-Svar.perl, -Svar.perlpath= and -Svar.sh= are the default again') or diag $out;
	is(system($^X, 'var-off', '-q', '-DB=var-off-state'), 0, '... configure runs');
	%D = read_make('var-off-state/MY/config.mk');
	is_deeply([ grep { m!\Abin/! } sort keys %D ], [], '... and finds nothing');

	($status, $out) = invoke('init', '-o', 'var-parent',
		'-Svar.perl=bin.perl', '-Svar.sh=bin.sh', '-Svar', '-Dbin.sh=/x');
	is($status, 0, '-Svar makes all three the default again, so -Dbin.sh may have a value') or diag $out;
	like(slurp('var-parent'), qr/^# options: -Svar -Dbin\.sh=\/x$/m, '... and the options comment drops what -Svar undid');
	($status, $out) = invoke('init', '-o', 'var-parent', '-Svar=x');
	isnt($status, 0, '-Svar=x is rejected');

	($status, $out) = invoke('init', '-o', 'var-fixed', '-Dbin.perl=/opt/perl');
	is($status, 0, '-Dbin.perl=VALUE without -Svar.perl') or diag $out;
	is(system($^X, 'var-fixed', '-q', '-DB=var-fixed-state'), 0, '... configure runs');
	%D = read_make('var-fixed-state/MY/config.mk');
	is($D{'bin/perl'}, '/opt/perl', '... and keeps that default');
	($status, $out) = invoke('init', '-o', 'var-file', '-Svar.perl=bin.perl',
		'-Dbin.perl@{perl}');
	is($status, 0, '-Svar.perl=bin.perl -Dbin.perl@{perl}: -D may select the file')
		or diag $out;
	($status, $out) = invoke('init', '-o', 'var-reserved', '-Dbin.sh', '-Svar.sh=bin.sh');
	is($status, 0, '-Dbin.sh -Svar.sh=bin.sh: -S fills the name that -D reserves') or diag $out;
	($status, $out) = invoke('init', '-o', 'var-unnamed', '-Svar.perl', '-Dbin.perl=/x');
	is($status, 0, '-Svar.perl names nothing, so -Dbin.perl=VALUE is fine') or diag $out;
	foreach my $case (
		[ [ '-Svar.perl=bin.perl', '-Dbin.perl=/x' ],
			qr/conflicting options: -Svar\.perl=bin\.perl and -Dbin\.perl/ ],
		[ [ '-Svar.perlpath=bin.perlpath', '-Dbin.perlpath=/x' ],
			qr/conflicting options: -Svar\.perlpath=bin\.perlpath and -Dbin\.perlpath/ ],
		[ [ '-Svar.sh=bin.sh', '-Dbin.sh' ],
			qr/conflicting options: -Svar\.sh=bin\.sh and -Dbin\.sh/ ],
		[ [ '-Svar.perl=a' ], qr/conflicting options: -Svar\.perl=a and -Sa/ ],
		[ [ '-Svar.perl=x', '-Svar.perlpath=x' ],
			qr/conflicting options: -Svar\.perlpath=x and -Svar\.perl=x/ ],
		[ [ '-Svar.perl=x', '-Svar.sh=x' ],
			qr/conflicting options: -Svar\.sh=x and -Svar\.perl=x/ ],
		[ [ '-Svar.perl=x=1' ], qr/-Svar\.perl="x=1": .x=1. should be a name/ ],
		[ [ '-Svar.bogus=1' ], qr/-Svar\.bogus: no such setting/ ],
	) {
		($status, $out) = invoke('init', '-o', 'var-bad', @{ $case->[0] });
		isnt($status, 0, "reject @{ $case->[0] }");
		like($out, $case->[1], '... and say why');
	}
}
# -Sopt.site_url and -Sopt.base_url: the options of the web preset
{
	mkdir 'opt-state' or die "mkdir opt-state: $!";
	my ($status, $out) = invoke('init', '-P', 'web', '-o', 'configure:opt-named',
		'-o', 'render:/dev/null', '-Sopt.site_url=site.url', '-Sopt/base_url=site.base');
	is($status, 0, '-Sopt.site_url=site.url -Sopt/base_url=site.base') or diag $out;
	like(slurp('opt-named'), qr/^# options: -P web -Sopt\.site_url=site\.url -Sopt\.base_url=site\.base$/m,
		'... in the options comment');
	SKIP: {
		eval { require Template; require RdKw::WwW::GenLib; 1; }
			or skip 'the web preset needs Template and RdKw::WwW::GenLib', 5;
		($status, $out) = invoke_configure('opt-named', '-q', '-DB=opt-state');
		is($status, 0, '... configure runs without that site URL, which is optional') or diag $out;
		unlike(slurp('opt-state/MY/option.mk'), qr/^site\.url=/m, '... and records none');
		is(system($^X, 'opt-named', '-q', '-DB=opt-state',
			'-Osite.url=https://example.test/x/'), 0, '... and runs with it');
		my %O = read_make('opt-state/MY/option.mk');
		is_deeply([ @O{qw( site/url site/base )} ], [ 'https://example.test', '/x/' ],
			'... which parse_base splits into the other');
		($status, $out) = invoke_configure('opt-named', '--help');
		like($out, qr/-Osite\.url +Absolute base URL/, '... and its help names them');
	}

	($status, $out) = invoke('init', '-P', 'web', '-o', 'configure:opt-default',
		'-o', 'render:/dev/null', '-Sopt.site_url=x', '-Sopt.site_url');
	is($status, 0, '-Sopt.site_url alone') or diag $out;
	like(slurp('opt-default'), qr/\(\$site_url, \$base_url\) = qw\( www\/site_url www\/base_url \)/,
		'... is the default again');
	foreach my $case (
		[ [ '-P', 'web', '-Sopt.site_url=' ],
			qr/-Sopt\.site_url="": `' should be a name, such as www\.site_url/ ],
		[ [ '-P', 'web', '-Sopt.base_url=a=1' ],
			qr/-Sopt\.base_url="a=1": `a=1' should be a name/ ],
		[ [ '-P', 'web', '-Sopt.base_url=www.site_url' ],
			qr/conflicting options: -Sopt\.site_url=www\.site_url and -Sopt\.base_url=www\.site_url/ ],
		[ [ '-Sopt.site_url=x' ], qr/-Sopt\.site_url needs the web preset/ ],
	) {
		($status, $out) = invoke('init', '-o', 'configure:opt-bad',
			'-o', 'render:/dev/null', @{ $case->[0] });
		isnt($status, 0, "reject @{ $case->[0] }");
		like($out, $case->[1], '... and say why');
	}
}

# The render JUST-NEEDs the files in MY/var of A, B, a, b and c, and
# MY/option.mk unless both of the URL options have files.  It does not
# JUST-NEED the files of the URL options, which are optional.
{
	foreach my $case (
		[ [qw( -P web )], [ '${B}/MY/option.mk' ],
			'web, without files: MY/option.mk alone' ],
		[ [qw( -P web -DA@ -Db@{bunny} -Dd@ )],
			[ '${B}/MY/option.mk', '${B}/MY/var/A', '${B}/MY/var/bunny' ],
			'A, and b by its alias; d is no variable that the render reads' ],
		[ [qw( -P web -Owww.site_url@ )], [ '${B}/MY/option.mk' ],
			'one URL option with a file: MY/option.mk stays, and no file of an option' ],
		[ [qw( -P web -Owww.site_url@{site} -Owww.base_url@ )],
			[ map { "\${B}/MY/opt/$_" } qw( site www/base_url ) ],
			'both URL options with files: no MY/option.mk' ],
		[ [qw( -P web -Owww@ )],
			[ map { "\${B}/MY/opt/$_" } qw( www/site_url www/base_url ) ],
			'... and so with the flag of their parent' ],
		[ [qw( -P web -Sopt.site_url=u.site -Ou.site@ -Owww.base_url@ )],
			[ map { "\${B}/MY/opt/$_" } qw( u/site www/base_url ) ],
			'the options that -Sopt.site_url and -Sopt.base_url name' ],
		[ [qw( -P web -Sopt.site_url=u.site -Owww.site_url@ -Owww.base_url@ )],
			[ '${B}/MY/option.mk' ], '... and no other' ],
		[ [qw( -P tem -D@ -Ox@ )],
			[ '${B}/MY/option.mk', map { "\${B}/MY/var/$_" } qw( A B a b c ) ],
			'tem: each variable, and no option' ],
	) {
		my ($args, $want, $name) = @$case;
		my ($status, $out) = invoke('init', '-q', '-f', @$args,
			'-o', 'configure:/dev/null', '-o', 'render:car-render');
		is($status, 0, "init @$args") or diag $out;
		my %I = read_deps('car-render');
		is_deeply($I{'JUST-NEED'} || [], $want, $name);
	}
}
chdir $root or die $!;
done_testing;
