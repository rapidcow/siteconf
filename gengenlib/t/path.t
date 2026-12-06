#!perl
#
# t/path.t - path manip, enroot and uproot

use 5.006;
use strict;
use warnings;
use Test::More tests => 59;
use Cwd qw( getcwd );
use File::Spec ();
use FindBin;
use lib "$FindBin::Bin/lib";
use TestConsole;

use RdKw::WwW::GenGenLib qw( enroot uproot uproot_native );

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
is(uproot_native('site', File::Spec->catfile('site', 'x', 'y')), 'x/y',
	'uproot_native splits native directory separators');
is(uproot_native('site', 'site'), '', 'uproot_native identifies a root with itself');
is(uproot_native('site', File::Spec->catfile('site2', 'x')), undef,
	'uproot_native rejects a sibling directory');
is(uproot_native('site', File::Spec->catfile('site', '..', 'secret')), undef,
	'uproot_native rejects traversal');
is(uproot_native('.', 'x'), 'x', 'uproot_native accepts the identity root');
is(uproot_native('', 'x'), 'x', 'uproot_native accepts the empty identity root');
is(uproot_native($root, File::Spec->catfile($root, 'x', 'y')), 'x/y',
	'uproot_native handles absolute paths');
is(uproot_native($root, File::Spec->catfile($cwd, 'secret')), undef,
	'uproot_native rejects an absolute path outside the root');
is(uproot_native('site', File::Spec->rel2abs(File::Spec->catfile('site', 'x', 'y'))),
	'x/y', 'uproot_native reconciles relative and absolute spellings');
is(uproot_native($root, $root), '', 'uproot_native identifies an absolute root with itself');
is(uproot_native('C:base', 'C:base/x'), $^O eq 'MSWin32' ? undef : 'x',
	'uproot_native treats drive-relative names according to the host');
