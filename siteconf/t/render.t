#!perl
#
# t/render.t - the web preset's stock renderer,
# as siteconf -i writes it; and how it finds
# the page's path and file name
#
# For the even more general-purpose tem preset
# introduced in siteconf 0.03, see t/general.t.

use strict;
use warnings;
use Test::More;
use FindBin;
use lib "$FindBin::Bin/lib";
use E2E qw( capture );
use TestPaths qw( project_root script_path perl5lib );

use File::Path qw( make_path );
use File::Spec;
use File::Temp qw( tempdir );
use RdKw::WwW::GenGenLib qw( write_make );

for my $m (qw( Template RdKw::WwW::GenLib )) {
	eval "require $m; 1" or plan skip_all => "$m is not installed";
}
my $script = script_path();
plan tests => 80 + 3 + 29;
# The preset comes from the built share (not from an installed one, which
# is what File::ShareDir would find if the build is not in front)
local $ENV{PERL5LIB} = join ':', project_root() . '/blib/lib', perl5lib();

my $tmp = tempdir(CLEANUP => 1);
chdir $tmp or die $!;
make_path('project/bin', 'B/MY');

sub slurp {
	open my $fh, '<', $_[0] or die "$_[0]: $!";
	local $/; <$fh>;
}
sub spew {
	my ($name, $text) = @_;
	(my $d = $name) =~ s{/[^/]*\z}{};
	make_path($d) if $d ne $name;
	open my $fh, '>', $name or die "$name: $!";
	print $fh $text;
	close $fh or die;
}

# run from unicode.t without locale encoding
sub run
{
	my ($dir, $env, @argv) = @_;
	my $out = capture({ dir => $dir, env => $env, stderr => 1 }, $^X, @argv);
	($? >> 8, $out);
}

# Write the renderer the way anybody gets one
{
	my $out = capture({ stderr => 1 }, $^X, $script, 'init', '-P', 'web', '-SA=project',
		'-o', 'render:bin/render-page',
		'-M', "RdKw::WwW::GenLib=$RdKw::WwW::GenLib::VERSION");
	ok($? == 0 && -f 'project/bin/render-page', 'siteconf init writes the renderer')
		or BAIL_OUT("init failed:\n$out");
}
write_make('B/MY/option.mk', { 'www/site_url' => 'https://example.test', 'www/base_url' => '/' }, prog => 'test');

# Render project/$file, whose header HAVEs $have, with ${a} set to $a
# Include the remaining definitions from %D.  The page contains $body.
# Returns (exit status, output or error).  The output comes after any
# warnings, so that a test of the output fails if there are some.
our $body = "[% path %]|[% locate('y.html') %]\n";
our @vopt;
our $renderer = 'bin/render-page';
sub render {
	my ($a, $have, $file, %D) = @_;
	write_make('B/MY/config.mk', {
		A => '../project', B => '../B', a => $a, b => 'public', c => 'public',
		R => 'Makefile.in', F => 'MANIFEST', e => '.ok', %D }, prog => 'test');
	my $header = defined $have ? "[%\n# HAVE: $have\n-%]\n" : '';
	spew("project/$file", $header . $body);
	unlink 'project/out.html';
	my $err = capture({ dir => 'project', stderr => 1 },
		$^X, $renderer, '-B', "$tmp/B", @vopt, $file, 'out.html');
	my $status = $? >> 8;
	return ($status, $status ? $err : $err . slurp('project/out.html'));
}

# A page whose HAVE declaration resolves to its source: the path is
# what is left of the source after ${a}
for my $case (
	[ 'src', '${a}/x.html',         'src/x.html',     "x.html|y.html\n",        'braced ${a}' ],
	[ 'src', '${a}/art/x.html',     'src/art/x.html', "art/x.html|../y.html\n", 'in a directory' ],
	[ 'src', '$a/x.html',           'src/x.html',     "x.html|y.html\n",        'bare $a' ],
	[ 'src', 'src/x.html',          'src/x.html',     "x.html|y.html\n",        'literal prefix' ],
	[ 'src', '${A}/${a}/x.html',    'src/x.html',     "x.html|y.html\n",        '${A}/ in front' ],
	[ 'src', '${a}//x.html',        'src/x.html',     "x.html|y.html\n",        'a doubled slash does not leave a leading one' ],
	[ 'src/', '${a}/x.html',        'src/x.html',     "x.html|y.html\n",        'trailing slash in ${a}' ],
	[ 'src/', 'src/x.html',         'src/x.html',     "x.html|y.html\n",        '... and in a literal prefix' ],
	[ '.',   'x.html',              'x.html',         "x.html|y.html\n",        'a is `.\': bare name' ],
	[ '.',   '${a}/art/x.html',     'art/x.html',     "art/x.html|../y.html\n", 'a is `.\': ${a}/' ],
	[ '.',   '${A}/art/x.html',     'art/x.html',     "art/x.html|../y.html\n", 'a is `.\': ${A}/' ],
) {
	my ($a, $have, $file, $want, $name) = @$case;
	my ($status, $got) = render($a, $have, $file);
	is($got, $want, "HAVE $have, a = `$a': $name") or diag "(exit $status)";
}

# a variable that the renderer does not read is an error
{
	my ($status, $err) = render('src', '${a}/${sub}/x.html', 'src/art/x.html', sub => 'art');
	isnt($status, 0, 'a variable in HAVE that the renderer does not read: fails');
	like($err, qr/bad substitution: \$\{sub\}/, '... and reports the error');
}

# a HAVE that is not the source is refused with a reason
{
	my ($status, $err) = render('src', 'other/x.html', 'src/x.html');
	isnt($status, 0, 'HAVE is another file: fails');
	# The renderer names the host path of each file, and what HAVE
	# resolves to if that is spelled otherwise.
	my $src_x = File::Spec->canonpath('src/x.html');
	like($err, qr/You HAVE `other\/x\.html'[^\n]*,\n.*but I got `\Q$src_x\E'/, '... and reports the error');

	($status, $err) = render('src', '${b}/x.html', 'src/x.html');
	isnt($status, 0, 'HAVE in another variable: fails');
	my $public_x = File::Spec->canonpath('public/x.html');
	like($err, qr/You HAVE `\$\{b\}\/x\.html' \(aka `\Q$public_x\E'\)/, '... and reports the error');

	($status, $err) = render('src', '${a}/x.html', 'src/x.html', a => 'src');
	is($status, 0, 'sanity: a good one still works');

	($status, $err) = render('src', undef, 'src/x.html');
	isnt($status, 0, 'no HAVE: fails');
	like($err, qr/src\/x\.html.*missing HAVE/, '... and reports the error');

	# a stray dollar sign is not a variable (and is not dropped)
	($status, $err) = render('src', '${a}/x$.html', 'src/x$.html');
	is($err, "x\$.html|y.html\n", 'a stray dollar sign in HAVE is a literal one');
}

# what is under ${a} is what a page may `locate' relative to
{
	my ($status, $got) = render('src', '${a}/art/deep/x.html', 'src/art/deep/x.html');
	is($got, "art/deep/x.html|../../y.html\n", 'path is relative to the page, however deep');
}

# path is the URI path of the page; file is its file name
{
	local $body = "[% path %]|[% file %]|[% locate('y.html') %]"
		. "|[% path('c d%') %]|[% file('c%20d%25') %]\n";
	my ($status, $got) = render('src', '${a}/a${U+0020}b/x%.html', 'src/a b/x%.html');
	is($got, "a%20b/x%25.html|a b/x%.html|../y.html|c%20d%25|c d%\n",
		'path, file, locate, path(FILE) and file(PATH)') or diag "(exit $status)";
}

# The file is, from the most preferred: -v file, GIVE, or the source under
# ${a}, ${B}/${b} or ${B}/${c}.  The path is -v path, PAVE, or that of the file.
{
	# The rest of the header follows HAVE.
	local $body = "[% path %]|[% file %]|[% locate('y.html') %]\n";
	my $have = "\${a}/x.html\n# PAVE: paved/p%7E.html\n# GIVE: given/g\${U+0020}x.html";
	my ($status, $got) = render('src', $have, 'src/x.html');
	is($got, "paved/p%7E.html|given/g x.html|../y.html\n", 'PAVE names the path, GIVE the file')
		or diag "(exit $status)";
	{
		local @vopt = ('-v', 'file=v/f.html');
		($status, $got) = render('src', $have, 'src/x.html');
		is($got, "paved/p%7E.html|v/f.html|../y.html\n", '-v file replaces GIVE, but not PAVE')
			or diag "(exit $status)";
		local @vopt = ('-v', 'file=v/f.html', '-v', 'path=w/p.html');
		($status, $got) = render('src', $have, 'src/x.html');
		is($got, "w/p.html|v/f.html|../y.html\n", '... and -v path the path');
	}
	local $body = "[% path %]|[% file %]\n";
	($status, $got) = render('src', "\${a}/x.html\n# GIVE: given/g\${U+0020}x.html", 'src/x.html');
	is($got, "given/g%20x.html|given/g x.html\n", 'GIVE alone names the path too');
	{
		local @vopt = ('-v', 'file=v/f x.html');
		($status, $got) = render('src', "\${a}/x.html\n# GIVE: given/g.html", 'src/x.html');
		is($got, "v/f%20x.html|v/f x.html\n", '... and so does -v file, without PAVE')
			or diag "(exit $status)";
	}
	local $body = "[% path %]\n";
	($status, $got) = render('src', "\${a}/x.html\n# GIVE: \${a}/x.html", 'src/x.html');
	like($got, qr/bad substitution: \$\{a\}/, 'GIVE has no variables');
}

# The file is inferred from the source unless GIVE or -v file names it,
# and only that inference needs HAVE.  PAVE and -v path name only the
# path, so a page with either still needs a HAVE that is the source.
{
	local $body = "[% path %]|[% file %]\n";
	my ($status, $got) = render('src', "other/x.html\n# GIVE: g.html", 'src/x.html');
	is($got, "g.html|g.html\n", 'with GIVE, HAVE is not checked') or diag "(exit $status)";
	{
		local @vopt = ('-v', 'file=v.html');
		($status, $got) = render('src', 'other/x.html', 'src/x.html');
		is($got, "v.html|v.html\n", '... nor with -v file') or diag "(exit $status)";
	}
	($status, $got) = render('src', "other/x.html\n# PAVE: p.html", 'src/x.html');
	like($got, qr/You HAVE `other\/x\.html'/, 'with PAVE, HAVE is checked');
	($status, $got) = render('src', "\${a}/x.html\n# PAVE: p.html", 'src/x.html');
	is($got, "p.html|x.html\n", '... and gives the file') or diag "(exit $status)";
	{
		local @vopt = ('-v', 'path=w.html');
		($status, $got) = render('src', 'other/x.html', 'src/x.html');
		like($got, qr/You HAVE `other\/x\.html'/, 'with -v path, HAVE is checked');
		($status, $got) = render('src', '${a}/x.html', 'src/x.html');
		is($got, "w.html|x.html\n", '... and gives the file') or diag "(exit $status)";
	}
}
{
	local $body = "[% path %]|[% file %]\n";
	# Template refuses `../', so this ${B} is in the project.
	write_make('B/MY/config.mk', {
		A => '../project', B => 'bld', a => 'src', b => 'public', c => 'temp' }, prog => 'test');
	spew('project/bld/temp/t/x.html', "[%# HAVE: \${B}/\${c}/t/x.html: -%]\n$body");
	my $got = capture({ dir => 'project', stderr => 1 },
		$^X, 'bin/render-page', '-B', "$tmp/B", 'bld/temp/t/x.html');
	is($got, "t/x.html|t/x.html\n", 'a source under ${B}/${c}, to the standard output');
}

# A source elsewhere has neither a file nor a path.  That is an error only
# for bare path, and for a locate that is relative to the page.
{
	my @elsewhere = ('src', 'elsewhere/x.html', 'elsewhere/x.html');
	local $body = "[% file.defined ? 'file' : 'no file' %]|[% locate('/y.html') %]|[% locate('//y.html') %]|[% path('a b') %]\n";
	my ($status, $got) = render(@elsewhere);
	is($got, "no file|/y.html|https://example.test/y.html|a%20b\n",
		'without a path, a page that does not need it') or diag "(exit $status)";

	local $body = "[% path %]\n";
	($status, $got) = render(@elsewhere);
	isnt($status, 0, '... but bare path fails');
	like($got, qr/path error - undefined path$/m, '... and reports the error');
	foreach my $spec ('y.html', './y.html', '/./y.html') {
		local $body = "[% locate('$spec') %]\n";
		($status, $got) = render(@elsewhere);
		isnt($status, 0, "... and locate of $spec fails");
		like($got, qr/locate error - undefined base$/m, '... and reports the error');
	}

	local $body = "[% setpath('a/b.html') %][% path %]|[% locate('y.html') %]\n";
	($status, $got) = render(@elsewhere);
	is($got, "a/b.html|../y.html\n", 'setpath gives a path to a page without one')
		or diag "(exit $status)";
	local $body = "[% path %]|[% file.defined ? 'file' : 'no file' %]\n";
	($status, $got) = render('src', "elsewhere/x.html\n# PAVE: a/p.html", 'elsewhere/x.html');
	is($got, "a/p.html|no file\n", '... as does PAVE, which gives no file') or diag "(exit $status)";
	local @vopt = ('-v', 'path=a/w.html');
	($status, $got) = render(@elsewhere);
	is($got, "a/w.html|no file\n", '... and -v path') or diag "(exit $status)";
}

# A site may patch the renderer with its own rule from file to path.  Here,
# pages are under www/, and any other file has no path.  The rule is in one
# place: it applies to every file, and to no path that is given.
{
	my $render = slurp('project/bin/render-page');
	$render =~ s/^(\t: file2uri\()\$file(, prog => \$prog\);)$/$1uproot('www', \$file)$2/m
		or die "Cannot patch the renderer's path";
	spew('project/bin/render-www', $render);
	local $renderer = 'bin/render-www';
	local $body = "[% path %]|[% file %]|[% locate('y.html') %]\n";
	my @page = ('.', '${a}/www/art/x.html', 'www/art/x.html');
	my ($status, $got) = render(@page);
	is($got, "art/x.html|www/art/x.html|../y.html\n", 'www/ rule: the source') or diag "(exit $status)";
	($status, $got) = render('.', "\${a}/www/x.html\n# GIVE: www/art/g.html", 'www/x.html');
	is($got, "art/g.html|www/art/g.html|../y.html\n", '... GIVE') or diag "(exit $status)";
	($status, $got) = render('.', "\${a}/www/x.html\n# PAVE: www/p.html", 'www/x.html');
	is($got, "www/p.html|www/x.html|../y.html\n", '... PAVE is taken as it is') or diag "(exit $status)";
	{
		local @vopt = ('-v', 'file=www/art/v.html');
		($status, $got) = render(@page);
		is($got, "art/v.html|www/art/v.html|../y.html\n", '... -v file') or diag "(exit $status)";
		local @vopt = ('-v', 'path=www/w.html');
		($status, $got) = render(@page);
		is($got, "www/w.html|www/art/x.html|../y.html\n", '... -v path is taken as it is') or diag "(exit $status)";
	}

	local $body = "[% file %]|[% locate('/y.html') %]\n";
	($status, $got) = render('.', '${a}/etc/rc', 'etc/rc');
	is($got, "etc/rc|/y.html\n", '... a file that is not a page renders without a path') or diag "(exit $status)";
	($status, $got) = render('src', 'elsewhere/x.html', 'elsewhere/x.html');
	is($got, "|/y.html\n", '... and so does a source without a file') or diag "(exit $status)";
	local $body = "[% path %]\n";
	($status, $got) = render('.', '${a}/etc/rc', 'etc/rc');
	like($got, qr/path error - undefined path$/m, '... until it asks for its path');
}

# the page can set its own path and file; it has escape and expand, and -v sets
# variables, but not the built-in ones
{
	local $body = "[% setpath('a/b/c.html') %][% setfile('f') %][% path %]|[% file %]"
		. "|[% locate('y.html') %]|[% escape('a b\$') %]|[% escape('\xc3\xa9 x', unicode => 1) %]"
		. "|[% expand('\${B}/\${b}/x y.css') %]|[% slug.cat %]\n";
	local @vopt = ('-v', 'slug.cat=meow');
	my ($status, $got) = render('src', '${a}/x.html', 'src/x.html');
	is($got, "a/b/c.html|f|../../y.html|a\${U+0020}b\${\$}|\xc3\xa9\${U+0020}x|" . File::Spec->canonpath('../B/public/x y.css') . "|meow\n",
		'setpath, setfile, escape, expand and -v') or diag "(exit $status)";
	foreach my $v ('locate=x', 'D.x=1', 'path.x=1', 'setfile=1', 'expand=1') {
		local @vopt = ('-v', $v);
		($status, $got) = render('src', '${a}/x.html', 'src/x.html');
		like($got, qr/-v \S+: cannot set built-in variable/, "-v $v: fails");
	}
	local @vopt = ('-v', 'path');
	($status, $got) = render('src', '${a}/x.html', 'src/x.html');
	isnt($status, 0, '-v path, without a value: fails');
	local @vopt = ();
	local $body = "[% expand('\${nope}/x') %]\n";
	($status, $got) = render('src', '${a}/x.html', 'src/x.html');
	is($got, "x\n", 'expand: an undefined variable is empty, as for subs_deps') or diag "(exit $status)";
	local $body = "[% expand('\${nope}/x', on_missing => 'croak') %]\n";
	($status, $got) = render('src', '${a}/x.html', 'src/x.html');
	like($got, qr/expand error - subs_deps: bad substitution: \$\{nope\}/, '... and with croak, an error');
}

# path, file, setpath, setfile, escape and expand check how many arguments they get
{
	my ($status, $got);
	foreach my $call ("path('a', 'b')", "file('a', 'b')", 'setpath()', "setfile('a', 'b')",
		'escape()', "escape('a', 'b', 'c')", 'expand()') {
		local $body = "[% $call %]\n";
		($status, $got) = render('src', '${a}/x.html', 'src/x.html');
		like($got, qr/usage error - \[% \w+\(/, "$call: fails");
	}
}

# the renderer is stateless between runs of different ${a}
{
	my ($s1, $o1) = render('one', '${a}/x.html', 'one/x.html');
	my ($s2, $o2) = render('two', '${a}/x.html', 'two/x.html');
	is($o1, $o2, 'same page, different a: same path');
	like($o1, qr/\Ax\.html\|/, '... that is relative to a');
}

# the page is the thing that is rendered: the output is the file's own text
{
	my ($status, $got) = render('src', '${a}/x.html', 'src/x.html');
	unlike($got, qr/HAVE/, 'the header is not in the output (it is a TT comment)');
	is(scalar(() = $got =~ /\n/g), 1, '... and only the one line is');
}

# -MRdKw::WwW::GenGenLib::Template::Provider: what a page loads is what
# it declares
SKIP: {
	eval { require RdKw::WwW::GenGenLib::Template::Provider; 1; }
		or skip 'RdKw::WwW::GenGenLib::Template::Provider is not installed', 3;
	my $run = sub {
		my $out = capture({ dir => 'project', stderr => 1 }, $^X, @_);
		($? >> 8, $out);
	};
	my ($status, $out) = $run->($script, 'init', '-q', '-P', 'web',
		'-o', 'configure:/dev/null', '-o', 'render:bin/render-checked',
		'-MRdKw::WwW::GenGenLib::Template::Provider');
	is($status, 0, 'init with the provider') or diag $out;
	render('src', '${a}/x.html', 'src/x.html');	# config.mk, for a = src
	spew('project/src/inc.html', 'included');
	spew('project/src/x.html', "[%#\n# HAVE: \${a}/x.html\n# NEED: \${a}/inc.html\n-%]\n[% INCLUDE inc.html %]\n");
	($status, $out) = $run->('bin/render-checked', '-B', "$tmp/B", 'src/x.html', 'out.html');
	is($status ? $out : slurp('project/out.html'), "included\n", 'a declared INCLUDE is loaded');
	spew('project/src/x.html', "[%#\n# HAVE: \${a}/x.html\n-%]\n[% INCLUDE inc.html %]\n");
	($status, $out) = $run->('bin/render-checked', '-B', "$tmp/B", 'src/x.html', 'out.html');
	my $inc_src = File::Spec->canonpath('src/inc.html');
	like($out, qr/undeclared dependency: `\Q$inc_src\E'/,
		'... and by default, an undeclared one is refused (CHECK_DEPS)');
}

# -Sopt.site_url and -Sopt.base_url name the options that the render
# reads as its URLs.
{
	my $out = capture({ dir => 'project', stderr => 1 },
		$^X, $script, 'init', '-q', '-P', 'web', '-o', 'configure:/dev/null',
		'-o', 'render:bin/render-named',
		'-Sopt.site_url=site.url', '-Sopt/base_url=site.base');
	is($?, 0, 'init with -Sopt.site_url and -Sopt.base_url') or diag $out;
	like(slurp('project/bin/render-named'),
		qr/^my \@opts = \(my \(\$site_url, \$base_url\) = qw\( site\/url site\/base \)\);$/m,
		'... which the render reads');
	write_make('B/MY/option.mk', { 'www/site_url' => 'https://example.test',
		'www/base_url' => '/', 'site/url' => 'https://named.test',
		'site/base' => '/sub/' }, prog => 'test');
	spew('project/src/x.html', "[%\n# HAVE: \${a}/x.html\n-%]\n[% locate('//y.html') %]\n");
	$out = capture({ dir => 'project', stderr => 1 },
		$^X, 'bin/render-named', '-B', "$tmp/B", 'src/x.html', 'out.html');
	is($? ? $out : slurp('project/out.html'), "https://named.test/sub/y.html\n", '... and locate uses them');
}

# A JUST-NEED or JUST-WANT of a file in ${B}/MY/var or ${B}/MY/opt
# loads the variable or the option of that file, by its alias or by
# its name.  A JUST-WANT alone may be missing.
{
	my $page = sub {
		my ($header, $body) = @_;
		spew('project/src/x.html', "[%\n# HAVE: \${a}/x.html\n$header-%]\n$body\n");
		unlink 'project/out.html';
		my $out = capture({ dir => 'project', stderr => 1 },
			$^X, 'bin/render-page', '-B', "$tmp/B", 'src/x.html', 'out.html');
		my $status = $? >> 8;
		($status, $status ? $out : slurp('project/out.html'));
	};
	render('src', '${a}/x.html', 'src/x.html');	# config.mk, for a = src
	write_make('B/MY/config.km', { flavor => '1,flav' }, prog => 'test');
	# Write LF alone: a CR before it would be part of the value.
	make_path('B/MY/var');
	open my $fh, '>:raw', 'B/MY/var/flav' or die "B/MY/var/flav: $!";
	print $fh "sweet\n";
	close $fh or die;
	write_make('B/MY/option.mk', { 'www/site_url' => 'https://example.test',
		'www/base_url' => '/', greeting => 'hi' }, prog => 'test');

	my ($status, $got) = $page->(
		"# JUST-NEED: \${B}/MY/var/flav \$B/MY/opt/greeting \${B}/MY/var/b\n",
		'[% O.greeting %] [% D.flavor %] [% D.b %]');
	is($got, "hi sweet public\n",
		'a variable by its alias, an option by a bare $B, and a name the render reads anyway')
		or diag "(exit $status)";

	($status, $got) = $page->("# JUST-WANT: \${B}/MY/var/gone\n",
		"[% D.exists('gone') ? 'there' : 'missing' %]");
	is($got, "missing\n", 'a JUST-WANT may be missing') or diag "(exit $status)";

	($status, $got) = $page->("# JUST-NEED: \${B}/MY/var/gone\n", '');
	isnt($status, 0, 'a missing JUST-NEED: fails');
	like($got, qr/missing variable `gone'/, '... and reports the error');

	($status, $got) = $page->("# JUST-NEED: \${B}/MY/opt/gone\n# JUST-WANT: \${B}/MY/opt/gone\n", '');
	isnt($status, 0, 'a JUST-NEED that is also a JUST-WANT: fails when missing');
	like($got, qr/missing option `gone'/, '... and reports the error');

	# A JUST-WANT does not make optional a name that the renderer reads.
	my $config = slurp('B/MY/config.mk');
	(my $no_c = $config) =~ s/^c=.*\n//m;
	spew('B/MY/config.mk', $no_c);
	($status, $got) = $page->("# JUST-WANT: \${B}/MY/var/c\n", '');
	isnt($status, 0, 'a JUST-WANT of a name the renderer reads: fails when missing');
	like($got, qr/missing variable `c'/, '... and reports the error');
	spew('B/MY/config.mk', $config);

	# The URL options are optional.  Without them, locate fails on
	# `//x' and `/x' alone.
	write_make('B/MY/option.mk', {}, prog => 'test');
	($status, $got) = $page->('', "[% locate('y.html') %]");
	is($got, "y.html\n", 'without the URL options, a page that does not need them')
		or diag "(exit $status)";
	($status, $got) = $page->('', "[% locate('//y.html') %]");
	isnt($status, 0, '... but locate of //y.html fails');
	like($got, qr/locate error - undefined site_url/, '... for want of site_url');
	($status, $got) = $page->('', "[% locate('/y.html') %]");
	isnt($status, 0, '... and locate of /y.html fails');
	like($got, qr/locate error - undefined base_url/, '... for want of base_url');

	write_make('B/MY/option.mk', { 'www/base_url' => '/sub/' }, prog => 'test');
	($status, $got) = $page->('', "[% locate('/y.html') %]");
	is($got, "/sub/y.html\n", 'with base_url alone, locate of /y.html')
		or diag "(exit $status)";
	($status, $got) = $page->('', "[% locate('//y.html') %]");
	like($got, qr/locate error - undefined site_url/, '... but not of //y.html');

	write_make('B/MY/option.mk', { 'www/site_url' => 'https://example.test/sub/' },
		prog => 'test');
	($status, $got) = $page->('', "[% locate('/y.html') %]");
	is($got, "/sub/y.html\n", 'with site_url alone, base_url is its path')
		or diag "(exit $status)";

	write_make('B/MY/option.mk', {}, prog => 'test');
	($status, $got) = $page->("# JUST-NEED: \${B}/MY/opt/www/site_url\n", '');
	isnt($status, 0, 'a JUST-NEED of a URL option makes it required');
	like($got, qr/missing option `www\/site_url'/, '... and reports the error');

	# An undefined base_url is the path of site_url.
	write_make('B/MY/option.mk', { 'www/site_url' => 'https://example.test/sub/',
		'www/base_url' => undef }, prog => 'test');
	($status, $got) = $page->('', "[% locate('//y.html') %]");
	is($got, "https://example.test/sub/y.html\n",
		'base_url may be undefined in option.mk') or diag "(exit $status)";

	write_make('B/MY/option.km', { 'www/base_url' => 1 }, prog => 'test');
	spew('B/MY/opt/www/base_url', '');
	write_make('B/MY/option.mk', { 'www/site_url' => 'https://example.test/sub/',
		'www/base_url' => '/' }, prog => 'test');
	($status, $got) = $page->("# JUST-NEED: \${B}/MY/opt/www/base_url\n",
		"[% locate('//y.html') %]");
	is($got, "https://example.test/sub/y.html\n",
		'... and so is an empty file in MY/opt, which a JUST-NEED names')
		or diag "(exit $status)";
	unlink 'B/MY/option.km', 'B/MY/opt/www/base_url';

	write_make('B/MY/option.mk', { 'www/site_url' => undef, 'www/base_url' => '/sub/' },
		prog => 'test');
	($status, $got) = $page->('', "[% locate('/y.html') %]");
	is($got, "/sub/y.html\n", 'site_url may be undefined in option.mk')
		or diag "(exit $status)";
	($status, $got) = $page->('', "[% locate('//y.html') %]");
	like($got, qr/locate error - undefined site_url/, '... and then // fails');

	write_make('B/MY/option.mk', { 'www/site_url' => undef, 'www/base_url' => undef },
		prog => 'test');
	($status, $got) = $page->('', "[% locate('y.html') %]");
	is($got, "y.html\n", 'both may be undefined, for relative paths')
		or diag "(exit $status)";
	($status, $got) = $page->('', "[% locate('/y.html') %]");
	like($got, qr/locate error - undefined base_url/, '... and then / fails');

	my $pdir = "permalink";
	foreach ([], ["html"], ["tem"]) {
		mkdir File::Spec->catdir($pdir, @$_)
		or die "mkdir ${pdir}/$_: $!";
	}
	spew("${pdir}/html/index.html", <<\PAGE);
[%# HAVE: ${a}/index.html :-%]
[%# NEED: ${A}/tem/permalink.html :-%]
[% INCLUDE "tem/permalink.html" %]
PAGE
	spew("$pdir/tem/permalink.html", <<\LINK);
[%# HAVE: ${A}/tem/permalink.html :-%]
[%# JUST-NEED: ${B}/MY/opt/www/site_url :-%]
[%# JUST-NEED: ${B}/MY/opt/www/base_url :-%]
<link rel="canonical" href="[% locate('//' _ path) %]">
LINK
	($status, $got) = run($pdir, {}, $script, 'init', '-q', '-P', 'web',
		'-Owww@', '-Owww.site_url=https://example.test', '-Owww.base_url=/~me/');
	die $got if $status;
	($status, $got) = run($pdir, {}, 'configure', '-q');
	die $got if $status;
	my $render = slurp("${pdir}/render");
	$render =~ s/^my \@opts = \((my \(\$site_url, \$base_url\) = qw\( .* \))\);$/my \@opts = (); $1;/m
		or die "Cannot clear the renderer's default options";
	spew("${pdir}/render", $render);
	($status, $got) = run($pdir, {}, 'render', '-B', '.',
		'html/index.html', 'out.html');
	like(eval { slurp("${pdir}/out.html") },
		qr{^<link rel="canonical" href="https://example\.test/~me/index\.html">$}m,
		'locate loads both URL options from an included template via JUST-NEED') or diag $got;

	# ... and from a template that an included template NEEDs
	spew("${pdir}/html/nest.html", <<\PAGE);
[%# HAVE: ${a}/nest.html :-%]
[%# NEED: ${A}/tem/outer.html :-%]
[% INCLUDE "tem/outer.html" %]
PAGE
	spew("${pdir}/tem/outer.html", <<\OUTER);
[%# HAVE: ${A}/tem/outer.html :-%]
[%# NEED: ${A}/tem/permalink.html :-%]
[% INCLUDE "tem/permalink.html" %]
OUTER
	($status, $got) = run($pdir, {}, 'render', '-B', '.',
		'html/nest.html', 'nest.out');
	like(eval { slurp("${pdir}/nest.out") },
		qr{^<link rel="canonical" href="https://example\.test/~me/nest\.html">$}m,
		'... and through a NEED of a NEED') or diag $got;

	# A JUST-NEED that only a WANT leads to is only wanted.
	spew("${pdir}/tem/absent.html", <<\ABSENT);
[%# HAVE: ${A}/tem/absent.html :-%]
[%# JUST-NEED: ${B}/MY/opt/www/absent :-%]
[% O.www.absent.defined ? 'had' : 'none' %]
ABSENT
	spew("${pdir}/html/maybe.html", <<\PAGE);
[%# HAVE: ${a}/maybe.html :-%]
[%# WANT: ${A}/tem/absent.html :-%]
[% INCLUDE "tem/absent.html" %]
PAGE
	($status, $got) = run($pdir, {}, 'render', '-B', '.',
		'html/maybe.html', 'maybe.out');
	is($status, 0, 'a JUST-NEED under a WANT is optional') or diag $got;
	(my $need = slurp("${pdir}/html/maybe.html")) =~ s/WANT:/NEED:/
		or die "Cannot turn the WANT into a NEED";
	spew("${pdir}/html/maybe.html", $need);
	($status, $got) = run($pdir, {}, 'render', '-B', '.',
		'html/maybe.html', 'maybe.out');
	isnt($status, 0, '... and under a NEED, it is not');
	like($got, qr/missing option `www\/absent'/, '... which it says');
}
