#!perl
#
# t/relapath.t - relapath, and relative locate

use 5.006;
use strict;
use warnings;
use Test::More tests => 107;

use RdKw::WwW::GenLib qw( locate relapath joinpath );

# From cooper-www, gen/t/02-url.t
# relapath
is (relapath('snake.html', 'index.html'), 'snake.html',
	'index.html => snake');
is (relapath('snake.html', ''), 'snake.html',
	'(root) => snake');
is (relapath('snake.html', 'art/index.html'), '../snake.html',
	'art/index.html => snake');
# Example by code
is (relapath('foo/path/', 'foo/base'), 'path/',
	'foo/base as a file');
is (relapath('foo/path', 'foo/base/'), '../path',
	'foo/base as a directory');

# Exact match: $path and $base run out together, so nothing
# should be swallowed by the strict-prefix correction below.
is (relapath('a/b/c', 'a/b/c'), '',
	'exact match is empty');

# Empty is the document itself; the directory it is in is `.'.
is (relapath('a/index.html', 'a/index.html'), '', 'same file is empty');
is (relapath('a/', 'a/'), '', 'same directory is empty');
is (relapath('a/', 'a/index.html'), '.', 'directory of base is dot');
is (relapath('', 'index.html'), '.', 'root from a file in root');
# An escaped slash is part of one segment name.
is (relapath('a%2Fb/', 'a%2Fb/c'), '.', 'escaped slash: directory of base is dot');
is (relapath('a%2Fb/c', 'a%2Fb/c'), '', 'escaped slash: same file is empty');
is (relapath('a%2fb/', 'a%2Fb/c'), '.', 'escape case does not matter');
is (relapath('a%2Fb/', 'a/b/c'), '../../a%2Fb/', 'escaped slash is not a separator');
# Escaped UTF-8 (r\x{e9}sum\x{e9}.html) compares by its octets.
is (relapath('a/r%C3%A9sum%C3%A9.html', 'a/r%c3%a9sum%c3%a9.html'), '',
	'UTF-8 escape case does not matter');
is (relapath("a/r\xC3\xA9sum\xC3\xA9.html", 'a/r%C3%A9sum%C3%A9.html'), '',
	'UTF-8 octets and their escapes are the same');
is (relapath('r%C3%A9sum%C3%A9/', 'r%c3%a9sum%c3%a9/index.html'), '.',
	'UTF-8 directory of base is dot');
is (relapath('r%C3%A9sum%C3%A9.html', 'doc/index.html'), '../r%C3%A9sum%C3%A9.html',
	'UTF-8 escapes are kept as written');
is (relapath('%E4%B8%AD/a.html', '%e4%b8%ad/b/c.html'), '../a.html',
	'CJK escapes compare by octets');
is (relapath('r%E9sum%E9.html', 'r%C3%A9sum%C3%A9.html'), 'r%E9sum%E9.html',
	'Latin-1 escapes are other octets');
is (joinpath('a/b/c', relapath('a/b/', 'a/b/c')), 'a/b/',
	'joinpath reverses relapath');

# Regression tests contributed by Anthropic Claude.
# $path is a strict prefix of $base's directory chain (i.e. we
# are linking to an ancestor of the current directory).  This
# used to lose $path's own trailing component, since the
# comparison loop ran off the end of @path -- without a
# genuine mismatch -- while @base still had more left, and
# that overrun got miscounted as a shared component.
is (relapath('a/b', 'a/b/c/d'), '../../b',
	'path is an ancestor of base (shallow)');
is (relapath('a', 'a/b/c'), '../../a',
	'path is an ancestor of base (root)');

# $base is a strict prefix of $path's directory chain (the
# mirror image: $base's own dropped filename got miscounted as
# matching a real directory in $path).
is (relapath('a/b/c/d', 'a/b'), 'b/c/d',
	'base is an ancestor of path');

# Directory-like results: `..' is already a directory, so the first
# trailing slash after it is omitted.  Every further slash is kept
# verbatim (as is every slash after a name), and a `.' is just a name.
my $deep = 'trivnote/libexpr/index.html';
is (relapath('trivnote', $deep), '../../trivnote', 'file namespace');
is (relapath('trivnote/', $deep), '..', 'dir: one slash omitted');
is (relapath('trivnote//', $deep), '../', 'dir: second slash kept');
is (relapath('trivnote///', $deep), '..//', 'dir: third slash kept');
is (relapath('', $deep), '../..', 'root, empty');
is (relapath('.', $deep), '../../.', 'dot is a name');
is (relapath('./', $deep), '../.././', 'dot slash');
is (relapath('.//', $deep), '../.././/', 'dot double slash');
is (relapath('./.', $deep), '../.././.', 'dots are names');
is (relapath('./trivnote/', $deep), '../.././trivnote/', 'dot is not redundant');
is (relapath('a/./b', 'x/y/z'), '../../a/./b', 'inner dots are kept');
is (relapath('.x', $deep), '../../.x', 'a dotfile is not a dot');
is (relapath('archive/', $deep), '../../archive/', 'sibling dir keeps slash');
is (relapath('archive//', $deep), '../../archive//', 'extra slash after a name');
is (relapath('archive///', $deep), '../../archive///', 'many slashes after a name');
is (relapath('a//b/', $deep), '../../a//b/', 'inner empty segment is kept');

# Empty segments in the directory of base: the result has a dot in
# front, since one that begins with a slash is from the root of the host.
foreach my $case (
	# [path, base, result]
	['a//', 'a/b', './'],
	['a///', 'a/b', './/'],
	['a//x', 'a/b', './/x'],
	['a//x/', 'a/b', './/x/'],
	['a//', 'a/', './'],
	['/', 'index.html', './'],
) {
	my ($path, $base, $want) = @$case;
	is (relapath($path, $base), $want, "relapath('$path', '$base') has a dot in front");
	is (joinpath($base, $want), $path, '... and joinpath reverses it');
}

# For a fixed BASE, relapath(., BASE) is the right inverse of
# joinpath(BASE, .):
#
#     joinpath(BASE, relapath(PATH, BASE)) eq PATH
#
# The identity holds for any normalized PATH (no literal `.' or `..'
# segments) of plain names, empty segments (slashes) and %2E (which is
# literal and not path traversal).  It breaks down in two places, both
# pinned here so that it does not change by accident.
#
# (1) A literal `.' or `..' segment in PATH or BASE.  relapath takes
# it for a name, as tested above, but joinpath resolves it:
#
#     relapath('.', 'a')    -> '.'     joinpath('a', '.')   -> ''
#     relapath('./', '')    -> './'    joinpath('', './')   -> '/'
#     relapath('/.', '/')   -> '.'     joinpath('/', '.')   -> '/'
#
# PATH and BASE are meant to be normalized, so this is not a bug.
is (relapath('.', 'a'), '.', 'dot in path: relapath');
is (joinpath('a', '.'), '', 'dot in path: joinpath resolves it');
is (relapath('./', ''), './', 'dot slash in path: relapath');
is (joinpath('', './'), '/', 'dot slash in path: joinpath adds a slash');
is (relapath('/.', '/'), '.', 'leading slash dot: relapath');
is (joinpath('/', '.'), '/', 'leading slash dot: joinpath resolves it');

# (2) Segments are compared unescaped, so two percent-encoded forms of the
# same name are one segment: the representation of the common part (and of an
# empty result) is BASE's, not PATH's.
#
#     relapath('%61', 'a')  -> ''      joinpath('a', '')    -> 'a'
#
# (This includes %2E against a literal `.' in BASE: the two compare
# equal, though joinpath itself never resolves %2E as a dot.)
is (relapath('%61', 'a'), '', 'same name, different percent encoding: empty');
is (joinpath('a', ''), 'a', 'same name, different percent encoding: base\'s');
is (relapath('%62/b/%2E/%61', 'b/%62/a'), '%2E/%61',
	'common part is compared unescaped');
is (joinpath('b/%62/a', '%2E/%61'), 'b/%62/%2E/%61',
	'common part comes back as base wrote it');

# --- locate
{
	my %O = ( base_url => '/', site_url => 'https://example.test' );
	my $L = 'a/b.html';
	is(locate($O{site_url}, $O{base_url}, $L, 'c.html'), '../c.html', 'locate, relative');
	is(locate($O{site_url}, $O{base_url}, $L, '/c.html'), '/c.html', 'locate, host-relative');
	is(locate($O{site_url}, $O{base_url}, $L, '//c.html'), 'https://example.test/c.html', 'locate, absolute');
	is(locate($O{site_url}, $O{base_url}, $L, 'c/'), '../c/', 'nothing is done to the spec');
	is(locate($O{site_url}, $O{base_url}, $L, './c.html'), 'c.html', 'manual "./" relative path');
	is(locate($O{site_url}, $O{base_url}, $L, './%2E/c.html'), '%2E/c.html', 'a literal dot is percent-encoded as %2E');
	is(locate($O{site_url}, $O{base_url}, $L, '../c.html'), '../c.html', 'manual "../" relative path');
	is(locate($O{site_url}, $O{base_url}, $L, '.'), '.', '"." is the directory of the page');
	is(locate($O{site_url}, $O{base_url}, $L, './.'), '.', '... and so is "./."');
	is(locate($O{site_url}, $O{base_url}, $L, './'), './', '"./" keeps its slash');
	is(locate($O{site_url}, $O{base_url}, $L, '././'), './', '... and so does "././"');
	is(locate($O{site_url}, $O{base_url}, $L, './/x'), './/x', '... and ".//x", both slashes');
	is(locate($O{site_url}, $O{base_url}, 'index.html', '../'), './', '"../" stops at the root, and keeps its slash');
	is(locate($O{site_url}, $O{base_url}, $L, './b.html'), '', '... and "./" to the page itself is empty');
	is(locate($O{site_url}, $O{base_url}, $L, '../a/c.html'), 'c.html', '... and "../" back into its directory is short');
	is(locate('', '/', $L, '//c.html'), '/c.html', 'locate: empty site_url');
	is(locate(undef, '/', $L, '/c.html'), '/c.html', 'locate: /c.html needs no site_url');
	is(eval { locate(undef, '/', $L, '//c.html') }, undef, 'locate: //c.html needs a site_url');
	is($@, "undefined site_url\n", '... and says so');
	is(eval { locate('', undef, $L, '//c.html') }, undef, 'locate: //c.html needs a base_url');
	is($@, "undefined base_url\n", '... and says so');
	is(eval { locate(undef, undef, $L, '/c.html') }, undef, 'locate: /c.html needs a base_url');
	is($@, "undefined base_url\n", '... and says so');
	is(locate(undef, undef, $L, 'c.html'), '../c.html', 'locate: c.html needs neither');

	# An undef base is an error where the result depends on it.  It is
	# not the empty base, which is the root of the site.
	my @warnings;
	local $SIG{__WARN__} = sub { push @warnings, @_; };
	foreach my $spec ('c.html', '', '.', './c.html', '../c.html', '/./c.html', '//../c.html') {
		is(eval { locate($O{site_url}, $O{base_url}, undef, $spec) }, undef, "locate: `$spec' needs a base");
		is($@, "undefined base\n", '... and dies with the reason');
	}
	is(locate($O{site_url}, $O{base_url}, undef, '/c.html'), '/c.html', 'locate: /c.html needs no base');
	is(locate($O{site_url}, $O{base_url}, undef, '//c.html'), 'https://example.test/c.html', '... nor does //c.html');
	is(locate($O{site_url}, $O{base_url}, undef, '/a/', './c.html'), '/a/c.html',
		'... nor a ./c.html that follows /a/');
	is(locate($O{site_url}, $O{base_url}, '', 'c.html'), 'c.html', 'locate: the empty base is the root');
	is(eval { locate(undef, $O{base_url}, undef, '//./c.html') }, undef, 'locate: //./c.html needs a site_url and a base');
	is($@, "undefined site_url\n", '... and reports site_url first');
	is(join('', @warnings), '', 'locate with an undef base does not warn');
}
