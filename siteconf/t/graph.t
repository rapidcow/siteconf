#!perl
#
# t/graph.t - header paths, and edges to what we make ourselves

use strict;
use warnings;
use Test::More tests => 287;
use FindBin;
use lib "$FindBin::Bin/lib";
use E2E qw( lines );
use TestPaths qw( fs_surprise );
use TestDiag qw( fold );

use Cwd ();
use Encode ();
use File::Path qw( make_path );
use File::Spec;
use File::Temp qw( tempdir );
use RdKw::I18N::CodeSets ();
use RdKw::I18N::CodeSets::Functions qw( qq_ascii qq_unicode );
use RdKw::WwW::GenGenLib qw( write_make escape_dep );
use RdKw::WwW::SiteConf;
use RdKw::WwW::SiteConf::Builder ();
use RdKw::WwW::SiteConf::Makefile ();

# A recipe (runs) as bytes, which is all of it for a UTF-8 file system and
# nothing but ASCII
sub rb
{
	join '', map { "\t" . join("\n\t", @$_) . "\n" }
		RdKw::WwW::SiteConf::Builder::recipe_to_make(@_);
}

# A project in a directory of its own.  %f is name => contents.
sub project {
	my ($f, %D) = @_;
	my $dir = tempdir(CLEANUP => 1);
	$f->{'Makefile.in'} = "a.html b.css c.css: \${A}/x\n\tcp \${a}/\${\@} \${B}/\${b}/\${\@}\n"
		unless exists $f->{'Makefile.in'};
	for my $name (keys %$f) {
		(my $d = "$dir/$name") =~ s!/[^/]*\z!!;
		make_path($d);
		open my $fh, '>', "$dir/$name" or die "$name: $!";
		print $fh $f->{$name};
		close $fh or die;
	}
	make_path("$dir/" . ($D{B} || '.') . "/MY");
	write_make("$dir/" . ($D{B} || '.') . "/MY/config.mk", {
		A => '.', B => '.', a => 'html', b => 'site', c => $D{c} || $D{b} || 'site',
		R => "$dir/Makefile.in", F => "$dir/MANIFEST", e => '.ok', %D }, prog => 'test');
	$f->{x} = '' ;
	open my $fh, '>', "$dir/x" or die; close $fh;
	$dir;
}
sub plan_of {
	my ($dir, $B) = @_;
	slashed(RdKw::WwW::SiteConf->new(B => $B || $dir, quiet => 1, S => { clean => 'clean' })->plan);
}

# The plan, with its host paths written as the expected values here
# have them: with `/' between directories (see slash_path)
sub slashed
{
	my ($plan) = @_;
	my $slash = \&RdKw::WwW::SiteConf::Builder::slash_path;
	foreach my $node (values %{ $plan->{node} }) {
		defined $node->{$_} and $node->{$_} = $slash->($node->{$_}) foreach qw( apath bpath );
		$node->{deps} = [ map { $slash->($_) } @{ $node->{deps} } ];
	}
	foreach my $dir (@{ $plan->{dirs} }) {
		$dir->{$_} = $slash->($dir->{$_}) foreach qw( dir marker );
	}
	foreach my $rule (@{ $plan->{clean} }) {
		$rule->{files} = [ map { $slash->($_) } @{ $rule->{files} } ];
	}
	$plan;
}
my $manifest = "MAKE all\n\tNEED a.html\n";
# The source of a.html as a host path, which is how a message names it
my $a_html = File::Spec->canonpath('html/a.html');

# --- continued target and dependency lists (including tab indentation)
{
	my $recipe = "\tcp \${a}/\${\@} \\\n\t  \${B}/\${b}/\${\@}\n";
	my $dir = project({
		MANIFEST => $manifest,
		'Makefile.in' => "# rules\n\na.html \\\n\t b.css \\\n  c.css: \\\n\t\${A}/x \\\n  \${A}/y\n" . $recipe,
		'html/a.html' => '', y => '',
	});
	my $sc = RdKw::WwW::SiteConf->new(B => $dir, quiet => 1);
	my $rules = $sc->_read_rules;
	is_deeply([sort keys %$rules], [qw(a.html b.css c.css)], 'continued target list');
	is_deeply($rules->{'b.css'}->{deps}, [qw(x y)], 'continued dependencies and substitution');
	is($rules->{'c.css'}->{line}, 3, 'rule records its first physical line');
	is(rb($rules->{'a.html'}->{recipe}), "\tcp html/a.html \\\n\t  site/a.html\n",
		'recipe continuations are preserved');
	my $plan = slashed($sc->plan);
	is_deeply($plan->{node}->{'a.html'}->{deps}, [qw(html/a.html x y site/.ok)],
		'continued rule participates in the build graph');

	# comment lines between the pieces of a header are skipped
	$dir = project({
		MANIFEST => $manifest,
		'Makefile.in' => "a.html \\\n  # one\n b.css \\\n\t: \\\n# two\n    # three\n\t\${A}/x\n" . $recipe,
		'html/a.html' => '',
	});
	$rules = RdKw::WwW::SiteConf->new(B => $dir, quiet => 1)->_read_rules;
	is_deeply([sort keys %$rules], [qw(a.html b.css)], 'comments inside a continued target list');
	is_deeply($rules->{'b.css'}->{deps}, ['x'], 'comments before the dependencies');

	# ... but a # that is not followed by a space is not a comment
	$dir = project({
		MANIFEST => $manifest,
		'Makefile.in' => "a.html: x \\\n  #y \\\n  # c\n  z\n" . $recipe,
	});
	$rules = RdKw::WwW::SiteConf->new(B => $dir, quiet => 1)->_read_rules;
	{
		no warnings 'qw';
		is_deeply($rules->{'a.html'}->{deps}, [qw(x #y z)], '#y is a word, "# c" a comment');
	}

	# a `;' begins the recipe, and a tab line goes on with it
	$dir = project({
		MANIFEST => $manifest,
		'Makefile.in' => "a.html b.css: \${A}/x \${A}/\${e:S/;/,/} ; cp \${a}/\${\@} \${B}/\${b}/\${\@}\n"
			. "\ttouch \${B}/\${b}/\${\@}\n"
			. "c.css: \${A}/x;echo \"a; b\"\n",
		'html/a.html' => '', y => '',
	});
	$rules = RdKw::WwW::SiteConf->new(B => $dir, quiet => 1)->_read_rules;
	is_deeply($rules->{'a.html'}->{deps}, [qw(x .ok)], 'a ; ends the prerequisites (but not in a \${...})');
	is(rb($rules->{'a.html'}->{recipe}), "\tcp html/a.html site/a.html\n\ttouch site/a.html\n",
		'... and begins the recipe, which a tab line goes on with');
	is_deeply($rules->{'c.css'}->{deps}, ['x'], '... touching or not');
	is(rb($rules->{'c.css'}->{recipe}), "\techo \"a; b\"\n", '... and only the first ;');

	# ... and ${U+003B} is a ; that ends nothing, in :S too (where a
	# lexer that split at the character would split)
	$dir = project({
		MANIFEST => $manifest,
		'Makefile.in' => "x.y: \${A}/\${\@:S/./\${U+003B}/} \${A}/\${\@:S/x/\${U+003B}/:S/\${U+003B}/,/}"
			. " ; echo \${\@:S/./\${U+003B}/} \${U+003B} done\n",
	});
	$rules = RdKw::WwW::SiteConf->new(B => $dir, quiet => 1)->_read_rules;
	is_deeply([keys %$rules], ['x.y'], '${U+003B} in :S/old/ and :S/new/ ends no prerequisites');
	is_deeply($rules->{'x.y'}->{deps}, ['x;y', ',.y'], '... and is a ;');
	is(rb($rules->{'x.y'}->{recipe}), "\techo x;y ; done\n", '... which is in the recipe as it is');

	for my $case (
		["a.html: x ; true\n\ttrue\na.html: ; false\n", qr/line 3: more than one recipe/],
		["# rules\na.html \\\n  b.css: \${missing}\n", qr/line 2: undefined variable/],
		["# rules\na.html: \\\n", qr/line 2: unfinished line continuation/],
	) {
		my $bad = project({ MANIFEST => $manifest, 'Makefile.in' => $case->[0] });
		eval { plan_of($bad); };
		like($@, $case->[1], 'continued-rule error identifies the starting line');
	}
}

# --- a continuation is a fold run, cut off before expansion: a blank
# that ${U+0020} expands to is text, and not part of the fold
{
	my $dir = project({
		MANIFEST => $manifest,
		'Makefile.in' => <<"MK",
a.html: \${A}/x
\techo a\${U+0020}\\
\tb \\
\t  c \$\$HOME
MK
		'html/a.html' => '',
	});
	my $rules = RdKw::WwW::SiteConf->new(B => $dir, quiet => 1)->_read_rules;
	my $recipe = $rules->{'a.html'}->{recipe};
	is_deeply([ map { [ map { [ @$_[0, 1] ] } @$_ ] } @$recipe ], [ [
		[ text => 'echo a ' ], [ fold => "\\\n" ], [ text => 'b' ],
		[ fold => " \\\n" ], [ text => '  c $$HOME' ],
	] ], 'one logical line: the folds hold the blanks written before the backslash');
	is(rb($recipe), "\techo a b \\\n\t  c \$\$HOME\n",
		'recipe_to_make: a fold without blanks joins the lines, and one with blanks stays');
	is_deeply([ RdKw::WwW::SiteConf::Builder::recipe_to_shell($recipe) ],
		[ [ '', 'echo a b   c $HOME' ] ], 'recipe_to_shell: folds keep their blanks, and $$ is $');
}

# --- a continuation line loses exactly one leading tab
{
	my $dir = project({
		MANIFEST => $manifest,
		'Makefile.in' => <<"MK",
a.html: \${A}/x
\tcd x && \\
\t\tcp a b
MK
		'html/a.html' => '',
	});
	my $rules = RdKw::WwW::SiteConf->new(B => $dir, quiet => 1)->_read_rules;
	is_deeply([ RdKw::WwW::SiteConf::Builder::recipe_to_shell($rules->{'a.html'}->{recipe}) ],
		[ [ '', "cd x && \tcp a b" ] ], 'recipe_to_shell: the second tab of a continuation line stays');
}

# --- an edge to what we make: it is made, and first
{
	my $dir = project({
		MANIFEST => $manifest,
		'html/a.html' => lines( HAVE => [qw[ ${A}/${a}/a.html ]], 'JUST-NEED' => [qw[ ${B}/${b}/b.css ]] ),
		'html/b.css' => lines( HAVE => [qw[ ${A}/${a}/b.css ]], 'JUST-NEED' => [qw[ ${B}/${b}/c.css ]] ),
		'html/c.css' => lines( HAVE => [qw[ $A/$a/c.css ]] ),
	});
	my $plan = plan_of($dir);
	is_deeply($plan->{order}, [qw( c.css b.css a.html )],
		'what is needed is made first');
	is_deeply($plan->{goals}->[0]->{files}, ['a.html'], 'but the goal retains its declared files');
	is_deeply($plan->{node}->{'a.html'}->{deps}, [qw( html/a.html x site/b.css site/.ok )],
		'a.html needs site/b.css') or diag explain $plan->{node}->{'a.html'}->{deps};
	is_deeply($plan->{node}->{'b.css'}->{deps}->[2], 'site/c.css', 'and so on');
	ok(!grep({ /^MY\//; } @{ $plan->{node}->{'a.html'}->{deps} }), 'no MY/ in it');
}

# --- an absolute B: ${B}/${b}/x is still something we make
{
	my $dir = project({
		MANIFEST => $manifest,
		'html/a.html' => lines( HAVE => [qw[ ${A}/${a}/a.html ]], 'JUST-NEED' => [qw[ ${B}/${b}/b.css ]] ),
		'html/b.css' => lines( HAVE => [qw[ ${A}/${a}/b.css ]] ),
	}, B => 'build');
	for my $B ("$dir/build", Cwd::abs_path("$dir/build")) {
		write_make("$dir/build/MY/config.mk", {
			A => '..', B => $B, a => 'html', b => 'site', c => 'site',
			R => "$dir/Makefile.in", F => "$dir/MANIFEST", e => '.ok' }, prog => 'test');
		my $plan = eval { plan_of($dir, "$dir/build") };
		ok($plan && $plan->{order} && "@{ $plan->{order} }" eq 'b.css a.html',
			"B = $B: its own files are made first") or diag $@;
	}
}

# --- a tool is a path from the project root, whatever B is
{
	for my $tool ('render', '${A}/render') {
		my $dir = project({
			MANIFEST => $manifest,
			'Makefile.in' => "a.html: $tool\n\tcp \${a}/\${\@} \${B}/\${b}/\${\@}\n",
			'html/a.html' => lines( HAVE => [qw[ ${A}/${a}/a.html ]] ),
			render => '',
		}, B => 'build', A => '..');
		my $plan = eval { plan_of($dir, "$dir/build") };
		ok($plan, "tool `$tool', B = build") or diag $@;
		like($plan ? "@{ $plan->{node}->{'a.html'}->{deps} }" : '', qr!\A\.\./html/a\.html \.\./render\b!,
			'... is seen from the build dir');
	}
}

# --- a cycle
{
	my $dir = project({
		MANIFEST => "MAKE all\n\tNEED b.css\n",
		'html/b.css' => lines( 'JUST-NEED' => [qw[ ${B}/${b}/c.css ]] ),
		'html/c.css' => lines( 'JUST-NEED' => [qw[ ${B}/${b}/b.css ]] ),
	});
	ok(!eval { plan_of($dir); 1; }, 'cycle: dies');
	like($@, qr/dependency cycle: `b\.css' -> `c\.css' -> `b\.css'/, '... showing it');
}

# --- an edge to something that cannot be made
{
	my $dir = project({
		MANIFEST => "MAKE all\n\tNEED a.html\n\tWANT b.css\n",
		'html/a.html' => lines( 'JUST-NEED' => [qw[ ${B}/${b}/c.css ]] ),
		'html/b.css' => lines( 'JUST-WANT' => [qw[ ${B}/${b}/c.css ]] ),
		# no html/c.css
	});
	ok(!eval { plan_of($dir); 1; }, 'NEED of the unmakeable: dies');
	my ($c_css, $c_src) = map { File::Spec->canonpath($_) } qw( site/c.css html/c.css );
	like(fold($@), qr/^E: goal `all' NEEDs `a\.html' \(in \S*MANIFEST'? line 2\), but cannot be made:\nE:   NEEDs `\Q$c_css\E' \(in header of `\Q$a_html\E' line 2\), but cannot be made:\nE:     source `\Q$c_src\E' is missing \(rule at \S*Makefile\.in'? line 1\)\.\n/m,
		'... and why, a cause per line, deeper as it goes');

	$dir = project({
		MANIFEST => "MAKE all\n\tNEED b.css\n\tWANT a.html\n",
		'html/b.css' => "",
		'html/a.html' => lines( 'JUST-NEED' => [qw[ ${B}/${b}/c.css ]] ),
	});
	my $plan = plan_of($dir);
	is_deeply($plan->{goals}->[0]->{files}, ['b.css'], 'WANT of what needs the unmakeable: dropped');
}

# --- what a header may specify
sub bad {
	my ($header, $re, $what) = @_;
	my $dir = project({ MANIFEST => $manifest, 'html/a.html' => $header });
	ok(!eval { plan_of($dir); 1; }, "$what: dies");
	like($@, $re, "$what: reports the reason");
}
bad(lines( HAVE => [qw[ a.html ]] ), qr/^.+: You HAVE `a\.html'.*\n^.+: but I got `\Q$a_html\E'/m, 'HAVE is the path from the root');
bad(lines( HAVE => [qw[ ${A}/${a}/b.html ]] ), qr/but I got `\Q$a_html\E'/, 'HAVE of another file');
bad(lines( NEED => [qw[ ${b}/b.css ]] ), qr/\$\{b\} is relative to \$\{B\}/, 'bare ${b}');
bad(lines( NEED => [qw[ $b/b.css ]] ), qr/\$\{b\} is relative to \$\{B\}/, 'bare $b');
bad(lines( NEED => [qw[ ${z}/b.css ]] ), qr/no such variable \$\{z\}/, 'no such variable');
{
	my $dir = project({
		MANIFEST => $manifest,
		'html/a.html' => lines( HAVE => [qw[ ${A}/${a}/a.html ]], NEED => [qw[ ${tem}/base/head.html ]] ),
		'temple/base/head.html' => '',
	}, tem => 'temple');
	my $plan = eval { plan_of($dir) };
	ok($plan && grep({ $_ eq 'temple/base/head.html'; } @{ $plan->{node}->{'a.html'}->{deps} }),
		'any configured variable: ${tem}') or diag $@;
}
bad(lines( NEED => [qw[ x$/y ]] ), qr/stray \$/, 'stray dollar');
bad(lines( NEED => [qw[ MY/option.mk ]] ), qr/\(is it `\$\{B\}\/MY\/option\.mk'\?\)/, 'the old MY/');

{
	my $dir = project({
		MANIFEST => $manifest,
		'html/a.html' => lines( HAVE => [qw[ $A/$a/a.html ]], NEED => [qw[ ${A}/x x ]], 'JUST-NEED' => [qw[ ${B}/MY/config.mk ]] ),
	});
	ok(eval { plan_of($dir); 1; }, '${A}, JUST-NEED of ${B}/MY, and plain names are fine') or diag $@;
}

# --- out of tree: the root is not where the build is
{
	my $dir = project({
		MANIFEST => $manifest,
		'html/a.html' => lines( HAVE => [qw[ ${A}/${a}/a.html ]], NEED => [qw[ x ]], 'JUST-NEED' => [qw[ ${B}/MY/config.mk ${B}/${b}/b.css ]] ),
		'html/b.css' => "",
	}, A => '..', B => 'build');
	my $plan = plan_of($dir, "$dir/build");
	is($plan->{node}->{'a.html'}->{apath}, '../html/a.html', 'apath is seen from the build dir');
	is_deeply($plan->{node}->{'a.html'}->{deps},
		[qw( ../html/a.html ../x MY/config.mk site/b.css site/.ok )],
		'and so are the rest') or diag explain $plan->{node}->{'a.html'}->{deps};
}

# --- b is the build dir itself (-Db=.)
{
	my $dir = project({
		MANIFEST => $manifest,
		'Makefile.in' => "a.html b.css: \${A}/x\n\tcp \${a}/\${\@} \${B}/\${b}/\${\@}\n",
		'html/a.html' => lines( HAVE => [qw[ ${A}/${a}/a.html ]], 'JUST-NEED' => [qw[ ${B}/MY/config.mk ${B}/${b}/b.css ]] ),
		'html/b.css' => '',
	}, b => '.');
	my $plan = eval { plan_of($dir) };
	ok($plan, 'b = `.\': plans') or diag $@;
	is_deeply($plan->{node}->{'a.html'}->{kids}, ['b.css'],
		'b = `.\': what we make is an edge') if $plan;
	ok(!$plan->{node}->{'MY/config.mk'}, 'b = `.\': MY/config.mk is not ours to make') if $plan;
}

# --- a is the root itself (-Da=.)
{
	my $dir = project({
		MANIFEST => $manifest,
		'a.html' => lines( HAVE => [qw[ ${A}/${a}/a.html ]], 'JUST-NEED' => [qw[ ${B}/${b}/b.css ]] ),
		'b.css' => '',
	}, a => '.');
	my $plan = eval { plan_of($dir) };
	ok($plan, 'a = `.\': plans') or diag $@;
	is($plan->{node}->{'a.html'}->{apath}, 'a.html', 'a = `.\': apath') if $plan;
	is_deeply($plan->{node}->{'a.html'}->{kids}, ['b.css'], 'a = `.\': HAVE agrees, and edges') if $plan;
}

# --- dependencies declared by the rule's tool headers
{
	my $rules = "a.html: \${A}/gen/tool \${A}/plain\n\tgen/tool \${a}/\${\@} \${B}/\${b}/\${\@}\n";
	my %f = (
		MANIFEST => $manifest,
		'Makefile.in' => $rules,
		'html/a.html' => lines( HAVE => [qw[ ${A}/${a}/a.html ]] ),
		'gen/tool' => lines( HAVE => [qw[ gen/tool ]], NEED => [qw[ gen/lib/Mod.pm ]], 'JUST-NEED' => [qw[ ${B}/MY/option.mk ]],
			WANT => [qw[ gen/maybe ]] ) . "print 1;\n",
		'gen/lib/Mod.pm' => "1;\n",
		'MY/option.mk' => '',
		plain => "no header here\n",
	);
	my $dir = project({ %f });
	my $plan = eval { plan_of($dir) };
	ok($plan, 'tools: plans') or diag $@;
	is_deeply($plan->{node}->{'a.html'}->{deps},
		[qw( html/a.html gen/tool plain gen/lib/Mod.pm MY/option.mk site/.ok )],
		'tools: a header NEED is an edge, a missing WANT is not, no header is fine') if $plan;

	my %g = %f;
	delete $g{'gen/lib/Mod.pm'};
	$dir = project(\%g);
	eval { plan_of($dir); };
	my ($mod, $tool) = map { File::Spec->canonpath($_) } qw( gen/lib/Mod.pm gen/tool );
	like(fold($@), qr/NEEDs `\Q$mod\E' \(in header of `\Q$tool\E' line 3\), which we don't seem to have/, 'tools: a missing NEED is fatal');

	$dir = project({ %f, 'gen/tool' => lines( HAVE => [qw[ gen/other ]] ) });
	eval { plan_of($dir); };
	like($@, qr/\Q$tool\E: You HAVE `gen\/other'.*\nE: but I got `\Q$tool\E' from the rule for `a\.html' \(\S*Makefile\.in'? line 1\)\?/, 'tools: HAVE must agree');

	$dir = project({ %f, 'gen/tool' => "\x00\x01\x02# NEED: nowhere\n" x 4 });
	$plan = eval { plan_of($dir) };
	ok($plan && !grep({ $_ eq 'nowhere'; } @{ $plan->{node}->{'a.html'}->{deps} }),
		'tools: a binary is not read') or diag $@;
}

# --- with or without ${A}, absolute or not: the same file
{
	my %f = (
		MANIFEST => $manifest,
		'Makefile.in' => "a.html: \${A}/gen/tool\n\tgen/tool\n",
		'gen/tool' => '',
	);
	for my $A ('..', 'abs') {
		for my $have ('gen/tool', '${A}/gen/tool', '$A/./gen//tool') {
			my $dir = project({ %f, 'gen/tool' => lines( HAVE => [ $have ] ),
				'html/a.html' => lines( HAVE => [qw[ ${A}/${a}/a.html ]] ) }, B => 'build');
			write_make("$dir/build/MY/config.mk", {
				A => $A eq 'abs' ? $dir : $A, B => 'build', a => 'html', b => 'site', c => 'site',
				R => "$dir/Makefile.in", F => "$dir/MANIFEST", e => '.ok' }, prog => 'test');
			my $plan = eval { plan_of($dir, "$dir/build") };
			ok($plan, "A = $A: tool HAVE $have") or diag $@;
		}
	}

	# Absolute A, logically: a symlink under the root (for example, to an annex)
	# is not followed, and neither is a root reached through one.
SKIP:	{
		eval { symlink("",""); 1; } or skip "No symlink", 2;

		my $ext = tempdir(CLEANUP => 1);
		my $link = tempdir(CLEANUP => 1) . '/root';
		my $dir = project({ %f, 'html/a.html' => lines( HAVE => [qw[ ${A}/${a}/a.html ]] ) },
			B => 'build');
		unlink "$dir/gen/tool"; rmdir "$dir/gen" or die "rmdir: $!";
		open my $fh, '>', "$ext/tool" or die;
		print $fh lines( HAVE => [qw[ gen/tool ]] );
		close $fh or die;
		symlink($ext, "$dir/gen") && symlink($dir, $link) or die "symlink: $!";
		for my $A ($dir, $link) {
			write_make("$dir/build/MY/config.mk", {
				A => $A, B => 'build', a => 'html', b => 'site', c => 'site',
				R => "$dir/Makefile.in", F => "$dir/MANIFEST", e => '.ok' }, prog => 'test');
			my $plan = eval { plan_of($dir, "$dir/build") };
			ok($plan, ($A eq $dir ? 'absolute A' : 'A through a symlink')
				. ': symlinked gen/ is not resolved') or diag $@;
		}
	}

	# a is absolute (out of tree): ${A}/${a} is still ${a}
	my $src = tempdir(CLEANUP => 1);
	for my $f ('a.html', 'b.css') {
		open my $fh, '>', "$src/$f" or die;
		print $fh lines( HAVE => [ $f eq 'a.html' ? '${A}/${a}/a.html' : '${a}/b.css' ],
			NEED => $f eq 'a.html' ? [qw[ ${A}/${a}/b.css ]] : [] );
		close $fh or die;
	}
	my $dir = project({ MANIFEST => $manifest, 'Makefile.in' => "a.html:\n\tcp\n" }, a => $src);
	my $plan = eval { plan_of($dir) };
	ok($plan, 'absolute a: HAVE with or without ${A}') or diag $@;
	my $b_css = RdKw::WwW::SiteConf::Builder::slash_path("$src/b.css");
	ok($plan && grep({ $_ eq $b_css; } @{ $plan->{node}->{'a.html'}->{deps} }),
		'absolute a: ${A}/${a}/x NEEDs the right file') or diag explain $plan->{node}->{'a.html'}->{deps};
}

# --- _target, by b
{
	my $sc = sub { bless { D => { b => $_[0] }, rules => { x => 1, 'd/x' => 1 } }, 'RdKw::WwW::SiteConf' };
	my $dot = $sc->('.');
	is($dot->_target('x'), 'x', 'b = `.\': a file');
	is($dot->_target('d/x'), 'd/x', 'b = `.\': a file in a directory');
	ok(!defined $dot->_target('y'), 'b = `.\': no rule, not ours');
	ok(!defined $dot->_target($_), "b = `.': `$_' is not ours") for '.', '..', '../x', '/x', 'MY/config.mk', 'MY/option.mk';
	is($sc->('site')->_target('site/x'), 'x', 'b = site: a file');
	ok(!defined $sc->('site')->_target('x'), 'b = site: outside');
	# Where `\' separates directories, a host path names a file by its key.
	local $RdKw::WwW::SiteConf::Builder::BACKSLASH_DIRS = 1;
	is($sc->('site')->_target('site\\x'), 'x', 'b = site, on MSWin32: a file');
	is($dot->_target('d\\x'), 'd/x', 'b = `.\', on MSWin32: a file in a directory');
	ok(!defined $sc->('site')->_target('site2\\x'), 'b = site, on MSWin32: outside');
}

# --- the first prerequisite, if in ${a}, is the source: nothing is implied
{
	my @form = ('${a}/${@:R}', '$a/${@:R}');
	for my $form (@form) {
		my $dir = project({
			MANIFEST => "MAKE all\n\tNEED p/x.md.html\n",
			'Makefile.in' => "p/x.md.html: $form \${A}/x\n\tconv \${<} \${.IMPSRC} \${\@}\n",
			'html/p/x.md' => '',
		});
		my $plan = plan_of($dir);
		is_deeply($plan->{node}->{'p/x.md.html'}->{deps}, [qw(html/p/x.md x site/p/.ok)],
			"source listed first: $form (no html/p/x.md.html needed)");
		is(rb($plan->{node}->{'p/x.md.html'}->{recipe}), "\tconv p/x.md p/x.md p/x.md.html\n",
			'${<} is the source, relative to ${a}') if $form eq $form[0];
	}

	# not first: an ordinary prerequisite, and the implied source stays
	my $dir = project({
		MANIFEST => "MAKE all\n\tNEED a.html\n",
		'Makefile.in' => "a.html: \${A}/x \${a}/b.css\n\ttrue\n",
		'html/a.html' => '', 'html/b.css' => '',
	});
	is_deeply(plan_of($dir)->{node}->{'a.html'}->{deps}, [qw(html/a.html x html/b.css site/.ok)],
		'a source that is not first is a prerequisite');

	# ${a}/${@} is the implied source, written explicitly
	$dir = project({
		MANIFEST => $manifest,
		'Makefile.in' => "a.html: \${a}/\${\@} \${A}/x\n\ttrue\n",
		'html/a.html' => '',
	});
	is_deeply(plan_of($dir)->{node}->{'a.html'}->{deps}, [qw(html/a.html x site/.ok)],
		'${a}/${@} is the implied source');

	# its header HAVE is checked against the source it has
	$dir = project({
		MANIFEST => "MAKE all\n\tNEED s.css\n",
		'Makefile.in' => "s.css: \${a}/s.scss\n\ttrue\n",
		'html/s.scss' => lines( HAVE => [qw[ ${A}/${a}/s.scss ]] ),
	});
	is_deeply(plan_of($dir)->{node}->{'s.css'}->{deps}, [qw(html/s.scss site/.ok)],
		'a HAVE of the source it has');
	$dir = project({
		MANIFEST => "MAKE all\n\tNEED s.css\n",
		'Makefile.in' => "s.css: \${a}/s.scss\n\ttrue\n",
		'html/s.scss' => lines( HAVE => [qw[ ${A}/${a}/s.css ]] ),
	});
	eval { plan_of($dir); };
	my $s_scss = File::Spec->canonpath('html/s.scss');
	like($@, qr/You HAVE .*s\.css.*but I got `\Q$s_scss\E'/s, 'a HAVE of another');

	# the source is missing
	$dir = project({
		MANIFEST => "MAKE all\n\tNEED s.css\n",
		'Makefile.in' => "s.css: \${a}/s.scss\n\ttrue\n",
	});
	eval { plan_of($dir); };
	like($@, qr/source `\Q$s_scss\E' is missing/, 'diagnostic identifies the missing source');

	# ... according to CodeSets names: "quoted" if not ASCII, and with
	# \x{...} under diag ascii (the files are UTF-8, as are the names)
SKIP:	{
		my $why = fs_surprise("r\xc3\xa9sum\xc3\xa9.scss", tempdir(CLEANUP => 1));
		skip "file system: $why", 3 if defined $why;
		$dir = project({
			MANIFEST => Encode::encode('UTF-8', "MAKE all\n\tNEED r\x{e9}sum\x{e9}.css\n"),
			'Makefile.in' => Encode::encode('UTF-8',
				"r\x{e9}sum\x{e9}.css: \${a}/r\x{e9}sum\x{e9}.scss\n\ttrue\n"),
		});
		my $src = File::Spec->canonpath("html/r\x{e9}sum\x{e9}.scss");
		my ($unicode, $ascii) = (qq_unicode($src, 'UTF-8'), qq_ascii($src));
		my $cs = RdKw::I18N::CodeSets->locale->new(filesys => 'UTF-8', stderr => 'UTF-8');
		{
			local $RdKw::I18N::CodeSets::LOCALE = $cs->new(diag => 'unicode');
			eval { plan_of($dir); };
			like($@, qr/source \Q$unicode\E is missing/,
				'a name that is not ASCII is "quoted"');
		}
		{
			local $RdKw::I18N::CodeSets::LOCALE = $cs->new(diag => 'ascii');
			eval { plan_of($dir); };
			like($@, qr/source \Q$ascii\E is missing/,
				'... and formatted in ASCII under diag ascii');
			like($@, qr/\A[\x00-\x7f]*\z/, '... as is everything else');
		}
	}
	# (a quote in it would confuse `the quotes')
	$dir = project({ MANIFEST => "MAKE all\n\tNEED /it's.css\n" });
	eval { plan_of($dir); };
	like($@, qr/file name "\/it's\.css" must be relative/, 'a name with a quote is "quoted"');

	# ${<} cannot be in a prerequisite
	$dir = project({ MANIFEST => $manifest, 'Makefile.in' => "a.html: \${<}\n\ttrue\n" });
	eval { plan_of($dir); };
	like($@, qr/line 1: misplaced \$\{<\} \(not in a recipe\)/, '${<} in prerequisites');
}

# --- ${a} alone as the first prerequisite: no source, nothing implied
{
	for my $form ('${a}', '${a}/', '${a}///', '$a/') {
		my $dir = project({
			MANIFEST => "MAKE all\n\tNEED stamp\n",
			'Makefile.in' => "stamp: $form \${A}/x\n\ttouch \${\@}\n",
		});
		my $plan = eval { plan_of($dir) };
		ok($plan, "no source: $form") or diag $@;
		is_deeply($plan && $plan->{node}->{stamp}->{deps}, [qw(x site/.ok)],
			'... nothing from html/ is needed');
		ok($plan && $plan->{node}->{stamp}->{nosrc}, '... and the node records the missing source');
	}

	# ${A}// is not ${A}/: the slashes may not come between the symbols,
	# so this is the absolute path /html/q.html, not a source
	my $abs = project({
		MANIFEST => "MAKE all\n\tNEED p.html\n",
		'Makefile.in' => "p.html: \${A}//\${a}/q.html\n\ttrue\n",
		'html/p.html' => '', 'html/q.html' => '',
	});
	eval { plan_of($abs); };
	my $q_html = File::Spec->canonpath('/html/q.html');
	like($@, qr/NEEDs `\Q$q_html\E'/, '${A}//${a}/ is not a source');

	# ${A}/ in front: an ordinary prerequisite, and ${a}/${@} is still implied
	foreach my $form ('${A}/${a}/${@:S/.html$/.md/}', '$A/$a/${@:R}.md') {
		my $dir = project({
			MANIFEST => "MAKE all\n\tNEED x.html\n",
			'Makefile.in' => "x.html: $form\n\ttrue\n",
			'html/x.html' => '', 'html/x.md' => '',
		});
		my $plan = eval { plan_of($dir) } or diag $@;
		is_deeply($plan && $plan->{node}->{'x.html'}->{deps}, [qw( html/x.html html/x.md site/.ok )],
			"$form first is no source: it adds to html/x.html");
	}
	{
		my $dir = project({
			MANIFEST => "MAKE all\n\tNEED x.html\n",
			'Makefile.in' => "x.html: JUST:\${A}/\${B}/\${b}/y\n\ttrue\ny: \n\ttrue\n",
			'html/x.html' => '', 'html/y' => '',
		});
		my $rule = RdKw::WwW::SiteConf->new(B => $dir, quiet => 1)->_read_rules;
		ok(!defined $rule->{'x.html'}->{src} && !defined $rule->{'x.html'}->{impsrc},
			'${A}/${B}/${b}/... first is no source either');
	}

	# not first: the directory, as a prerequisite, like before
	my $dir = project({
		MANIFEST => "MAKE all\n\tNEED a.html\n",
		'Makefile.in' => "a.html: \${A}/x \${a}\n\ttrue\n",
		'html/a.html' => '',
	});
	is_deeply(plan_of($dir)->{node}->{'a.html'}->{deps}, [qw(html/a.html x html site/.ok)],
		'${a} that is not first is just a prerequisite');

	# ${<} has no source path to expand
	$dir = project({
		MANIFEST => "MAKE all\n\tNEED stamp\n",
		'Makefile.in' => "stamp: \${a}/\n\ttouch \${<}\n",
	});
	eval { plan_of($dir); };
	like($@, qr/line 2: undefined \$\{<\} \(suppressed by \$\{a\}\)/, '${<} without a source');

	# what follows ${a}/ is read as it was written, any slashes between
	$dir = project({
		MANIFEST => "MAKE all\n\tNEED p/x.html\n",
		'Makefile.in' => "p/x.html: \${a}//\$\@ \${A}/x\n\ttrue\n",
		'html/p/x.html' => '',
	});
	is_deeply(plan_of($dir)->{node}->{'p/x.html'}->{deps}, [qw(html/p/x.html x site/p/.ok)],
		'${a}//$@ is the source (a bare $@ is the target)');

	# targets: equivalent paths, with varying slashes
	for my $form ('x.html', '${b}/x.html', '${B}/${b}//x.html', '$b/x.html') {
		$dir = project({
			MANIFEST => "MAKE all\n\tNEED x.html\n",
			'Makefile.in' => "$form:\n\ttrue\n",
			'html/x.html' => '',
		});
		my $plan = eval { plan_of($dir) };
		ok($plan, "target: $form") or diag $@;
	}
	$dir = project({
		MANIFEST => "MAKE all\n\tNEED x.html\n",
		'Makefile.in' => "\${A}/x.html:\n\ttrue\n",
		'html/x.html' => '',
	});
	eval { plan_of($dir); };
	like($@, qr/target is not preceded by a legal prefix/, 'a target in ${A} is still not a target');
}

# --- the cache: ${c}
{
	my $rules = "\${c}/x.md.html: \${a}/\${\@:R}\n\tpandoc -o \${B}/\${c}/\${\@} \${<}\n"
		. "x.html: JUST:\${B}/\${c}/x.md.html\n\tcp \${B}/\${c}/x.md.html \${B}/\${b}/\${\@}\n";
	my %f = (
		MANIFEST => "MAKE all\n\tNEED x.html\n",
		'Makefile.in' => $rules,
		'html/x.md' => '',
		'html/x.html' => lines( 'JUST-NEED' => [qw[ ${B}/${c}/x.md.html ]] ),
	);
	my $dir = project({%f}, c => 'cache/deep');
	my $plan = plan_of($dir);
	is_deeply($plan->{order}, ['${c}/x.md.html', 'x.html'], 'the cache is made first');
	my $c = $plan->{node}->{'${c}/x.md.html'};
	is($c->{bpath}, 'cache/deep/x.md.html', 'cache target is in ${c}');
	is_deeply($c->{deps}, [qw(html/x.md cache/deep/.ok)], 'no implied html/x.md.html');
	is(rb($c->{recipe}), "\tpandoc -o cache/deep/x.md.html x.md\n"
		=> '${@} is the name after ${c}/; ${B}/${c} too');
	is_deeply($plan->{node}->{'x.html'}->{kids}, ['${c}/x.md.html'], 'the site depends on the cache');
	is($plan->{node}->{'x.html'}->{bpath}, 'site/x.html', 'and is still in ${b}');
	is_deeply([map { $_->{dir} } @{ $plan->{dirs} }], [qw(cache cache/deep site)],
		'all of ${c} gets a marker, the parents first');
	is_deeply($plan->{goals}->[0]->{files}, ['x.html'], 'only the site is a goal');
	is_deeply($plan->{clean}->[0]->{files}, ['site/x.html'],
		'clean leaves the cache alone');
	$plan = slashed(RdKw::WwW::SiteConf->new(B => $dir, quiet => 1,
		S => { purge => 'purge' })->plan);
	is_deeply($plan->{clean}->[0]->{files}, ['cache/deep/x.md.html', 'site/x.html'],
		'... but -Spurge takes it');

	# c defaults to b: then ${c}/x is x, the same node
	$dir = project({%f});
	$plan = plan_of($dir);
	is_deeply($plan->{order}, [qw(x.md.html x.html)], 'with no ${c}, it is ${b}');
	is($plan->{node}->{'x.md.html'}->{bpath}, 'site/x.md.html', 'in the site');

	# ${b}/ explicitly selects the default target directory
	$dir = project({ MANIFEST => $manifest,
		'Makefile.in' => "\${b}/a.html: \${A}/x\n\ttrue\n", 'html/a.html' => '' });
	is_deeply(plan_of($dir)->{node}->{'a.html'}->{deps}, [qw(html/a.html x site/.ok)], '${b}/ target');

	# nowhere else under ${B}
	for my $bad ('${B}/other/a.html', 'other/${@}', '${a}/a.html') {
		$dir = project({ MANIFEST => $manifest, 'Makefile.in' => "$bad: \${A}/x\n\ttrue\n" });
		eval { plan_of($dir); };
		like($@, qr/target is not preceded by a legal prefix/, "target $bad is refused");
	}

	# the manifest cannot name what is in the cache alone
	$dir = project({ MANIFEST => "MAKE all\n\tNEED x.md.html\n",
		'Makefile.in' => $rules, 'html/x.md' => '', 'html/x.html' => '' }, c => 'cache');
	eval { plan_of($dir); };
	like(fold($@), qr/NEEDs `x\.md\.html' .*, but cannot be made:\nE:   no rule to make it \(/, 'cache files are not goals');

	$dir = project({%f}, c => '/abs');
	eval { plan_of($dir); };
	like($@, qr/`c' prefix must be a relative path/, 'c is relative');
	foreach my $k (qw( b c )) {
		$dir = project({%f}, $k => '../out');
		eval { plan_of($dir); };
		like($@, qr/`$k' prefix may not climb out of the build directory/, "$k=../out is refused");
	}
}

# --- a file we make as the source: ${B}/${c}/... or ${B}/${b}/...
{
	my $rules = "\${c}/page/x.html: \${a}/x.md\n\tconv \${a}/\${<} \${B}/\${c}/\${\@}\n"
		. "x.html: \${B}/\${c}/page/\${\@} \${A}/y\n\tstamp \${B}/\${c}/\${<} \${B}/\${b}/\${\@}\n"
		. "z.html: \${B}/\${b}/\${\@:S/z/x/}\n\tcp \${B}/\${b}/\${.IMPSRC} \${B}/\${b}/\${\@}\n"
		. "m.html: \${B}/MY/config.mk\n\ttrue\n"
		. "\${c}/page/404.html: \${a}/x.md\n\tconv\n"
		. "404.html: JUST:\${B}/\${c}/page/\${\@}\n\tstamp \${B}/\${c}/\${<}\n"
		. "jn.html: JUST-NEED:\${B}/\${b}/x.html\n\ttrue\n"
		. "jw.html: JUST-WANT:\${B}/\${c}/page/x.html\n\ttrue\n"
		. "ja.html: JUST:\${A}/\${B}/\${b}/x.html\n\ttrue\n";
	my $dir = project({
		MANIFEST => "MAKE all\n\tNEED x.html z.html 404.html\n",
		'Makefile.in' => $rules,
		'html/x.md' => '', y => '',
	}, c => 'cache');
	my $plan = plan_of($dir);
	my $x = $plan->{node}->{'x.html'};
	is_deeply($x->{deps}, [qw( cache/page/x.html y site/.ok )],
		'${B}/${c}/... first is the source, and no html/x.html is implied')
		or diag explain $x->{deps};
	is_deeply($x->{kids}, ['${c}/page/x.html'], '... which is made first');
	is(rb($x->{recipe}), "\tstamp cache/page/x.html site/x.html\n",
		'... and ${<} is its name after ${B}/${c}/');
	my $z = $plan->{node}->{'z.html'};
	is_deeply($z->{kids}, ['x.html'], '${B}/${b}/... first is the source too');
	is(rb($z->{recipe}), "\tcp site/x.html site/z.html\n",
		'... and ${.IMPSRC} is its name after ${B}/${b}/');
	my $rule = RdKw::WwW::SiteConf->new(B => $dir, quiet => 1)->_read_rules;
	ok(!defined $rule->{'m.html'}->{src} && !defined $rule->{'m.html'}->{impsrc},
		'${B}/MY/... first is no source: ${a}/${@} is still implied');
	my $j = $plan->{node}->{'404.html'};
	is_deeply($j->{kids}, ['${c}/page/404.html'],
		'JUST:${B}/${c}/... first is the source too: there is no html/404.html');
	is(rb($j->{recipe}), "\tstamp cache/page/404.html\n",
		'... and ${<} is its name after ${B}/${c}/');
	is($rule->{'jn.html'}->{impsrc}, 'x.html', 'JUST-NEED:${B}/${b}/... first is the source');
	ok(!defined $rule->{'jw.html'}->{src} && !defined $rule->{'jw.html'}->{impsrc},
		'JUST-WANT:${B}/${c}/... first is no source: a source cannot be optional');
	ok(!defined $rule->{'ja.html'}->{src} && !defined $rule->{'ja.html'}->{impsrc},
		'JUST:${A}/${B}/${b}/... first is no source');
}

# --- a source in ${a} with a prefix: NEED:, JUST: and JUST-NEED: keep it
# the source, and JUST: and JUST-NEED: keep its header from being read
{
	my $rules = "n.html: NEED:\${a}/n.md\n\ttrue\n"
		. "b.html: JUST:\${a}/b.bin\n\tcp \${a}/\${<} \${B}/\${b}/\${\@}\n"
		. "jn.html: JUST-NEED:\${a}/b.bin\n\ttrue\n"
		. "w.html: WANT:\${a}/n.md\n\ttrue\n"
		. "jw.html: JUST-WANT:\${a}/n.md\n\ttrue\n";
	my $dir = project({
		MANIFEST => "MAKE all\n\tNEED n.html b.html jn.html\n",
		'Makefile.in' => $rules,
		'html/n.md' => lines( NEED => [qw[ ${A}/dep ]] ), dep => '',
		'html/b.bin' => lines( NEED => [qw[ ${A}/gone ]] ),
	});
	my $plan = eval { plan_of($dir) };
	is($@, '', 'JUST:${a}/... first: the NEED in its header is not followed');
	my $n = $plan && $plan->{node}->{'n.html'};
	is($n && $n->{apath}, 'html/n.md', 'NEED:${a}/... first is the source');
	ok($n && grep({ $_ eq 'dep' } @{ $n->{deps} }), '... and its header is read');
	my $b = $plan && $plan->{node}->{'b.html'};
	is($b && $b->{apath}, 'html/b.bin', 'JUST:${a}/... first is the source');
	is($b && rb($b->{recipe}), "\tcp html/b.bin site/b.html\n", '... and ${<} is its name after ${a}/');
	is($plan && $plan->{node}->{'jn.html'}->{apath}, 'html/b.bin', 'JUST-NEED:${a}/... first is the source');
	my $rule = RdKw::WwW::SiteConf->new(B => $dir, quiet => 1)->_read_rules;
	ok(!defined $rule->{'w.html'}->{src}, 'WANT:${a}/... first is no source');
	ok(!defined $rule->{'jw.html'}->{src}, 'JUST-WANT:${a}/... first is no source');
}

# --- c is always configured
{
	my $dir = project({ MANIFEST => $manifest, 'html/a.html' => '' });
	open my $fh, '<', "$dir/MY/config.mk" or die;
	my $t = do { local $/; <$fh>; }; close $fh;
	$t =~ s/^c=.*\n//m;
	open $fh, '>', "$dir/MY/config.mk" or die; print $fh $t; close $fh;
	eval { plan_of($dir); };
	like($@, qr/config\.mk': `c' is missing\.  Try reconfiguring/, 'no c, no plan');
}

# --- a WANT that is missing: reported once with its input location
{
	my $warn = sub {
		my ($dir) = @_;
		my $err = '';
		open my $save, '>&', \*STDERR or die;
		close STDERR; open STDERR, '>', \$err or die;
		eval { RdKw::WwW::SiteConf->new(B => $dir)->plan; };
		close STDERR; open STDERR, '>&', $save or die;
		$err;
	};
	my $dir = project({
		MANIFEST => $manifest,
		'html/a.html' => lines( 'JUST-WANT' => [qw[ ${B}/${b}/c.css ]] ),
	});
	my ($c_css, $c_src) = map { File::Spec->canonpath($_) } qw( site/c.css html/c.css );
	# (c.css has a rule: it is not missing, only its source is)
	like(fold($warn->($dir)), qr/\AW: target `a\.html' WANTs `\Q$c_css\E' \(in header of `\Q$a_html\E' line 2\), but cannot be made:\nW:   source `\Q$c_src\E' is missing \(rule at \S*Makefile\.in'? line 1\)\.\nW:   \.\.\. going on without it\.\n\z/,
		'a WANT in a source header that cannot be made, and why');

	$dir = project({
		MANIFEST => $manifest,
		'Makefile.in' => "a.html: \${A}/tool\n\ttrue\n",
		'html/a.html' => '',
		'tool' => lines( WANT => [qw[ gen/Mod.pm ]] ),
	});
	my $mod = File::Spec->canonpath('gen/Mod.pm');
	is(fold($warn->($dir)), <<MSG, '... and in the header of a tool');
W: target `a.html' WANTs `$mod' (in header of `tool' line 2), but it is missing.
W:   ... going on without it.
MSG
		
}

# --- what cannot be made is traced in full once, and after that only named
{
	my $files = sub {
		my ($verb) = @_;
		project({
			MANIFEST => "MAKE all\n\tNEED a.html b.css\n",
			'html/a.html' => lines( $verb => [qw[ ${B}/${b}/c.css ]] ),
			'html/b.css' => lines( $verb => [qw[ ${B}/${b}/c.css ]] ),
			# no html/c.css
		});
	};
	my ($c_css, $b_css, $c_src) = map { File::Spec->canonpath($_) }
		qw( site/c.css html/b.css html/c.css );
	my $gone = qr/source `\Q$c_src\E' is missing/;

	ok(!eval { plan_of($files->('JUST-NEED')); 1; }, 'two NEEDs of the unmakeable: dies');
	my $err = fold($@);
	is(scalar(() = $err =~ /$gone/g), 1, '... and why is traced once');
	like($err, qr/^E: goal `all' NEEDs `a\.html' \(in \S*MANIFEST'? line 2\), but cannot be made:\nE:   NEEDs `\Q$c_css\E' \(in header of `\Q$a_html\E' line 2\), but cannot be made:\nE:     $gone/m,
		'... in full where it first comes');
	like($err, qr/^E: goal `all' NEEDs `b\.css' \(in \S*MANIFEST'? line 2\), but cannot be made:\nE:   NEEDs `\Q$c_css\E' \(in header of `\Q$b_css\E' line 2\), but cannot be made \(see trace above\)\.\n/m,
		'... and only named after that');

	my $warn = '';
	{
		open my $save, '>&', \*STDERR or die;
		close STDERR; open STDERR, '>', \$warn or die;
		eval { RdKw::WwW::SiteConf->new(B => $files->('JUST-WANT'))->plan; };
		close STDERR; open STDERR, '>&', $save or die;
		is($@, '', 'two WANTs of the unmakeable: no failure');
	}
	$warn = fold($warn);
	is(scalar(() = $warn =~ /$gone/g), 1, '... and why is traced once');
	like($warn, qr/^W: target `a\.html' WANTs `\Q$c_css\E' \(in header of `\Q$a_html\E' line 2\), but cannot be made:\nW:   $gone/m,
		'... in full where it first comes');
	like($warn, qr/^W: target `b\.css' WANTs `\Q$c_css\E' \(in header of `\Q$b_css\E' line 2\), but cannot be made \(see trace above\)\.\nW:   \.\.\. going on without it\.\n/m,
		'... and only named after that');
}

# --- headers of source files we NEED are read, too (like gcc -MM);
# what we make is not: its prerequisites come from the rules
{
	my $dir = project({
		MANIFEST => $manifest,
		'html/a.html' => lines( NEED => [qw[ ${A}/html/t/outer ]] ),
		'html/t/outer' => lines( NEED => [qw[ ${A}/html/t/inner ]], 'JUST-NEED' => [qw[ ${B}/${b}/b.css ]],
			WANT => [qw[ ${A}/html/t/gone ]] ),
		'html/t/inner' => lines( NEED => [qw[ ${A}/html/t/outer ${A}/html/t/leaf ]] ),
		'html/t/leaf' => '',
		'html/b.css' => lines( NEED => [qw[ ${A}/html/bdep ]] ), 'html/bdep' => '',
	});
	my $plan = eval { plan_of($dir) };
	is($@, '', 'headers of headers: cycles and soft files are fine');
	my $deps = $plan->{node}->{'a.html'}->{deps};
	ok((grep { $_ eq 'html/t/leaf' } @$deps), 'a NEED of a NEED is a dependency');
	ok((grep { $_ eq 'site/b.css' } @$deps), '... including what is made');
	is_deeply($plan->{node}->{'a.html'}->{kids}, ['b.css'], '... and it is a kid of the page');
	ok(!(grep { $_ eq 'html/bdep' } @$deps),
		'what we make is not read: its NEEDs are none of the page\'s business');
}

# --- ... and a NEED stays a NEED however far down it is found: a file seen
# first as a WANT (of x) and later as a NEED (of w) still has hard NEEDs
{
	my $dir = project({
		MANIFEST => $manifest,
		'html/a.html' => lines( NEED => [qw[ ${A}/html/t/x ${A}/html/t/w ]] ),
		'html/t/x' => lines( WANT => [qw[ ${A}/html/t/z ]] ),
		'html/t/w' => lines( NEED => [qw[ ${A}/html/t/z ]] ),
		'html/t/z' => lines( NEED => [qw[ ${A}/html/t/gone ]] ),
	});
	my $plan = eval { plan_of($dir) };
	my ($gone, $z) = map { File::Spec->canonpath($_) } qw( html/t/gone html/t/z );
	like(fold($@), qr/NEEDs `\Q$gone\E' \(in header of `\Q$z\E' line 2\)/,
		'what a NEED of a NEED NEEDs is missing: that is a failure');
	is(scalar(() = $@ =~ /NEEDs `\Q$gone\E'/g), 1, '... reported once');

	# all of it soft stays soft
	$dir = project({
		MANIFEST => $manifest,
		'html/a.html' => lines( NEED => [qw[ ${A}/html/t/x ]] ),
		'html/t/x' => lines( WANT => [qw[ ${A}/html/t/z ]] ),
		'html/t/z' => lines( NEED => [qw[ ${A}/html/t/gone ]] ),
	});
	$plan = plan_of($dir);
	ok($plan->{node}->{'a.html'}->{ok}, 'but what a WANT NEEDs is only wanted');
}

# --- NEED: and WANT: in Makefile.in: parsed before variable expansion,
# in capitals, with nothing in between; nothing else before a colon
{
	my $rule = sub {
		my ($deps, %f) = @_;
		my $dir = project({
			MANIFEST => $manifest,
			'Makefile.in' => "a.html: $deps\n\ttrue\nb.css:\n\ttrue\n",
			'html/a.html' => '', 'html/b.css' => '', y => '', %f,
		});
		my $plan = eval { plan_of($dir) };
		($plan, $@);
	};
	my ($p, $err) = $rule->('NEED:${A}/x WANT:${A}/gone WANT:${A}/y ${A}/y');
	is_deeply($p && $p->{node}->{'a.html'}->{deps}, [qw( html/a.html x y site/.ok )],
		'NEED: is needed, WANT: kept if there, dropped if not') or diag $err;

	($p, $err) = $rule->('JUST-WANT:${B}/${b}/b.css JUST-WANT:${B}/${b}/c.css');
	is_deeply($p && $p->{node}->{'a.html'}->{deps}, [qw( html/a.html site/b.css site/.ok )],
		'WANT: of what we make (or cannot)') or diag $err;
	is_deeply($p && $p->{node}->{'a.html'}->{kids}, ['b.css'], '... is an edge when it can be made');

	($p, $err) = $rule->('NEED:${A}/gone');
	like(fold($err), qr/NEEDs `gone' \(prerequisite in \S*Makefile\.in'? line 1\), which we don't seem to have/,
		'NEED: is as firm as no prefix at all');

	SKIP: {
		my $why = fs_surprise('NEED:', tempdir(CLEANUP => 1));
		skip "the file system: $why", 1 if defined $why;
		($p, $err) = $rule->('NEED:NEED:', 'NEED:' => '');
		is_deeply($p && $p->{node}->{'a.html'}->{deps}, [ 'html/a.html', 'NEED:', 'site/.ok' ],
			'NEED:NEED: is the file NEED:') or diag $err;
	}

	($p, $err) = $rule->('NEED:${a}/y.txt', 'html/y.txt' => '');
	is_deeply($p && $p->{node}->{'a.html'}->{deps}, [qw( html/y.txt site/.ok )],
		'a first prerequisite with NEED: is still the source') or diag $err;
	($p, $err) = $rule->('WANT:${a}/y.txt', 'html/y.txt' => '');
	is_deeply($p && $p->{node}->{'a.html'}->{deps}, [qw( html/a.html html/y.txt site/.ok )],
		'one with WANT: is not the source') or diag $err;

	($p, $err) = $rule->('WANT:${A}/tool', tool => lines( NEED => [qw[ gen/Mod.pm ]] ));
	is_deeply($p && $p->{node}->{'a.html'}->{deps}, [qw( html/a.html tool site/.ok )],
		'what a WANTed tool NEEDs is only wanted') or diag $err;

	for my $bad ('need:x', 'Want:x', 'USE:x', 'x:y', ':x', 'NEED-ONLY:x') {
		($p, $err) = $rule->($bad);
		like($err, qr/a prerequisite must start with NEED:, WANT:, JUST:/, "rejected: $bad");
	}
	($p, $err) = $rule->('NEED:');
	like($err, qr/`NEED:' something\?/, 'NEED: of nothing');
	($p, $err) = $rule->('NEED: ${A}/x');
	like($err, qr/`NEED:' something\?/, '... no space after it');
	($p, $err) = $rule->('${A}/${a:S/h/h/}/a.html NEED:${A}/${a:T}/b.css');
	ok($p, 'a colon in ${...} is no prefix') or diag $err;
}

# --- a $ in a name, escaped in a header as GenGenLib escapes it
{
	my $dir = project({
		MANIFEST => $manifest,
		'Makefile.in' => "a.html: \${A}/t\$\$ool\n\ttrue\n",
		'html/a.html' => lines( NEED => [ 'd${$}/x', 'd$$/y' ] ),
		'd$/x' => '', 'd$/y' => '',
		't$ool' => "# HAVE: t\${\$}ool\n",
	});
	my $plan = eval { plan_of($dir) };
	is_deeply($plan && $plan->{node}->{'a.html'}->{deps}, [ 'html/a.html', 't$ool', 'd$/x', 'd$/y', 'site/.ok' ],
		'$$ and ${$} are a $, in headers too') or diag $@;
	$dir = project({ MANIFEST => $manifest, 'html/a.html' => lines( NEED => [ 'x$' ] ) });
	ok(!eval { plan_of($dir) }, 'a lone $ is still stray');
	like($@, qr/stray \$ in `x\$'/, '... and reports the error');
	require RdKw::WwW::SiteConf::Builder::Gmake;
	my %emit = ( %{ $plan || {} }, prog => 'test', clean => [], dirs => [], goals => [] );
	like(eval { RdKw::WwW::SiteConf::Builder::Gmake->_text(\%emit) },
		qr/^site\/a\.html: html\/a\.html t\$\$ool d\$\$\/x d\$\$\/y site\/\.ok$/m,
		'... and $$ to GNU Make') or diag $@;
	ok(!eval { RdKw::WwW::SiteConf::Builder::Make->_text(\%emit) },
		'... but no $ to Make (bmake reads $$ twice)');
	like($@, qr/^E: make cannot name `t\$ool' \(with inescapable `\$'\).*GNU Make can/s,
		'... and reports the error, and who can');
}

# --- a $ in a target and in MANIFEST: $$, ${$} and ${U+0024}
{
	my $dir = project({
		MANIFEST => "MAKE all\n\tNEED a\$\$b.html c\${\$}d.html e\${U+0024}f.html\n",
		'Makefile.in' => "a\$\$b.html c\${\$}d.html \${b}/e\${U+0024}f.html: \${a}/\n\ttrue\n",
	});
	my $plan = eval { plan_of($dir) };
	is_deeply($plan && [ sort grep { /\.html\z/ } keys %{ $plan->{node} } ],
		[ 'a$b.html', 'c$d.html', 'e$f.html' ], 'a $ in a target, represented by three escape forms') or diag $@;
	$dir = project({ MANIFEST => $manifest, 'Makefile.in' => "a\$b.html: \${a}/\n\ttrue\n" });
	ok(!eval { plan_of($dir) } && $@ =~ /`a\$b\.html': target is not preceded by a legal prefix/,
		'... but a lone $ is a tree we do not know') or diag $@;
}

# --- a `:' in a name, as in man/3/File::Spec.html: GNU Make escapes
# it, and make cannot.  MSWin32 refuses the name (see t/manifest.t).
SKIP: {
	skip "a `:' cannot be in a name on MSWin32", 3 if $^O eq 'MSWin32';
	my $dir = project({
		MANIFEST => "MAKE all\n\tNEED man/3/\${\"File::Spec\"}.html\n",
		'Makefile.in' => "\${c}/man/3/\${\"File::Spec\"}.pod: \${a}/lib/File/Spec.pm\n\ttrue\n"
			. "man/3/\${\"File::Spec\"}.html: \${a}/ JUST:\${B}/\${c}/\${\@:R}.pod\n\ttrue\n",
		'html/lib/File/Spec.pm' => '',
	});
	my $plan = eval { plan_of($dir) };
	is_deeply($plan && $plan->{node}->{'man/3/File::Spec.html'}->{deps},
		[ 'site/man/3/File::Spec.pod', 'site/man/3/.ok' ],
		'a colon in a MANIFEST entry, a target and a prerequisite') or diag $@;
	my %emit = ( %{ $plan || {} }, prog => 'test', clean => [], dirs => [], goals => [] );
	like(eval { RdKw::WwW::SiteConf::Builder::Gmake->_text(\%emit) },
		qr/^site\/man\/3\/File\\:\\:Spec\.html: site\/man\/3\/File\\:\\:Spec\.pod /m,
		'... is \\: to GNU Make') or diag $@;
	ok(!eval { RdKw::WwW::SiteConf::Builder::Make->_text(\%emit) }
		&& $@ =~ /make cannot name `site\/man\/3\/File::Spec\.(?:html|pod)' \(with inescapable `:'\)/,
		'... and make cannot') or diag $@;
}

# --- ${U+hex}: a character, by its code point, in headers too
SKIP: {
	my $why = fs_surprise("d\xf0\x9f\x98\x80", tempdir(CLEANUP => 1));
	skip "file system: $why", 8 if defined $why;
	# The fixture below uses UTF-8 bytes for the file name, whatever
	# encoding the host locale uses for its own file names.
	local $RdKw::I18N::CodeSets::LOCALE =
		RdKw::I18N::CodeSets->locale->new(filesys => 'UTF-8');
	my $dir = project({
		MANIFEST => $manifest,
		'html/a.html' => lines( NEED => [ 'd${U+0020}x', 'd${u+23}h', '${A}/d${U+1F600}', 'd${U+002F}y' ] ),
		'd x' => '', 'd#h' => '', "d\xf0\x9f\x98\x80" => '', 'd/y' => '',
	});
	my $plan = eval { plan_of($dir) };
	is_deeply($plan && $plan->{node}->{'a.html'}->{deps},
		[ 'html/a.html', 'x', 'd x', 'd#h', "d\x{1F600}", 'd/y', 'site/.ok' ],
		'${U+...} is that character, in any case and of any length') or diag $@;
	for my $bad ('${U+110000}', '${U+}', '${U+-1}', '${U+123456789}', '${U+G}') {
		$dir = project({ MANIFEST => $manifest, 'html/a.html' => lines( NEED => [ "x$bad" ] ) });
		ok(!eval { plan_of($dir) } && $@ =~ /bad rune: \Q$bad\E/, "no code point: $bad")
			or diag $@;
	}
	my %emit = ( %{ $plan || {} }, prog => 'test', clean => [], dirs => [], goals => [] );
	# _text encodes names with the file system encoding.  Here that is UTF-8.
	my $emit = sub { my $t = eval { $_[0]->_text(\%emit) }; defined $t ? Encode::decode('UTF-8', $t) : undef; };
	like($emit->('RdKw::WwW::SiteConf::Builder::Gmake'),
		qr/^site\/a\.html: html\/a\.html x d\\ x d\\#h d\x{1F600} d\/y site\/\.ok$/m,
		'GNU Make: escaped') or diag $@;
	ok(!eval { RdKw::WwW::SiteConf::Builder::Make->_text(\%emit) }
		&& $@ =~ /make cannot name `d x' \(with inescapable U\+0020\).*GNU Make can/s,
		'make: a space cannot be') or diag $@;
}

# --- ... and in Makefile.in, as render's own example has it
{
	my $dir = project({
		MANIFEST => $manifest,
		'Makefile.in' => "a.html: \${A}/t\${U+0023}o\${u+21}l\n\ttrue\n",
		'html/a.html' => '', 't#o!l' => "# HAVE: t\${U+0023}o!l\n",
	});
	my $plan = eval { plan_of($dir) };
	is_deeply($plan && $plan->{node}->{'a.html'}->{deps}, [ 'html/a.html', 't#o!l', 'site/.ok' ],
		'${U+...} in a prerequisite') or diag $@;
	$dir = project({ MANIFEST => $manifest, 'Makefile.in' => "a.html: \${U+D800000}\n\ttrue\n",
		'html/a.html' => '' });
	ok(!eval { plan_of($dir) } && $@ =~ /bad rune: \$\{U\+D800000\}/,
		'... that is no code point') or diag $@;
}

# --- literal spaces survive expansion; a variable is always one name
{
	my $dir = project({
		MANIFEST => "MAKE all\n\tNEED a\${U+20}b.html\n",
		'Makefile.in' => "\${B}/\${b}/a\${U+0020}b.html: \${a}/\${\@} \${A}/d\${u+20}x \${X} WANT:\${A}/maybe\${U+20}dep\n\tcp \${a:Q}/\${<:Q} \${b:Q}/\${\@:Q}\n",
		'html/a b.html' => '', 'd x' => '', 'x y' => '', 'maybe dep' => '',
	}, X => 'x y');
	my $plan = eval { plan_of($dir) };
	is_deeply($plan && $plan->{node}->{'a b.html'}->{deps},
		['html/a b.html', 'd x', 'x y', 'maybe dep', 'site/.ok'],
		'escaped targets, ${@} as the source, NEEDs and WANTs with spaces; a variable is one name') or diag $@;
	is($plan && rb($plan->{node}->{'a b.html'}->{recipe}), "\tcp html/'a b.html' site/'a b.html'\n",
		':Q quotes each whole name');
	my $sc = bless { D => { X => ' x y ', a => 'source dir' } }, 'RdKw::WwW::SiteConf::Makefile';
	for my $case (
		['${U+20}x${U+0020}', ' x '],
		['x${U+20}${u+20}y', 'x  y'],
		['${X}d${U+20}x${X}', ' x y d x x y '],
		['${a}/${@}', 'source dir/a b'],
		['${U+24}{U+20}', '${U+20}'],
	) {
		is($sc->_subst_name($case->[0], 'a b', 'test'), $case->[1], $case->[0]);
	}
	$dir = project({ MANIFEST => $manifest,
		'Makefile.in' => "a.html: \${a}/\${X}\n\ttrue\n", 'html/x y' => '' }, X => 'x y');
	$plan = eval { plan_of($dir) };
	is_deeply($plan && $plan->{node}->{'a.html'}->{deps}, ['html/x y', 'site/.ok'],
		'a variable with a space is one source, not a list') or diag $@;
	$dir = project({ MANIFEST => $manifest,
		'Makefile.in' => "a.html: \${a}/a.src \${X}\n\ttrue\n" }, X => '');
	eval { plan_of($dir); };
	like($@, qr/expands to nothing/, 'a name that is empty is not a file');
	$dir = project({ MANIFEST => "MAKE all\n\tNEED a\${U+20}b.html\n",
		'Makefile.in' => "a\${U+20}b.html: \${a}/../escape\${U+20}name\n\ttrue\n" });
	eval { plan_of($dir); };
	like($@, qr/out of tree/, 'a spaced source cannot escape the source tree');
}

# --- generators reject unrepresentable names
{
	require RdKw::WwW::SiteConf::Builder::Gmake;
	my %gmake = (
		'a b' => 'a\\ b', "a\tb" => "a\\\tb", 'a#b' => 'a\\#b', 'a:b' => 'a\\:b',
		'a$b' => 'a$$b', 'a*b' => 'a[*]b', 'a?b' => 'a[?]b',
		'a[b]' => 'a[[]b]', '~a' => './~a', 'a\\b' => 'a\\b', 'a\\ b' => 'a\\\\\\ b',
		'a\\*b' => 'a\\\\[*]b', 'a%b' => 'a%b', 'a(b' => 'a(b', 'a~' => 'a~',
		# a `;' twice over; a `|' only before the order-only prerequisites
		'a;b' => 'a\\\\\\;b', 'a\\;b' => 'a\\\\\\\\\\\\\\;b', 'a|b' => 'a\\|b', 'a\\|b' => 'a\\\\\\|b',
		# as they are
		q(a<b>"c'd`e&f{g}) => q(a<b>"c'd`e&f{g}), 'a\\%b' => 'a\\%b', 'a&' => 'a&', "a\\\tb" => "a\\\\\\\tb",
	);
	for my $name (sort keys %gmake) {
		is(eval { RdKw::WwW::SiteConf::Builder::Gmake->_name($name) }, $gmake{$name}, "GNU Make: `" . escape_dep($name) . "'")
			or diag $@;
	}
	for my $where (qw( target order )) {
		is(eval { RdKw::WwW::SiteConf::Builder::Gmake->_name('a b;c|d\\|e', $where) }, 'a\\ b\\\\\\;c|d\\|e',
			"GNU Make: a `|' is as it is ($where)") or diag $@;
	}
	# a `%' in a target (2k+1 backslashes for k), and a space after a `&'
	my %target = ('a%b' => 'a\\%b', 'a\\%b' => 'a\\\\\\%b', 'a&' => 'a& ', 'a\\&' => 'a\\& ', 'a&b' => 'a&b');
	for my $name (sort keys %target) {
		is(eval { RdKw::WwW::SiteConf::Builder::Gmake->_name($name, 'target') }, $target{$name},
			"GNU Make: target `" . escape_dep($name) . "'") or diag $@;
	}
	for my $name ("a\nb", "a\rb", "a\fb", "a\x{2028}b", 'a=b', 'a\\', 'a(b)', 'b)') {
		ok(!defined eval { RdKw::WwW::SiteConf::Builder::Gmake->_name($name) }
			&& $@ =~ /\AE: GNU Make cannot name/, "GNU Make cannot: `" . escape_dep($name) . "'");
	}
	ok(!defined eval { RdKw::WwW::SiteConf::Builder::Gmake->_name("a\tb", 'target') }
		&& $@ =~ /\AE: GNU Make cannot name .* U\+0009/, 'GNU Make cannot: a tab in a target');
	for my $name ('a#b', 'a%b', 'a\\b', q(a"b), q(a'b), 'a`b', 'a<b', 'a>b', 'a&b', 'a{b', 'a(b') {
		ok(!defined eval { RdKw::WwW::SiteConf::Builder::Make->_name($name, 'target') }
			&& $@ =~ /\AE: make cannot name .*GNU Make can/s, "make cannot, GNU Make can: target `" . escape_dep($name) . "'");
	}
	{
		# Encode with the file system encoding, which is UTF-8 here.
		local $RdKw::I18N::CodeSets::LOCALE =
			RdKw::I18N::CodeSets->locale->new(filesys => 'UTF-8');
		is(RdKw::WwW::SiteConf::Builder::Make->_name("a+b,c\x{e9}\x{a0}%\\d"),
			Encode::encode('UTF-8', "a+b,c\x{e9}\x{a0}%\\d"),
			'make: what needs no escape is as it is');
		is(RdKw::WwW::SiteConf::Builder::Make->_name(q(a<b>"c'd`e&f)), q(a<b>"c'd`e&f),
			'... in a prerequisite, quotes, <> and & too');
	}
	ok(!defined eval { RdKw::WwW::SiteConf::Builder::Make->_name('a=b') }
		&& $@ =~ /make cannot name `a=b' \(with inescapable `='\)$/, '... and there is no -G gmake for some');
}
