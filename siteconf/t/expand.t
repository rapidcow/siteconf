#!perl
#
# t/expand.t - siteconf -e: the value of an expression

use utf8;
use strict;
use warnings;
use Test::More;
use FindBin;
use lib "$FindBin::Bin/lib";
use E2E qw( capture );
use TestPaths qw( script_path perl5lib );

use Config;
use Encode ();
use File::Path qw( make_path );
use File::Temp qw( tempdir );
use RdKw::WwW::GenGenLib qw( write_make );
use RdKw::WwW::SiteConf::Makefile ();

my $script = script_path();
$ENV{PERL5LIB} = perl5lib();
plan tests => 35 + 7 + 6 + 1;

my $dir = tempdir(CLEANUP => 1);
make_path("$dir/MY", "$dir/none");
write_make("$dir/MY/config.mk", { A => '.', B => '.', a => 'html', b => 'site',
	k => 'from D', nul => undef, 'bin/python' => 'py3', uni => 'é' }, prog => 'test');
write_make("$dir/MY/option.mk", { 'www/title' => 'T', k => 'from O', e => '' },
	prog => 'test');

# expand returns stdout, as bytes; stderr; and whether it went well.
sub expand
{
	my $err;
	my $out = capture({ dir => $dir, stderr => \$err },
		$^X, $script, '-C', 'stdout:UTF-8', @_);
	($out, $err, $? == 0);
}

my ($out, $err, $ok) = expand('-e', '${a}');
is($ok ? $out : $err, "html\n", '-e: the value, and a newline');
is($err, '', '... and no other diagnostics');

($out, $err, $ok) = expand('-e', '${a}', '-e', '${x:Dy}', '-e', '${x:U}',
	'-e', '-${x:Dy}', '-e', '${nul:Ufb}', '-e', '${bin.python}');
is($ok ? $out : $err, "html\n\n-\nfb\npy3\n",
	'undefined prints nothing, and empty a newline');

($out, $err, $ok) = expand('-e', '${.SHELL}', '-e', '${^X:T}', '-e', '$$${U+41}${"b"}');
is($ok ? $out : $err, "$Config{sh}\n" . (File::Spec->splitpath(
	RdKw::WwW::SiteConf::Makefile::_exe_path($^X)))[2] . "\n\$Ab\n",
	'${.SHELL}, ${^X}, $$, ${U+...} and ${"..."}');
{
	my $exe = $^O ne 'VMS' ? $Config{_exe} : '';
	my $perl = $^X . (length $exe && $^X !~ /\Q$exe\E\z/i ? $exe : '');
	my $perlpath = $Config{perlpath} . (length $exe && $Config{perlpath} !~ /\Q$exe\E\z/i ? $exe : '');
	($out, $err, $ok) = expand('-Suse=', '-e', '${^X}', '-e', '${.PERL}', '-e', '${.PERLPATH}');
	# They have `/' between directories, as make reads them.
	($perl, $perlpath) = map { RdKw::WwW::SiteConf::Builder::slash_path($_) } $perl, $perlpath;
	is($ok ? $out : $err, "$perl\n$perl\n$perlpath\n",
		'${^X}, ${.PERL} and ${.PERLPATH} with -Suse=');
}

($out, $err, $ok) = expand('-e', '${uni}');
is($ok ? $out : $err, Encode::encode('UTF-8', "é\n"), 'the stdout encoding');
($out, $err, $ok) = expand('-C', 'stdout:ascii', '-e', '${uni}');
is($out, '', 'a value the stdout encoding cannot represent prints nothing');
like($err, qr/-e .\$\{uni\}.: the value should be representable in .*stdout/,
	'... and is an error');

# -Suse
($out, $err, $ok) = expand('-Suse=O', '-e', '${O.www.title}', '-e', '${O.e}',
	'-e', '${a:Ux}');
is($ok ? $out : $err, "T\n\nx\n", '-Suse=O: the options under O., and no D');
($out, $err, $ok) = expand('-Suse=D=,O', '-e', '${b}/${O.www.title}');
is($ok ? $out : $err, "site/T\n", '-Suse=D=,O: both');
($out, $err, $ok) = expand('-Suse=D,O=', '-e', '${D.b}/${www.title}');
is($ok ? $out : $err, "site/T\n", '-Suse=D,O=: the other way');
($out, $err, $ok) = expand('-Suse=D=,O=', '-e', '${k}');
is($ok ? $out : $err, "from O\n", 'a name in two maps: the later wins');
($out, $err, $ok) = expand('-Suse=O=,D=', '-e', '${k}');
is($ok ? $out : $err, "from D\n", '... whichever it is');
($out, $err, $ok) = expand('-Suse=O', '-Suse', '-e', '${a}');
is($ok ? $out : $err, "html\n", '-Suse alone is the default again: the last -S wins');
($out, $err, $ok) = expand('-Suse=D={a,www.title},O={www.title,nope}', '-e', '${a}',
	'-e', '${b:Unone}', '-e', '${www/title}', '-e', '${nope:Unone}');
is($ok ? $out : $err, "html\nnone\nT\nnone\n",
	'D={a,...}: those names alone, with . as /, and the last wins');
($out, $err, $ok) = expand('-Suse=D=my.conf{a},O=o', '-e', '${my.conf.a}/${o.www.title}');
is($ok ? $out : $err, "html/T\n", 'a prefix, dotted, and with {...}');
($out, $err, $ok) = expand('-Suse=D{a},D=D', '-e', '${D.a}', '-e', '${D.b}');
is($ok ? $out : $err, "html\nsite\n", 'D{a} and D=D: under D.');
($out, $err, $ok) = expand('-B', 'none', '-Suse=D{},O={}', '-e', '${a:Unone}');
is($ok ? $out : $err, "none\n", '{}: no names, and nothing read');
($out, $err, $ok) = expand('-Suse=', '-e', '${a:Unone}', '-e', '${.SHELL}');
is($ok ? $out : $err, "none\n$Config{sh}\n", '-Suse=: nothing, but what is always there');
($out, $err, $ok) = expand('-B', 'none', '-Suse=', '-e', '${^X:T}');
is($ok, 1, '-Suse= reads nothing, so it needs no configuration') or diag $err;
($out, $err, $ok) = expand('-B', 'none', '-e', '${a}');
is($ok, '', 'the default reads MY/config.mk');
like($err, qr/You have not configured/, '... which must be there');
($out, $err, $ok) = expand('-B', '.', '-e', '${a}');
is($ok ? $out : $err, "html\n", '-B');

# Errors print nothing.
($out, $err, $ok) = expand('-e', '${a}', '-e', '${nope}');
is($out, '', 'an error prints nothing');
like($err, qr/\AE: -e .\$\{nope\}.: undefined variable: \$\{nope\}$/m,
	'... and says where it is');
($out, $err, $ok) = expand('-e', '${nul}');
like($err, qr/undefined variable: \$\{nul\}/, 'an undefined value is an error alone');
($out, $err, $ok) = expand('-e', '${nope:T}');
like($err, qr/undefined variable: \$\{nope\}/, '... and with :T');
# An undefined variable is status 1, and -q leaves out its message;
# any other error is still reported, with a status above 1.
($out, $err) = expand('-e', '${a}', '-e', '${nope}');
is($? >> 8, 1, 'an undefined variable: status 1');
($out, $err) = expand('-q', '-e', '${a}', '-e', '${nope}');
is($? >> 8, 1, '-q: status 1 too');
is($out . $err, '', '... and nothing on stdout or stderr');
($out, $err) = expand('-q', '-e', '${nope:U${nope2}}');
is($? >> 8, 1, '... and in a nested expansion');
($out, $err) = expand('-q', '-e', '${nul:T}');
is($? >> 8, 1, '... and in a modifier');
($out, $err) = expand('-q', '-e', '${a');
cmp_ok($? >> 8, '>', 1, '-q: another error is status above 1');
like($err, qr/unterminated/, '... and is reported');
($out, $err, $ok) = expand('-e', '${a:Q}');
like($err, qr/:Q \(shell quote\) is not valid in an expression/, ':Q is an error');
($out, $err, $ok) = expand('-e', '${a');
like($err, qr/unterminated/, 'an unterminated expression is an error');
($out, $err, $ok) = expand('-Suse=D=,X', '-e', 'x');
is($ok, '', '-Suse with an unknown map is an error');
like($err, qr/-Suse="D=,X": .X. should be D or O, then =prefix/, '... which names it');
($out, $err, $ok) = expand('-Suse=D,', '-e', 'x');
like($err, qr/.. should be D or O, then =prefix/, '... and an empty one');
($out, $err, $ok) = expand('-Suse=D={a, b}', '-e', 'x');
like($err, qr/-Suse="D=\{a, b\}": . b. should be a name/, 'a space is not a name');
($out, $err, $ok) = expand('-Suse=D=a=b', '-e', 'x');
like($err, qr/.D=a=b. should be D or O, then =prefix/, 'nor is a prefix with =');

# Options of other modes
foreach my $c (
	[ [ '-Sclean' ], qr/option -Sclean is not permitted in mode -e/ ],
	[ [ '-t', 'all' ], qr/option -t is not permitted in mode -e/ ],
	[ [ '-Dx=1' ], qr/option -D is not permitted in mode -e/ ],
	[ [ '-F', 'MANIFEST' ], qr/option -F is not permitted in mode -e/ ],
	[ [ '-S=x' ], qr/-S: empty name/ ],
	[ [ '-Suse.x=1' ], qr/-S: `use\/x' conflicts with defined name `use'/ ],
) {
	my ($arg, $re) = @$c;
	($out, $err, $ok) = expand(@$arg, '-e', 'x');
	like($err, $re, "-e @$arg is an error");
}
($out, $err, $ok) = expand('-e', 'x', 'extra');
like($err, qr/too many arguments/, 'an argument that is not -e is an error');
($out, $err, $ok) = expand('-e', 'plain text');
is($ok ? $out : $err, "plain text\n", 'text without an expression is itself');
