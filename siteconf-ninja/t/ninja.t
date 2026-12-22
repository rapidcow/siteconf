#!perl
#
# t/ninja.t - Makefile.in recipes in ninja syntax

use strict;
use warnings;
use Test::More tests => 32;
# Pin LANGUAGE to C so gettext does not translate the messages matched below.
BEGIN { $ENV{LANGUAGE} = 'C'; }
use RdKw::WwW::SiteConf::Builder ();
use RdKw::WwW::SiteConf::Builder::Ninja;

# cmd renders logical lines.  Each is a list of runs, and a string in it
# is a text run.
sub cmd
{
	my @line = map { [ map { ref $_ ? $_ : [ text => $_, 'x' ] } @$_ ] } @_;
	RdKw::WwW::SiteConf::Builder::Ninja::_command('true',
		RdKw::WwW::SiteConf::Builder::recipe_to_shell(\@line));
}

is(cmd(['cp a b']), '( cp a b )', 'one line');
is(cmd(['cd x'], ['ls']), '( cd x ) && ( ls )',
	'lines are commands of their own: cd does not carry over');
is(cmd(['@echo hi']), '( echo hi )', '@ is dropped');
is(cmd(['-rm x'], ['true']), '( ( rm x ) || true ) && ( true )',
	'- ignores failure, and only of that line');
is(cmd(['@- +rm x']), '( ( rm x ) || true )', 'any run of @, - and +');
is(cmd([ [ text => '@', 'NOECHO' ], [ text => '-rm x', 'x' ] ]), '( ( rm x ) || true )',
	'... also from a variable, as ${NOECHO} would be');
is(cmd([ [ word => '-n', 'x' ], ' x' ]), '( -n x )', '... but never from a :Q word');
is(cmd([ "sed 's:a:b:'", [ fold => " \\\n", 'x' ], "\ta > b" ]), "( sed 's:a:b:' \ta > b )",
	'a fold joins lines, and keeps its blanks');
is(cmd(["sed 's:\$\$:x:' a"]), q{( sed 's:$$:x:' a )}, '$$ is $ for the shell, and $$ for ninja');
is(cmd([ 'echo ', [ word => 'a$b', 'x' ] ]), q{( echo 'a$$b' )}, '... and so is the $ of a word');
is(cmd(), '', 'nothing');
is(cmd([''], ['  ']), '', 'blank lines');

my $plan = {
	prog => 'test', D => { e => '.ok' },
	goals => [ { name => 'all', files => ['x'] } ],
	order => ['x'], dirs => [],
	node => { x => { bpath => 'site/x', recipe => [], deps => ['in/x'] } },
};
ok(!eval { RdKw::WwW::SiteConf::Builder::Ninja->_text($plan); 1; }, 'no recipe, no build');
like($@, qr/\bx: empty recipe/, '... reports the error');
$plan->{node}->{x}->{recipe} = [ [ [ word => "a\nb", 'x' ] ] ];
ok(!eval { RdKw::WwW::SiteConf::Builder::Ninja->_text($plan); 1; }, 'a line feed from an expansion');
like($@, qr/\bx: vertical space in recipe/, '... is vertical space in the recipe');

$plan->{node}->{x}->{recipe} = [ [ [ text => '# ', 'x' ], [ text => "a\nb", 'x' ] ] ];
ok(!eval { RdKw::WwW::SiteConf::Builder::Ninja->_text($plan); 1; }, '... also in a comment, as a command may follow it');
like($@, qr/\bx: vertical space in recipe/, '... with the same error');

$plan->{node}->{x}->{recipe} = [ map { [ [ text => $_, 'x' ] ] }
	'@# first', 'cp in/x site/x', "-\t# second", 'touch site/x' ];
like(RdKw::WwW::SiteConf::Builder::Ninja->_text($plan),
	qr/^  command = \( cp in\/x site\/x \) && \( touch site\/x \)$/m, 'a line with only a comment is dropped');
$plan->{node}->{x}->{recipe} = [ [ [ text => '# nothing to do', 'x' ] ] ];
like(RdKw::WwW::SiteConf::Builder::Ninja->_text($plan),
	qr/^  command = \( : \)$/m, '... and a recipe with only comments runs :');
{
	local $plan->{opt} = { 'cmd.noop' => 'echo $HOME', 'cmd.true' => ' echo $? ' };
	like(RdKw::WwW::SiteConf::Builder::Ninja->_text($plan),
		qr/^  command = \( echo \$\$HOME \)$/m, '-Scmd.noop: a $ is the shell\'s');
	$plan->{node}->{x}->{recipe} = [ [ [ text => '-rm $$x', 'x' ] ] ];
	like(RdKw::WwW::SiteConf::Builder::Ninja->_text($plan),
		qr/^  command = \( \( rm \$\$x \) \|\| echo \$\$\? \)$/m, '-Scmd.true: likewise');
}
is_deeply([ sort(RdKw::WwW::SiteConf::Builder::Ninja->options) ],
	[ qw( cmd.mkdir cmd.mkdir_p cmd.noop cmd.true mkpath ) ], 'options');

$plan->{node}->{x}->{recipe} = [ [ [ text => 'cp in/x site/x', 'x' ] ] ];
$plan->{node}->{x}->{deps} = [ 'in/x', 'a b', 'site/.ok' ];
$plan->{dirs} = [ { dir => 'site', marker => 'site/.ok', deps => [] } ];
my $text = RdKw::WwW::SiteConf::Builder::Ninja->_text($plan);
like($text, qr/^build site\/x: rule1 in\/x \| a\$ b \|\| site\/\.ok$/m,
	'input, implicit (escaped), order-only');
like($text, qr/^default all$/m, 'default goal');
like($text, qr/^build all: phony site\/x$/m, 'goal');

$plan->{node}->{x}->{nosrc} = 1;
$plan->{node}->{x}->{deps} = [ 'a b', 'site/.ok' ];
$text = RdKw::WwW::SiteConf::Builder::Ninja->_text($plan);
like($text, qr/^build site\/x: rule1 \| a\$ b \|\| site\/\.ok$/m,
	'no source, no input: the first dependency is not one');

# --- -Smkpath, -Scmd.mkdir, -Scmd.mkdir_p
$text = RdKw::WwW::SiteConf::Builder::Ninja->_text($plan);
like($text, qr/^  command = \[ -d \$dir \] \|\| mkdir -- \$dir && > \$out$/m, 'a marker: mkdir --');
$plan->{opt} = { 'cmd.mkdir' => q( sh -c 'mkdir -- "$1"' sh ) };
like(RdKw::WwW::SiteConf::Builder::Ninja->_text($plan),
	qr/^  command = \[ -d \$dir \] \|\| sh -c 'mkdir -- "\$\$1"' sh \$dir && > \$out$/m, '-Scmd.mkdir: a $ is the shell\'s');
$plan->{opt} = { mkpath => 1 };
$text = RdKw::WwW::SiteConf::Builder::Ninja->_text($plan);
unlike($text, qr/mkdir_marker|\.ok/, '-Smkpath=1: no markers');
like($text, qr/^  command = mkdir -p -- site && \( cp in\/x site\/x \)$/m, '... and the command makes its directory');
$plan->{opt} = { mkpath => 1, 'cmd.mkdir_p' => '@mkdir -p $v' };
like(RdKw::WwW::SiteConf::Builder::Ninja->_text($plan), qr/^  command = \@mkdir -p \$\$v site && /m,
	'-Scmd.mkdir_p: as it is (ninja has no prefix to read)');
