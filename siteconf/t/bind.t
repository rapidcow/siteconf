#!perl
#
# t/bind.t - MAKE: and BIND: in rules, names with parts, ${.UNDEF},
# and the :A and :? modifiers

use strict;
use warnings;
use Test::More tests => 88;
use FindBin;
use lib "$FindBin::Bin/lib";

use File::Path qw( make_path );
use File::Spec;
use File::Temp qw( tempdir );
use RdKw::WwW::GenGenLib qw( write_make );
use RdKw::WwW::SiteConf;
use RdKw::WwW::SiteConf::Builder ();

# A recipe (runs) as text
sub rb
{
	join '', map { "\t" . join("\n\t", @$_) . "\n" }
		RdKw::WwW::SiteConf::Builder::recipe_to_make(@_);
}

# The rules of a project whose Makefile.in is `rules', with %D in
# config.mk too; or undef, and the error.
sub rules
{
	my ($rules, %D) = @_;
	my $dir = tempdir(CLEANUP => 1);
	make_path("$dir/MY", "$dir/html");
	open my $fh, '>', "$dir/Makefile.in" or die "Makefile.in: $!";
	print $fh $rules;
	close $fh or die;
	write_make("$dir/MY/config.mk", {
		A => '.', B => '.', a => 'html', b => 'site', c => 'cache',
		R => "$dir/Makefile.in", F => "$dir/MANIFEST", e => '.ok', %D }, prog => 'test');
	my $r = eval { RdKw::WwW::SiteConf->new(B => $dir, quiet => 1)->_read_rules };
	($r, $@);
}

# The recipe of `target' in `rules', or the error
sub recipe
{
	my ($rules, $target, %D) = @_;
	my ($r, $err) = rules($rules, %D);
	$r or return $err;
	$r->{$target} or return "no rule for $target";
	rb($r->{$target}->{recipe});
}

my ($r, $err);

# --- MAKE: changes nothing
($r, $err) = rules("MAKE:about.html MAKE:index.html: NEED:\${A}/render\n\ttrue\n");
is_deeply($r && [ sort keys %$r ], [qw( about.html index.html )], 'MAKE: before each target')
	or diag $err;
is_deeply($r && $r->{'index.html'}->{deps}, ['render'], '... and the last one before the colon');
($r, $err) = rules("MAKE:\${c}/x.html: \${a}/x.md\n\ttrue\n");
ok($r && $r->{'${c}/x.html'}, 'MAKE:${c}/...') or diag $err;
(undef, $err) = rules("MAKE: x.html: y\n\ttrue\n");
like($err, qr/: `MAKE:' something\?/, 'MAKE: alone names nothing');

# --- BIND: among the targets
($r, $err) = rules("BIND:my.d=blog MAKE:\${my.d}/a.html: \${A}/\${my.d}.css\n\techo \${my.d}\n");
ok($r && $r->{'blog/a.html'}, 'BIND: before a target is for its name') or diag $err;
is_deeply($r && $r->{'blog/a.html'}->{deps}, ['blog.css'], '... the prerequisites');
is($r && rb($r->{'blog/a.html'}->{recipe}), "\techo blog\n", '... and the recipe');
($r, $err) = rules("a.html BIND:my.d=sub \${my.d}/b.html: \${A}/x\n\ttrue\n");
is_deeply($r && [ sort keys %$r ], [qw( a.html sub/b.html )], '... and for the targets after it alone')
	or diag $err;
(undef, $err) = rules("a.html \${my.d}/b.html BIND:my.d=sub: \${A}/x\n\ttrue\n");
like($err, qr/target is not preceded by a legal prefix/, '... not for those before it');
(undef, $err) = rules("BIND:my.t=\${\@} a.html: \${A}/x\n\ttrue\n");
like($err, qr/: too early for \$\{\@\}$/m, '${@} is not known among the targets');
(undef, $err) = rules("BIND:my.t=\${<} a.html: \${A}/x\n\ttrue\n");
like($err, qr/: too early for \$\{<\}$/m, '... nor ${<}');
is(recipe("BIND:my.t=\${\":\"} a.html: \${A}/x\n\techo \${my.t}\n", 'a.html'), "\techo :\n",
	'a colon among the targets is written ${":"}');

# --- BIND: among the prerequisites: for each target
my $per = "a.html b.html: BIND:my.s=\${\@:R}.md \${A}/\${a}/\${my.s}\n\techo \${my.s}\n";
($r, $err) = rules($per);
is($r && rb($r->{'a.html'}->{recipe}), "\techo a.md\n", 'BIND: among the prerequisites knows ${@}')
	or diag $err;
is($r && rb($r->{'b.html'}->{recipe}), "\techo b.md\n", '... for each target');
is_deeply($r && $r->{'b.html'}->{deps}, [File::Spec->canonpath('html/b.md')], '... and is for the prerequisites after it');
is(recipe("a.html: \${A}/x BIND:my.x=1\n\techo \${my.x}\na.html: \${A}/y\n", 'a.html'),
	"\techo 1\n", '... and for the recipe, whatever comes after');

# The source is the first word that is no BIND:.
my $made = "\${c}/page/x.html: \${a}/x.md\n\ttrue\n";
($r, $err) = rules($made . "x.html: BIND:my.p=page/\${\@} \${B}/\${c}/\${my.p}\n\tstamp \${<}\n");
is($r && $r->{'x.html'}->{impsrc}, 'page/x.html', 'the first word that is no BIND: is the source')
	or diag $err;
is($r && rb($r->{'x.html'}->{recipe}), "\tstamp page/x.html\n", '... and ${<} is its name');
($r, $err) = rules("x.html: BIND:my.s=x.md \${a}/\${my.s}\n\tcat \${<}\n");
is($r && $r->{'x.html'}->{src}, 'x.md', '... in ${a} too') or diag $err;

# ${<} is known after the word that may be the source.
(undef, $err) = rules("x.html: BIND:my.s=\${<} \${a}/y.md\n\ttrue\n");
like($err, qr/: too early for \$\{<\}$/m, '${<} before the source is too early');
(undef, $err) = rules("x.html: BIND:my.s=\${<}\n\ttrue\n");
like($err, qr/: too early for \$\{<\}$/m, '... and with no prerequisite after it');
is(recipe("x.html: \${a}/y.md BIND:my.s=\${<:R}\n\techo \${my.s}\n", 'x.html'), "\techo y\n",
	'${<} after the source');
is(recipe("x.html: \${A}/z BIND:my.s=\${<}\n\techo \${my.s}\n", 'x.html'), "\techo x.html\n",
	'... or after a first word that is no source: ${a}/${@}');
is(recipe("x.html: \${a}/y.md\nx.html: BIND:my.s=\${<}\n\techo \${my.s}\n", 'x.html'),
	"\techo y.md\n", '... or on a later line');
(undef, $err) = rules("x.html: \${a} BIND:my.s=\${<}\n\ttrue\n");
like($err, qr/: undefined \$\{<\} \(suppressed by \$\{a\}\)$/m,
	'${<} is undefined with ${a} alone');
(undef, $err) = rules("x.html: BIND:my.q=\${\@:Q} \${A}/x\n\ttrue\n");
like($err, qr/:Q \(shell quote\) is not valid in BIND$/m, ':Q is not valid in BIND');

# A BIND: is for its rule alone.
($r, $err) = rules("a.html: \${A}/x BIND:my.v=1\n\ttrue\nb.html: \${A}/\${my.v:Unone}\n\ttrue\n");
is_deeply($r && $r->{'b.html'}->{deps}, ['none'], 'a BIND: is for its rule alone') or diag $err;

# --- undefined, empty, and eager
is(recipe("x.html: \${A}/x BIND:my.u=\${.UNDEF}\n\techo \${my.u:Uundef}\n", 'x.html'),
	"\techo undef\n", 'BIND:x=${.UNDEF} leaves it undefined');
is(recipe("x.html: \${A}/x BIND:my.u\n\techo \${my.u:Uundef}\n", 'x.html'),
	"\techo undef\n", '... as BIND:x does');
is(recipe("x.html: \${A}/x BIND:my.e=\n\techo [\${my.e:Uundef}]\n", 'x.html'),
	"\techo []\n", 'BIND:x= is empty');
(undef, $err) = rules("x.html: \${A}/x BIND:my.u=\${.UNDEF:S/a/b/}\n\ttrue\n");
like($err, qr/: undefined variable: \$\{\.UNDEF\}$/m, '${.UNDEF:S/a/b/} is an error');
(undef, $err) = rules("x.html: \${A}/\${.UNDEF}\n\ttrue\n");
like($err, qr/\$\{\.UNDEF\}' expands to nothing/, '${.UNDEF} is always undefined');
is(recipe("x.html: \${A}/x BIND:my.p=\${my.q:Dset}\n\techo \${my.p:Uundef}\n", 'x.html'),
	"\techo undef\n", ':D of an undefined value, alone, is undefined');
is(recipe("x.html: \${A}/x BIND:my.a=1 BIND:my.b=\${my.a} BIND:my.a=2\n\techo \${my.a}\${my.b}\n",
	'x.html'), "\techo 21\n", 'a BIND: is evaluated where it is');

# --- names
is(recipe("x.html: \${A}/x BIND:my/v=1\n\techo \${my.v}\${my/v}\n", 'x.html'), "\techo 11\n",
	'my/v and my.v are one name');
for my $bad ('BIND:=x', 'BIND:.TARGET=x', 'BIND:@=x', 'BIND:my..v=x', 'BIND:my.v.=x', 'BIND:a b=x') {
	(my $w = $bad) =~ s/ /\${" "}/;
	(undef, $err) = rules("x.html: \${A}/x $w\n\ttrue\n");
	like($err, qr/: bad BIND syntax$/m, "$bad: not a name");
}
for my $builtin (qw( A a B b c F R e )) {
	(undef, $err) = rules("x.html: \${A}/x BIND:$builtin=y\n\ttrue\n");
	like($err, qr/: cannot BIND built-in name \$\{$builtin\}$/m, "BIND:$builtin=");
	($r, $err) = rules("x.html: \${A}/x BIND:$builtin\n\techo \${$builtin:Uundef}\n");
	is($r && rb($r->{'x.html'}->{recipe}), "\techo undef\n", "BIND:$builtin undefines it") or diag $err;
	(undef, $err) = rules("x.html: \${A}/x BIND:$builtin BIND:$builtin=y\n\ttrue\n");
	like($err, qr/: cannot BIND built-in name \$\{$builtin\}$/m, "... and BIND:$builtin= after it is still an error");
}
(undef, $err) = rules("x.html: \${A}/x BIND:www.title=y\n\ttrue\n", 'www/title' => 'Hi');
like($err, qr/: cannot BIND configured name \$\{www\.title\}$/m, 'what is configured cannot be bound');
($r, $err) = rules("x.html: \${A}/x BIND:www.title\n\techo \${www.title:Uundef}\n"
	. "y.html: \${A}/x\n\techo \${www.title}\n", 'www/title' => 'Hi');
is($r && rb($r->{'x.html'}->{recipe}), "\techo undef\n", '... but can be undefined') or diag $err;
is($r && rb($r->{'y.html'}->{recipe}), "\techo Hi\n", '... for its rule alone');
(undef, $err) = rules("x.html: \${A}/x BIND:www.title BIND:www.title=y\n\ttrue\n", 'www/title' => 'Hi');
like($err, qr/: cannot BIND configured name \$\{www\.title\}$/m, '... and then still not bound');
($r, $err) = rules("x.html: \${A}/x BIND:bin\n\techo \${bin:Uundef} \${bin.perl}\n",
	bin => 'B', 'bin/perl' => 'P');
is($r && rb($r->{'x.html'}->{recipe}), "\techo undef P\n",
	'undefining one of two configured relatives leaves the other') or diag $err;
(undef, $err) = rules("x.html: \${A}/x BIND:www=y\n\ttrue\n", 'www/title' => 'Hi');
like($err, qr/: cannot BIND \$\{www\} while \$\{www\.title\} is defined$/m,
	'... nor a name above it');

# A variable that Makefile.in defines must be undefined first.
(undef, $err) = rules("g = 1\nx.html: \${A}/x BIND:g=2\n\ttrue\n");
like($err, qr/: cannot BIND name \$\{g\} while it is defined$/m, 'a defined variable');
($r, $err) = rules("g = 1\nx.html: \${A}/x BIND:g BIND:g=2\n\techo \${g}\ny.html: \${A}/x\n\techo \${g}\n");
is($r && rb($r->{'x.html'}->{recipe}), "\techo 2\n", '... can be bound once it is undefined') or diag $err;
is($r && rb($r->{'y.html'}->{recipe}), "\techo 1\n", '... for its rule alone');
is(recipe("g = \${.UNDEF}\nx.html: \${A}/x BIND:g=2\n\techo \${g}\n", 'x.html'), "\techo 2\n",
	'one that is undefined can be bound');
is(recipe("x.html: \${A}/x BIND:my.v=1 BIND:my.v=2\n\techo \${my.v}\n", 'x.html'), "\techo 2\n",
	'what a BIND: bound can be bound again');
my $bin = "bin.perl = /usr/bin/perl\n";
(undef, $err) = rules($bin . "x.html: \${A}/x BIND:bin=y\n\ttrue\n");
like($err, qr/: cannot BIND \$\{bin\} while \$\{bin\.perl\} is defined$/m,
	'a name above a defined one');
($r, $err) = rules($bin . "x.html: \${A}/x BIND:bin\n\techo \${bin.perl}\n");
is($r && rb($r->{'x.html'}->{recipe}), "\techo /usr/bin/perl\n",
	'... and undefining it changes nothing') or diag $err;
(undef, $err) = rules("x.html: \${A}/x BIND:my=1 BIND:my.v=2\n\ttrue\n");
like($err, qr/: cannot BIND \$\{my\.v\} while \$\{my\} is defined$/m, 'a name under a defined one');
is(recipe($bin . "x.html: \${A}/x BIND:bin.perl BIND:bin=y\n\techo \${bin}\n", 'x.html'), "\techo y\n",
	'... once that is undefined');

# Names with parts at the top level, which are for every rule after them
($r, $err) = rules("tool.dir = gen\ntool/name = t\nx.html: \${A}/\${tool.dir}/\${tool.name}\n\ttrue\n");
is_deeply($r && $r->{'x.html'}->{deps}, [File::Spec->canonpath('gen/t')], 'a.b = and a/b = at the top level') or diag $err;
(undef, $err) = rules("tool.dir = gen\ntool = x\n");
like($err, qr/: cannot define \$\{tool\} while \$\{tool\.dir\} is defined$/m, '... under the same rules');
(undef, $err) = rules("tool.dir = gen\ntool/dir = x\n");
like($err, qr/: \$\{tool\/dir\} is already defined$/m, '... and once');

# --- :A and :?
my $gun = "x.html: \${A}/x BIND:my.g=\${my.path:-\${my.m:?You don't have a gunicorn; please get a gunicorn.}}\n"
	. "\techo \${my.g}\n";
like(recipe($gun, 'x.html'), qr/: \$\{my\.m\}: You don't have a gunicorn; please get a gunicorn\.$/m,
	':? with a message');
is(recipe("my.m = gunicorn\n" . $gun, 'x.html'), "\techo gunicorn\n", '... and without the need for it');
like(recipe("x.html: \${A}/x BIND:my.v=\${my.u:Aplease set it}\n\ttrue\n", 'x.html'),
	qr/: \$\{my\.u\}: please set it$/m, ':A of an undefined variable');
is(recipe("x.html: \${A}/x BIND:my.e= BIND:my.v=[\${my.e:Aplease set it}]\n\techo \${my.v}\n", 'x.html'),
	"\techo []\n", '... and of an empty one');
like(recipe("x.html: \${A}/x BIND:my.e= BIND:my.v=\${my.e:?}\n\ttrue\n", 'x.html'),
	qr/: empty variable: \$\{my\.e\}$/m, ':? alone of an empty variable');
