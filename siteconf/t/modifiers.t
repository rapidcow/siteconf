#!perl
#
# t/modifiers.t - ${VAR:mod} in Makefile.in

use strict;
use warnings;
use Test::More;
use FindBin;
use lib "$FindBin::Bin/lib";
use E2E qw( capture );

use Config;
use File::Path qw( make_path );
use File::Spec;
use File::Temp qw( tempdir );
# Pin LANGUAGE to C so gettext does not translate the messages matched below.
BEGIN { $ENV{LANGUAGE} = 'C'; }
use RdKw::WwW::GenGenLib qw( write_make );
use RdKw::WwW::SiteConf;
use RdKw::WwW::SiteConf::Builder ();
use RdKw::WwW::SiteConf::Makefile ();

my %D = ( A => '.', B => '.', a => 'html', b => 'site', c => 'site', X => 'a.b/c.tar.gz d e.', W => 'aa ba', Z => 'a&b', Ya => 'xa$', Yb => 'xa$$', Yc => 'xa', md => '.md', html => '.html', F => 'b.md.md', G => 'c.mdx', Sp => 'my dir/sub dir', Empty => '', Fb => 'static/fonts/x.ttf', Abs => '/a/b', Dd => 'a//b/', 'bin/python' => 'py3', Nul => undef );
my $sc = bless { D => \%D }, 'RdKw::WwW::SiteConf::Makefile';
# s_ returns what a recipe expands it to, as bytes:
# a :Q is quoted last, by the backend.
sub s_
{
	my @runs;
	$sc->_subst($_[0], $_[1], 'test', $_[2], \@runs);
	my ($line) = RdKw::WwW::SiteConf::Builder::recipe_to_make([ \@runs ]);
	join "\n\t", @$line;
}

my @ok = (
	# name modifiers: a value is one name, blanks and all
	['${X:E}',          ''],
	['${X:H}',          'a.b'],
	['${X:R}',          'a.b/c.tar.gz d e'],
	['${X:T}',          'c.tar.gz d e.'],
	['${@:R}',          'x/y.md', 'x/y.md.html'],
	['${@:H}/${@:T}',   'x/y.md.html', 'x/y.md.html'],
	['${@:R:R}',        'x/y', 'x/y.md.html'],
	['${@:E}',          'html', 'x/y.md.html'],
	['${@:E}',          '', 'noext'],
	['${@:H}',          '.', 'noext'],
	['${@:H}',          '/', '/noext'],
	['${@:H}',          'a/b', 'a/b/'],
	['${@:T}',          '', 'a/b/'],
	['${@:R}',          '', '.bashrc'],
	# ... also with spaces before and after the slash
	['${@:T}',          'my page.html', 'blog x/my page.html'],
	['${@:H}',          'blog x', 'blog x/my page.html'],
	['${@:R}',          'blog x/my page', 'blog x/my page.html'],
	['${@:E}',          'html', 'blog x/my page.html'],
	['${@:H}/${@:T}',   'blog x/my page.html', 'blog x/my page.html'],
	['${@:T:Q}',        "'my page.html'", 'blog x/my page.html'],
	['${<:T}',          'my page.txt', 'x', 'blog x/my page.txt'],
	['${Sp:H}',         'my dir', ],
	['${Sp:T}',         'sub dir'],
	['${Empty:T}${Empty:E}${Empty:S/a/b/}', ''],
	# :F and :B split at the first slash
	['${Fb:F}',         'static'],
	['${Fb:B}',         'fonts/x.ttf'],
	['${Fb:B:F}/${Fb:B:B}', 'fonts/x.ttf'],
	['${Fb:F}/${Fb:B}', 'static/fonts/x.ttf'],
	['${@:F}',          '.', 'noext'],
	['${@:B}',          'noext', 'noext'],
	['${@:F}/${@:B}',   'noext', 'noext'],
	['${Abs:F}',        '/'],
	['${Abs:B}',        'a/b'],
	['${Dd:F}',         'a'],
	['${Dd:B}',         'b/'],
	['${Sp:F}',         'my dir'],
	['${Sp:B:Q}',       "'sub dir'"],
	['${@:B:R}',        'blog/a.md', 'page/blog/a.md.html'],
	['${Empty:F}${Empty:B}', ''],
	# a dot in a name is a slash in the name looked up
	['${bin.python}',   'py3'],
	['${bin/python:Q}', 'py3'],
	['${A:Q}/${@}',     'x', 'x'],
	['${Z:Q}',          "'a&b'"],
	['${X:T:Q}',        "'c.tar.gz d e.'"],
	# :S, on the value as a whole
	['${W:S/a/X/}',     'Xa ba'],
	['${W:S/a/X/g}',    'XX bX'],
	['${W:S/a/X/1}',    'Xa ba'],
	['${W:S/a/X/1g}',   'XX bX'],
	['${W:S/a/X/W}',    'Xa ba'],
	['${W:S/a/X/W1g}',  'XX bX'],
	['${W:S/a b/_/W}',  'a_a'],
	['${W:S/a b/_/}',   'a_a'],
	['${W:S/^a/X/}',    'Xa ba'],
	['${W:S/a$/X/}',    'aa bX'],
	['${W:S/^aa$/X/}',  'aa ba'],
	['${W:S/^aa ba$/X/}', 'X'],
	['${W:S/^b$/X/}',   'aa ba'],
	['${W:S/^/pre-/}',  'pre-aa ba'],
	['${W:S/$/.bak/}',  'aa ba.bak'],
	['${W:S//X/g}',     'aa ba'],
	['${W:S/a/&&/g}',   'aaaa baa'],
	['${W:S/a/\&/}',    '&a ba'],
	['${@:S/.html$//}', 'x/y.md', 'x/y.md.html'],
	['${@:S/^x\///}',  'y.md.html', 'x/y.md.html'],
	['${@:S/ /_/g}',    'blog_x/my_page.html', 'blog x/my page.html'],
	['${F:S/${md}$/${html}/}', 'b.md.html'],
	['${F:S/${md}/${html}/}',  'b.html.md'],
	['${G:S/${md}$/${html}/}', 'c.mdx'],
	['${G:S/${md}/${html}/}',  'c.htmlx'],
	['${W:S/a/b/:S/b/c/g}', 'ca ca'],
	['${W:S,a,/,}',     '/a ba'],
	['${W:S/a/\//}',    '/a ba'],
	['${W:S|a|\||}',    '|a ba'],
	['${W:S/\^a/X/}',   'aa ba'],
	['${Z:S/\&/+/}',    'a+b'],
	['${Z:S/b/\$/}',    'a&$'],
	['${W:S/a/${Z}/}',  'a&ba ba'],
	['${W:S/${Z:S,&b,,}/X/}', 'Xa ba'],
	['${W:S/^a/${A}/}', '.a ba'],
	['${W:S/a/X/:R}',   'Xa ba'],
	# :S///w: old is all of the value, and its first % is any text
	['${@:S/title_fr%.png/EN_FR%.png/w}', 'EN_FR12.png', 'title_fr12.png'],
	['${@:S/title_fr%.png/EN_FR%.png/w}', 'x/title_fr12.png', 'x/title_fr12.png'],
	['${@:S/%.png/%/w}', 'a', 'a.png'],
	['${@:S/a%b/<%>/w}', '<>', 'ab'],
	['${@:S/a%b/<%>/w}', 'aba', 'aba'],
	['${@:S/a%b%/<%%>/w}', '<x%>', 'axb%'],
	['${@:S/%/[&|%]/w}', '[x y|x y]', 'x y'],
	['${@:S/x.c/%.o/w}', '%.o', 'x.c'],
	['${@:S/x.c/y/w}',   'x.cc', 'x.cc'],
	['${@:S/\%%/%/w}',  'a', '%a'],
	['${@:S/%.c/${a}\%%/w}', 'html%x', 'x.c'],
	['${@:S/^%$/<%>/w}', '<x>', 'x'],
	['${@:S/%/<%>/w:Q}', "'<a b>'", 'a b'],
	['${W:S/a%/X/}',    'aa ba'],
	['${Z:S/&/\%/}',    'a%b'],
	['${@:S/\%20/ /g}', 'a b', 'a%20b'],
	['${@:S/\\\%/%/}',  'a\%', 'a\\\%'],
	['${@:S/%20/ /g}',  'a b', 'a%20b'],
	['${W:S/a/X/:Q}',   "'Xa ba'"],
	['${W:S/a/X\}/}',   'X}a ba'],
	['$$ ${A:Q}/b $',   '$$ b $'],    # make's syntax: $$ stays
);

# dollars: `$$' is a `$', and only a lone one before the delimiter anchors
# (Ya, Yb, Yc are `xa$', `xa$$' and `xa')
for my $c (
	['S/a$$//',        qw( x   x$    xa )],
	['S/a$$$//',       qw( x   xa$$  xa )],
	['S/a\$$//',       qw( x   xa$$  xa )],
	['S/a$$$$//',      qw( xa$ x     xa )],
	['S/a$$$$$/X/',    qw( xa$ xX    xa )],
	['S/a$//',         qw( xa$ xa$$  x  )],
	['S/a/$$/',        qw( x$$ x$$$  x$ )],
	['S/a/&$/',        qw( xa$$ xa$$$ xa$ )],
) {
	my ($mod, @want) = @$c;
	push @ok, map { ['${Y' . (qw( a b c ))[$_] . ":$mod}", $want[$_]] } 0 .. 2;
}

# :Q alone, of what a shell would make something else of
my %Q = ( sp => 'sp ace', tab => "ta\tb", pipe => 'a|b', colon => 'c:d', quote => "it's",
	semi => 'a;b', amp => 'a&&b', redir => '<in >out', glob => '*.html ?[ab]', tilde => '~x',
	hash => '#x', bang => '!x', sub => '`x` $(x)', dollar => '$x ${x}', back => 'a\\b',
	dq => '"x"', nl => "a\nb", paren => '(x)', brace => '{a,b}', eq => 'a=b', empty => '',
	lead => '-n', mix => "  'a b'\t| \"c\" ; \\ \$ " );
@D{ map { "Q_$_" } keys %Q } = values %Q;
push @ok, (
	# escapes in :S, as in a string
	['${W:S/\s/_/}',    'aa_ba'],
	['${W:S/a/\x{41}/g}', 'AA bA'],
	['${W:S/ /\t\n/}',  "aa\t\nba"],
	['${Q_colon:Q}',    'c:d'],                        # nothing to the shell
	['${Q_eq:Q}',       'a=b'],
	['${Q_pipe:Q}',     "'a|b'"],
	['${Q_sp:Q}',       "'sp ace'"],
	['${Q_tab:Q}',      "'ta\tb'"],
	['${Q_quote:Q}',    q{'it'\''s'}],
	['${Q_empty:Q}',    "''"],
	['${Q_tilde:Q}',    "'~x'"],
	['${@:Q}',          "'a b|c.html'", 'a b|c.html'],
	['${<:Q}',          "'s\tc:d.md'", 'x', "s\tc:d.md"],
	['${A:Q}/${a:Q}',   'html'],                       # (${A} of . takes its slash)
	# :U, :D, :- and :+ by undefined, empty, and other; in a recipe,
	# an undefined value is empty
	['${Nope:Ux}|${Empty:Ux}|${W:Ux}', 'x||aa ba'],
	['${Nope:Dx}|${Empty:Dx}|${W:Dx}', '|x|x'],
	['${Nope:-x}|${Empty:-x}|${W:-x}', 'x|x|aa ba'],
	['${Nope:+x}|${Empty:+x}|${W:+x}', '||x'],
	['${Nul:Ux}|${Nul:Dx}',  'x|'],
	['${Nope:U}',        ''],
	['${Nope:Dx:Uy}',    'y'],
	['${Nope:U${X}:T}',  'c.tar.gz d e.'],
	['${W:U${Nope}}',    'aa ba'],                     # not expanded
	['${Nope:D${Nope}}', ''],                          # likewise
	['${Nope:Ua\:b\}c\\d\$e\xf}', 'a:b}c\d$e\xf'],
	['${Nope:U$}',       '$'],
	['${Nope:U$$}',      '$'],
	['${Nope:Ua:Q}',     'a'],
	['${Nope:U:Q}',      "''"],
	['${Nope:Ua b:Q}',   "'a b'"],
	['${Nope:U${"x:y"}}', 'x:y'],
	['${.SHELL}',        $Config{sh}],
	['${.PERL}',         RdKw::WwW::SiteConf::Makefile::_exe_path($^X)],
	['${.PERLPATH}',     RdKw::WwW::SiteConf::Makefile::_exe_path($Config{perlpath})],
);
plan tests => @ok + 15 + 7 + 1 + 3 + keys(%Q) + 1 + 1 + 1 + 7 + 2 + 9 + 5 + 7;

for my $c (@ok) {
	my ($in, $want, $node, $src) = @$c;
	is(eval { s_($in, $node, $src) }, $want, $in) or diag $@;
}

# ... and the shell reads each back as it was: run `line', with these
# commands printing their arguments (each word, then a NUL)
sub sh_args
{
	my ($line, @cmd) = @_;
	$line =~ s/\$\$/\$/g;	# (make reads $$ as $)
	my $fns = join '', map { "$_() { printf '$_\\0'; printf '%s\\0' \"\$@\"; }; " } @cmd;
	my $out = capture({ raw => 1 }, 'sh', '-c', $fns . $line);
	my @w = split /\0/, $out, -1;
	pop @w;	# pop NULL terminator
	\@w;
}
my $has_sh = eval { capture({ stderr => 1 }, 'sh', '-c', ':'); $? == 0; };
SKIP: {
	skip 'no POSIX sh', keys(%Q) + 1 unless $has_sh;
	for my $k (sort keys %Q) {
		my $q = s_("\${Q_$k:Q}");
		is_deeply(sh_args("args $q", 'args'), [ 'args', $Q{$k} ], "the shell reads :Q of $k as it was: $q");
	}
	{
		local @D{qw( A a B b )} = ('my site', "ht\tml", 'build|x', 'pub:lic');
		my $line = s_('cd -- ${A:Q} && cp ${a:Q}/${<:Q} ${B:Q}/${b:Q}/${@:Q}', "o u|t.html", "i n;\tput.html");
		is_deeply(sh_args($line, qw( cd cp )),
			[ 'cd', '--', 'my site', 'cp', "ht\tml/i n;\tput.html", "build|x/pub:lic/o u|t.html" ],
			'a whole recipe, as the shell reads it') or diag $line;
	}
}

eval { $sc->_subst_name('${W:Q}', undef, 'test'); };
like($@, qr/:Q \(shell quote\) is not valid in a prerequisite/, ':Q in a prerequisite is an error');

for my $c (
	['${W:Z}',         qr/test: unknown modifier `:Z'/],
	['${W:R:Z:Q}',     qr/unknown modifier `:Z'/],
	['${W:Q:R}',       qr/:Q \(shell quote\) must be the last modifier/],
	['${W:S/a/${X:Q}/}', qr/:Q \(shell quote\) is not valid in a nested expansion/],
	['${W:S/\q/x/}',   qr/bad escape `\\q' in :S/],
	['${W:RQ}',        qr/unknown modifier `:RQ'/],
	['${W:R:}',        qr/empty modifier/],
	['${W:}',          qr/empty modifier/],
	['${W:S/a/b}',     qr/unterminated :S/],
	['${W:S/a}',       qr/unterminated :S/],
	['${W:S/a/b/x}',   qr/unknown flag `x'/],
	['${W:S}',         qr/unterminated :S/],
	['${W:S:a:b:}',    qr/bad delimiter/],
	['${W:S/a/b/',     qr/unterminated `\$\{W/],
	['${Ya:S/a/b$}',   qr/unterminated :S/],
	['${Nope}',        qr/test: undefined variable: \$\{Nope\}/],
	['${Nul}',         qr/test: undefined variable: \$\{Nul\}/],
	['${Nope:T}',      qr/test: undefined variable: \$\{Nope\}/],
	['${Nope:Dx:T}',   qr/test: undefined variable: \$\{Nope\}/],
	['${Nope:Dx:Q}',   qr/test: undefined variable: \$\{Nope\}/],
	['${Nope:Ux${Nul}}', qr/test: undefined variable: \$\{Nul\}/],
	['${Nope:U${W:Q}}', qr/:Q \(shell quote\) is not valid in a nested expansion/],
) {
	my ($in, $re) = @$c;
	eval { s_($in); };
	like($@, $re, "error: $in");
}

# --- one rule for several targets, each with a source of its own
# Listing the source first suppresses the implied html/blog/a.md.html.
{
	my $dir = tempdir(CLEANUP => 1);
	make_path("$dir/html/blog", "$dir/MY");
	for my $f (qw( html/blog/a.md html/blog/b.md )) {
		open my $fh, '>', "$dir/$f" or die; close $fh;
	}
	open my $fh, '>', "$dir/Makefile.in" or die;
	print $fh "blog/a.md.html \\\n blog/b.md.html: \\\n\t\${a}/\${\@:R}\n"
		. "\tconv \${a:Q}/\${\@:R:Q} -o \${B:Q}/\${b:Q}/\${\@:Q}\n";
	close $fh or die;
	open $fh, '>', "$dir/MANIFEST" or die;
	print $fh "MAKE all\n\tNEED blog/a.md.html\n\tNEED blog/b.md.html\n";
	close $fh or die;
	write_make("$dir/MY/config.mk", { A => '.', B => '.', a => 'html', b => 'site', c => 'site',
		R => "$dir/Makefile.in", F => "$dir/MANIFEST", e => '.ok' }, prog => 'test');
	my $plan = RdKw::WwW::SiteConf->new(B => $dir, quiet => 1)->plan;
	# The source is a host path; a marker is `/.ok' after one.
	my @want = (File::Spec->canonpath('html/blog/b.md'), File::Spec->canonpath('site/blog') . '/.ok');
	is_deeply($plan->{node}->{'blog/b.md.html'}->{deps}, \@want, 'a first prerequisite written with ${@:R} is the source')
		or diag explain $plan->{node}->{'blog/b.md.html'}->{deps};
	like(rb($plan->{node}->{'blog/a.md.html'}->{recipe}), qr!conv html/blog/a\.md -o site/blog/a\.md\.html!, 'recipe for the first');
	like(rb($plan->{node}->{'blog/b.md.html'}->{recipe}), qr!conv html/blog/b\.md -o site/blog/b\.md\.html!, 'recipe for the second');
}

# A recipe (runs) as bytes
sub rb
{
	join '', map { "\t" . join("\n\t", @$_) . "\n" }
		RdKw::WwW::SiteConf::Builder::recipe_to_make(@_);
}

# --- a recipe is in make's words: what :Q made is the shell's, and its
# `$' is $$; one from a variable is make's
{
	my $dir = tempdir(CLEANUP => 1);
	make_path("$dir/html", "$dir/MY");
	open my $fh, '>', "$dir/html/a" or die; close $fh;
	open $fh, '>', "$dir/Makefile.in" or die;
	print $fh "a:\n\tx \${X:Q} \${X} \${W:S/a/\${X}/:Q} \${\@:Q}\n";
	close $fh or die;
	open $fh, '>', "$dir/MANIFEST" or die;
	print $fh "MAKE all\n\tNEED a\n";
	close $fh or die;
	write_make("$dir/MY/config.mk", { A => '.', B => '.', a => 'html', b => 'site', c => 'site',
		X => 'd$l $(x)', W => 'a',
		R => "$dir/Makefile.in", F => "$dir/MANIFEST", e => '.ok' }, prog => 'test');
	my $plan = RdKw::WwW::SiteConf->new(B => $dir, quiet => 1)->plan;
	is(rb($plan->{node}->{a}->{recipe}), "\tx 'd\$\$l \$\$(x)' d\$l \$(x) 'd\$\$l \$\$(x)' a\n",
		'what :Q made has $$, and only that (once, however deep)');
	# A :Q is not done yet: it is a word, which the backend quotes
	# after encoding it as bytes.
	is_deeply([ map { [ map { [ @$_[0, 1] ] } @$_ ] } @{ $plan->{node}->{a}->{recipe} } ], [ [
		[ text => 'x ' ], [ word => 'd$l $(x)' ], [ text => ' d$l $(x) ' ],
		[ word => 'd$l $(x)' ], [ text => ' ' ], [ word => 'a' ],
	] ], 'a recipe is lines of runs of text and words, without the tab or the line feed');
}

# --- recipe_target: a backend may specify ${@} and ${@:Q} (and ${.TARGET})
# itself in a recipe; with any other modifier, or out of a recipe, it
# is the target's own name
{
	local $sc->{recipe_target} = 1;
	local $sc->{rule_now} = {};
	my @runs;
	$sc->_subst('x ${@}/${.TARGET:Q} ${@:R}', 'x/y.md', 'test', undef, \@runs);
	is_deeply([ map { [ @$_[0, 1], @$_[3 .. $#$_] ] } @runs ], [
		[ text => 'x ' ], [ target => 'x/y.md', 0 ], [ text => '/' ],
		[ target => 'x/y.md', 1 ], [ text => ' x/y' ],
	], 'recipe_target: ${@} and ${@:Q} are runs of their own');
	is($sc->{rule_now}->{recipe_target}, 'x/y.md', '... and the rule records the target substitution and original path');
	is(rb([ \@runs ], target => sub { "<$_[0]," . ($_[1] ? 'q' : 'u') . '>' }),
		"\tx <x/y.md,u>/<x/y.md,q> x/y\n", '... which the backend substitutes');
	@runs = ([ target => 'a b', 'test', 1 ], [ text => ' ' ], [ target => 'c', 'test', 0 ]);
	is(rb([ \@runs ]), "\t'a b' c\n", '... or, if not, the name, as ${@} would be');
	local $sc->{rule_now} = {};
	is(s_('${@:R} ${@:T:Q} ${@:S/y/z/} ${a}/${@:H}', 'x/y.md'),
		"x/y y.md x/z.md html/x",
		'... any other modifier: the target\'s own name');
	ok(!exists $sc->{rule_now}->{recipe_target}, '... which is not a run of its own');
	is($sc->_subst('${@}', 'x/y.md', 'test'), 'x/y.md', '... and out of a recipe (a prerequisite), too');
}

# ... and in a plan, the node records that its recipe references the target
{
	my $dir = tempdir(CLEANUP => 1);
	make_path("$dir/html/d", "$dir/MY");
	for (qw( a d/b )) { open my $fh, '>', "$dir/html/$_" or die; close $fh; }
	open my $fh, '>', "$dir/Makefile.in" or die;
	print $fh "a:\n\tcp \${a}/\${<} \${B:Q}/\${b:Q}/\${\@:Q}\nd/b: \${a}/d/b\n\tcp \${a}/\${\@:T} \${b}/\${\@:R}\n";
	close $fh or die;
	open $fh, '>', "$dir/MANIFEST" or die;
	print $fh "MAKE all\n\tNEED a d/b\n";
	close $fh or die;
	write_make("$dir/MY/config.mk", { A => '.', B => '.', a => 'html', b => 'site', c => 'site',
		R => "$dir/Makefile.in", F => "$dir/MANIFEST", e => '.ok' }, prog => 'test');
	my $p = RdKw::WwW::SiteConf->new(B => $dir, quiet => 1);
	$p->{recipe_target} = 1;
	my $plan = $p->plan;
	is_deeply([ map { $plan->{node}->{$_}->{recipe_target} } qw( a d/b ) ], [ 'a', undef ],
		'recipe_target: the node records the original target path');
	is(rb($plan->{node}->{a}->{recipe}), "\tcp html/a site/a\n", '... which is the name, if the backend supplies no replacement');
}

# --- expand: as an assignment is; one expression alone may be undefined
{
	is($sc->expand('${W}'), 'aa ba', 'expand');
	is($sc->expand('${Nope:Dx}'), undef, '... one expression may be undefined');
	is($sc->expand('${Nope:U${Nope:Dx}}'), undef, '... and so may a value that is one');
	is($sc->expand('-${Nope:Dx}'), '-', '... but text joined to it is defined');
	is($sc->expand('${Nope:Dx}${Nope:Dx}'), '', '... and so are two expressions');
	is($sc->expand('${Nope:Ua${Nope:Dx}}'), 'a', '... and a value with text in it');
	is($sc->expand('${Empty}'), '', 'an empty value is empty');
	is($sc->expand('$$${^X:T}'), '$' . (File::Spec->splitpath(
		RdKw::WwW::SiteConf::Makefile::_exe_path($^X)))[2],
		'$$ is a $, and ${^X} is there');
	eval { $sc->expand('${W:Q}', where => 'here'); };
	like($@, qr/here: :Q \(shell quote\) is not valid in an expression/, ':Q is an error');
}

# --- an assignment of one undefined expression leaves the variable
# undefined; a header takes ${bin.perl}, but not ${.SHELL}
{
	my $dir = tempdir(CLEANUP => 1);
	make_path("$dir/html", "$dir/MY");
	open my $fh, '>', "$dir/html/a" or die;
	print $fh "# NEED: \${bin.perl}\n";
	close $fh or die;
	open $fh, '>', "$dir/Makefile.in" or die;
	print $fh "u = \${Nope:Dset}\nv = \${u:Uunset}-\${Nope:Dset}\na:\n\tx \${v} \${u:-dflt}\n";
	close $fh or die;
	open $fh, '>', "$dir/MANIFEST" or die;
	print $fh "MAKE all\n\tNEED a\n";
	close $fh or die;
	write_make("$dir/MY/config.mk", { A => '.', B => '.', a => 'html', b => 'site', c => 'site',
		R => "$dir/Makefile.in", F => "$dir/MANIFEST", e => '.ok',
		'bin/perl' => RdKw::WwW::SiteConf::Builder::slash_path($^X) }, prog => 'test');
	my $plan = RdKw::WwW::SiteConf->new(B => $dir, quiet => 1)->plan;
	# ${bin.perl} names a file that is there: perl, with `/', which a header
	# reads as it is.  A dependency is a host path.
	my $perl_dep = File::Spec->canonpath($^X);
	is(rb($plan->{node}->{a}->{recipe}), "\tx unset- dflt\n",
		'an assignment of one undefined expression is undefined');
	is(scalar(grep { $_ eq $perl_dep } @{ $plan->{node}->{a}->{deps} }), 1,
		'a header takes a dotted name') or diag explain $plan->{node}->{a}->{deps};
	open $fh, '>', "$dir/html/a" or die;
	print $fh "# NEED: \${.SHELL}\n";
	close $fh or die;
	eval { RdKw::WwW::SiteConf->new(B => $dir, quiet => 1)->plan; };
	like($@, qr/no such variable \$\{\.SHELL\}/, '... but not ${.SHELL}');
	open $fh, '>', "$dir/html/a" or die;
	print $fh "# NEED: \${bin/perl}\n";
	close $fh or die;
	$plan = RdKw::WwW::SiteConf->new(B => $dir, quiet => 1)->plan;
	is(scalar(grep { $_ eq $perl_dep } @{ $plan->{node}->{a}->{deps} }), 1,
		'... and the same name with a slash') or diag explain $plan->{node}->{a}->{deps};
	open $fh, '>', "$dir/html/a" or die;
	close $fh or die;
	open $fh, '>>', "$dir/Makefile.in" or die;
	print $fh "w = \${u}\n";
	close $fh or die;
	eval { RdKw::WwW::SiteConf->new(B => $dir, quiet => 1)->plan; };
	like($@, qr/undefined variable: \$\{u\}/, '... and so it is an error alone');
}

# --- ${^X}, ${.PERL}, ${.PERLPATH}: _exe and VMS
{
	my %c = (%Config, _exe => '.exe', perlpath => '/opt/bin/perl');
	local *RdKw::WwW::SiteConf::Makefile::Config = \%c;
	local $^O = 'MSWin32';
	local $^X = '/opt/bin/myperl';
	is(s_('${^X}'), '/opt/bin/myperl.exe', '${^X} appends _exe when absent');
	is(s_('${.PERL}'), '/opt/bin/myperl.exe', '${.PERL} aliases ${^X}');
	is(s_('${.PERLPATH}'), '/opt/bin/perl.exe', '${.PERLPATH} appends _exe to perlpath');
	{
		local $^X = '/opt/bin/myperl.EXE';
		local $c{perlpath} = '/opt/bin/perl.exe';
		is(s_('${^X}'), '/opt/bin/myperl.EXE', '${^X} keeps existing _exe case-insensitively');
		is(s_('${.PERLPATH}'), '/opt/bin/perl.exe', '${.PERLPATH} keeps existing _exe');
	}
	{
		local $^O = 'VMS';
		local $^X = 'PERL_ROOT:[000000]PERL.EXE';
		local $c{perlpath} = '/opt/bin/perl';
		is(s_('${^X}'), 'PERL_ROOT:[000000]PERL.EXE', '${^X} leaves VMS untouched');
		is(s_('${.PERLPATH}'), '/opt/bin/perl', '${.PERLPATH} leaves VMS untouched');
	}
}
