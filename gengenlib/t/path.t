#!perl
#
# t/path.t - path manip, enroot, uproot and decomp

use 5.006;
use strict;
use warnings;
use Test::More tests => 86;
use Cwd qw( getcwd );
use File::Spec ();
use FindBin;
use lib "$FindBin::Bin/lib";
use TestConsole;

use RdKw::WwW::GenGenLib qw( enroot uproot decomp );

is(enroot('site', ''), 'site/', 'affix trailing slash for empty file component');
is(enroot('site', '', ''), 'site/', 'affixation is idempotent');
is(enroot('site'), 'site/', 'affixation is unconditional');

is(enroot('site', '.'), 'site/.', '. is literal');
is(enroot('site', './'), 'site/./', './ is literal');
is(enroot('site/', '.'), 'site/.', 'one leading slash is okay');
is(enroot('site//', '.'), 'site//.', 'two leading slashes is not');
is(enroot('site', '/'), 'site//', 'literal concatenation');

is(uproot('site', 'site'), '');
is(uproot('site', 'site/'), '');
is(uproot('site', 'site/.'), '.');
is(uproot('site', 'site/./'), './');
is(uproot('site', 'site//'), '/');
is(uproot('site', 'site///'), '//');

is(uproot('site/', 'site'), '');
is(uproot('site/', 'site/'), '');
is(uproot('site/', 'site/.'), '.');
is(uproot('site/', 'site/./'), './');
is(uproot('site/', 'site//'), '/');
is(uproot('site/', 'site///'), '//');

is(uproot('site//', 'site'), undef);
is(uproot('site//', 'site/'), '');
is(uproot('site//', 'site//'), '');
is(uproot('site//', 'site///'), '/');

# Preserve identity
foreach my $ident ('', '.') {
	is(uproot($ident, 'index.html'), 'index.html');
	is(uproot($ident, '../secret'), '../secret');
	is(uproot($ident, '/etc/passwd'), undef, 'no way for identity to become absolute');
}

# The leading slash belongs to the root
is(uproot('/', '/etc'), 'etc');
is(uproot('/', '/'), '');
is(uproot('/', '//x'), '/x');
is(uproot('/', 'etc'), undef);
is(uproot('/', ''), undef);
is(uproot('/prefix', 'prefix'), undef);
is(uproot('prefix', '/prefix'), undef);
is(uproot('/prefix', '/prefix/x'), 'x');
is(uproot('a', 'a//x'), '/x');

is(enroot('', '/etc'), './/etc', "empty base is effectively a dot on absolute paths");
is(enroot('.', '/etc'), './/etc', "same");
is(enroot('', 'etc'), 'etc', "slash is omitted on relative paths");
is(enroot('.', 'etc'), 'etc', "same");
is(enroot('', ''), '', "idempotence");
is(enroot('.', ''), '', "idempotence with dot");
is(enroot('.', '.'), '.', "last dot remains dot?");

# Backslash is an ordinary character in the slash-only grammar.
is(enroot('site', 'a\b'), 'site/a\b', 'enroot preserves a literal backslash');
is(uproot('site', 'site/a\b'), 'a\b', 'uproot preserves a literal backslash');

# Native paths use File::Spec, but their relative parts use header separators.
my $cwd = getcwd();
my $root = File::Spec->catdir($cwd, 'root');
is(uproot('site', File::Spec->catfile('site', 'x', 'y'), { native => 1 }), 'x/y',
	'native uproot splits native directory separators');
is(uproot('site', 'site', { native => 1 }), '', 'native uproot identifies a root with itself');
is(uproot('site', File::Spec->catfile('site2', 'x'), { native => 1 }), undef,
	'native uproot rejects a sibling directory');
is(uproot('site', File::Spec->catfile('site', '..', 'secret'), { native => 1 }), undef,
	'native uproot rejects traversal');
is(uproot('.', File::Spec->catfile('..', 'x'), { native => 1 }), undef,
	'native uproot rejects a climb out of the identity root');
is(uproot('site', File::Spec->catfile('..', 'x'), { native => 1 }), undef,
	'... and out of any root');
is(uproot('.', 'x', { native => 1 }), 'x', 'native uproot accepts the identity root');
is(uproot('', 'x', { native => 1 }), 'x', 'native uproot accepts the empty identity root');
is(uproot($root, File::Spec->catfile($root, 'x', 'y'), { native => 1 }), 'x/y',
	'native uproot handles absolute paths');
is(uproot($root, File::Spec->catfile($cwd, 'secret'), { native => 1 }), undef,
	'native uproot rejects an absolute path outside the root');
is(uproot('site', File::Spec->rel2abs(File::Spec->catfile('site', 'x', 'y')), { native => 1 }),
	'x/y', 'native uproot reconciles relative and absolute spellings');
is(uproot($root, $root, { native => 1 }), '', 'native uproot identifies an absolute root with itself');
is(uproot('C:base', 'C:base/x', { native => 1 }), $^O eq 'MSWin32' ? undef : 'x',
	'native uproot treats drive-relative names according to the host');

# An undef path stays undef under any root, without a warning.  In
# particular it is not '', which means that the path is the root.
{
	my @warnings;
	local $SIG{__WARN__} = sub { push @warnings, @_; };
	foreach my $base ('', '.', '/', 'site') {
		is(uproot($base, undef), undef, "uproot('$base', undef) is undef");
		is(uproot($base, undef, { native => 1 }), undef, "native uproot('$base', undef) is undef");
	}
	is(join('', @warnings), '', 'uproot of an undef path does not warn');
}

# No match is one undef in list context too.  With an empty list, the
# arguments after a call such as f(uproot(...), prog => 'x') would shift.
is_deeply([ uproot('www', 'etc/rc') ], [ undef ], 'uproot in list context: another root');
is_deeply([ uproot('.', '/etc/rc') ], [ undef ], '... an absolute path under the identity root');
is_deeply([ uproot('/', 'etc/rc') ], [ undef ], '... a relative path under /');
is_deeply([ uproot('www', 'etc/rc', { native => 1 }) ], [ undef ], '... another root, native');

# decomp: the longest of the prefixes, with the rest as uproot gives it
{
	my %D = (a => 'site', B => 'B', b => 'public', c => 'temp');
	my @prefix = qw( ${a} ${B}/${b} ${B}/${c} );
	is_deeply([ decomp(\%D, File::Spec->catfile('B', 'public', 'x', 'y'), @prefix) ],
		[ '${B}/${b}', 'x/y' ], 'decomp: the prefix, as given, and the rest');
	is_deeply([ decomp(\%D, 'site', @prefix) ], [ '${a}', '' ],
		'decomp: the rest is empty if the path is the prefix');
	is_deeply([ decomp(\%D, 'site/x', '${a}/') ], [ '${a}', 'x' ],
		'decomp: trailing slashes are not part of the prefix');
	is_deeply([ decomp(\%D, 'site/a$b', @prefix) ], [ '${a}', 'a$b' ],
		'decomp: nothing is escaped');
	is_deeply([ decomp(\%D, 'elsewhere/a$b', @prefix) ], [ '', 'elsewhere/a$b' ],
		'decomp: no prefix leads there, and the path is as given');
	is_deeply([ decomp(\%D, 'B/x', qw( ${B} ${B}/${b} )) ], [ '${B}', 'x' ],
		'decomp: a path under one prefix only');
	is_deeply([ decomp(\%D, 'B/public/x', qw( ${B} ${B}/${b} )) ], [ '${B}/${b}', 'x' ],
		'decomp: the longest expansion wins');
	is_deeply([ decomp({ %D, c => 'public' }, 'B/public/x', qw( ${B}/${c} ${B}/${b} )) ],
		[ '${B}/${c}', 'x' ], 'decomp: on a tie, the first prefix wins');
	is_deeply([ decomp({ %D, B => '.' }, 'x', qw( ${B} ${a} )) ], [ '${B}', 'x' ],
		'decomp: a prefix that expands to . leads anywhere relative');
	is_deeply([ decomp(\%D, 'site/x', qw( ${nope} ${a} )) ], [ '${a}', 'x' ],
		'decomp: a prefix that does not expand leads nowhere');
	is(eval { decomp(\%D, 'site/x', qw( ${nope} ${a} ), { strict => 1 }); 1; }, undef,
		'decomp: with strict, a prefix that does not expand is an error');
	like($@, qr/bad substitution: \$\{nope\}/, '... which names the variable');
}
