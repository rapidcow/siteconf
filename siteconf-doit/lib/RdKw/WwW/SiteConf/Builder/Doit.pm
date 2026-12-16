package RdKw::WwW::SiteConf::Builder::Doit;

use 5.008;
use strict;
use warnings;

use version 0.9913;
our $VERSION = '0.03_00';
$VERSION = version->parse( $VERSION );

=head1 NAME

WwW::SiteConf::Builder::Doit - Python 3 doit backend for siteconf

=head1 DESCRIPTION

C<siteconf -g -G doit> writes F<dodo.py> in the build directory. Run C<doit>
there to build the first selected goal, or C<doit run goal> for a specific
goal. For names containing C<*> or C<=>, use the C<goal:> prefix and
percent-encode those characters as C<%2a> and C<%3d>. The command printed by
siteconf uses this representation. C<doit clean> removes the default goal's
products. Use C<-o name.py> to choose another module and C<doit -f name.py>
to load it.

The module is ASCII. Python string literals escape non-ASCII characters
with Unicode escapes. When backend options are supplied, the module ends
with an C<options> string containing their normalized C<-S> arguments.
Python uses its filesystem encoding for file names
and for the arguments to the shell. By default each recipe line runs in a fresh shell.

=head1 METHODS

=over

=item B<options>

By default recipes use C<sh -c> with textual shell quoting.
C<-Ssh> names that shell: by default C<$Config{sh}>, or F</bin/sh> if
that is empty, and C<sh> on MSWin32 (see
L<RdKw::WwW::SiteConf::Builder/default_sh>).  It is split into words at
blanks, so C<-Ssh='/usr/bin/env sh'> is the program F</usr/bin/env>
with the argument C<sh>.
C<-Smode=cmdline> passes each C<:Q> expansion as a shell argument.
Use C<:Q> at an unquoted shell word position in this mode. A simple command uses
positional parameters directly. For any command outside the exec parser's
literal-word syntax, the shell first saves the arguments in C<arg1>,
C<arg2>, etc., then shifts them away. The recipe can use C<set --> freely.
C<-Sarg_prefix=name> changes the variable prefix. Omitting the option or passing bare
C<-Sarg_prefix> selects C<arg>. Explicit C<-Sarg_prefix=> disables saving
and shifting, so each expansion uses its positional parameter directly.
Choose a nonempty prefix the recipe does not use.

C<-Smode=exec> runs a simple external command directly. Commands outside
the supported literal-word syntax run through the default shell form.

In all modes, a leading C<cd [-L|-P] [--] dir &&> with a literal directory
sets the working directory of the action. The backend also recognizes
C<cd dir || exit> and C<cd dir || exit $?>, optionally followed by
a semicolon and another command. Python resolves these directory changes
in order when the action runs. By default and with C<-L>, C<..> goes
to the parent of the logical path. With C<-P>, it goes to the parent
of the directory reached through any symlinks. For example, if F<link>
points to F<sub/nested>, C<cd link && cd ..> returns to the starting
directory and C<cd link && cd -P ..> enters F<sub>.
Adjacent literal and C<:Q>
fragments can form the directory. C<-Sno_chdir> keeps these commands
in the shell, for example when the recipe relies on C<CDPATH> or handles
a failed C<cd> itself. C<-Sno_chdir=0> enables extraction again.

C<-Sclean> and C<-Spurge> add tasks for the first goal. Run them with
C<doit run clean> or C<doit run purge>. Purge includes intermediate
products. As with make, C<-Sclean=clean-&> adds a task per selected goal.

=item B<default_output>

F<dodo.py>.

=item B<emit> I<plan>, I<file>

Return the build module as a name and its contents.

=item B<build_command> I<generator>, I<builddir>, I<file>, I<goal>

Return the shell words for running doit in the build directory.

=back

=cut

use RdKw::I18N::CodeSets::Functions qw( diag tagmsg );
# Use the same gettext domain as SiteConf.pm.
use RdKw::L10N::TextDomain ':module' => 'RdKw::WwW::SiteConf::L10N';
use RdKw::WwW::SiteConf::Builder 0.03_00 ();
our @ISA = qw( RdKw::WwW::SiteConf::Builder );

sub _status { $! = 0; $? = shift; @_; }

sub options { qw(mode arg_prefix no_chdir clean purge sh); }
sub default_output { 'dodo.py'; }

my %short_escape = (
	"\a" => '\a', "\b" => '\b', "\t" => '\t', "\n" => '\n',
	"\x0b" => '\v', "\f" => '\f', "\r" => '\r',
);

sub _literal
{
	my ($s) = @_;
	$s =~ s/(['\\])/\\$1/g;
	$s =~ s/([\x00-\x1f\x7f])/$short_escape{$1} || sprintf('\\x%02x', ord $1)/ge;
	$s =~ s/([^\x00-\x7f])/ord($1) > 0xffff ? sprintf('\\U%08x', ord $1) : sprintf('\\u%04x', ord $1)/ge;
	"'$s'";
}

sub _list { '[' . join(', ', map { _literal($_) } @_) . ']'; }

# A colon is unavailable in a siteconf goal. Escape doit's wildcard and
# assignment syntax in private task names, keeping common paths readable.
sub _task_name
{
	my ($kind, $s) = @_;
	$s =~ s/([%*=])/sprintf('%%%02x', ord $1)/ge;
	"$kind:$s";
}

sub _goal
{
	my ($name) = @_;
	$name =~ /[*=]/ ? _task_name('goal', $name) : $name;
}

# Parse only literal shell words. Leave expansions, redirects, pipelines,
# assignments and shell builtins to sh. A :Q run is one literal fragment,
# including when a suffix follows it in the same shell word.
my $literal_word = qr/(?:\0[0-9]+\0|[a-zA-Z0-9_.,:%+\/@=\x{80}-\x{10ffff}-]|'[^'\0]*'|"[^"\\\x24\x60\0]*")+/;

sub _word_value
{
	my ($token, $words) = @_;
	$token =~ s/\0([0-9]+)\0|'([^']*)'|"([^"]*)"/defined $1 ? $words->[$1] : defined $2 ? $2 : $3/ge;
	$token;
}

sub _exec
{
	my ($line, $words) = @_;
	my @args;
	pos($line) = 0;
	while (pos($line) < length $line) {
		$line =~ /\G[ \t]+/gc and next;
		$line =~ /\G($literal_word)/gc or return;
		push @args, _word_value($1, $words);
	}
	return unless @args && length $args[0];
	# Include reserved words and builtins of common /bin/sh implementations.
	return if $args[0] =~ /=/ || $args[0] =~ /\A(?:!|:|\.|alias|bg|bind|break|builtin|caller|case|cd|command|compgen|complete|continue|declare|dirs|disown|do|done|echo|elif|else|enable|esac|eval|exec|exit|export|false|fc|fg|fi|for|function|getopts|hash|help|history|if|in|jobs|kill|let|local|logout|mapfile|popd|printf|pushd|pwd|read|readarray|readonly|return|select|set|shift|shopt|source|suspend|test|then|time|times|trap|true|type|typeset|ulimit|umask|unalias|unset|until|wait|while|\[|\[\[)\z/;
	\@args;
}

sub _action
{
	my ($ignore, $line, $word, $mode, $prefix, $no_chdir, $sh) = @_;
	my ($argv, $cwd);
	unless ($no_chdir) {
		my (@parts, $resolve);
		while ($line =~ /\A[ \t]*cd[ \t]+((?:-[LP]+[ \t]+)*)(?:(--)[ \t]+)?($literal_word)[ \t]*
				(?: && [ \t]*(?=\S)
				 | \|\| [ \t]*exit (?:[ \t]+\$\?)? [ \t]*(?:;(?![;&])[ \t]*|\z)
				)/x) {
			my ($end, $flags, $dash, $token) = ($+[0], $1, $2, $3);
			my $dir = _word_value($token, $word);
			last if !length($dir) || $dir eq '-' || (!$dash && $dir =~ /^-/);
			my $kind = ($flags =~ /P[ \t]*\z/) ? 'P' : 'L';
			# A single cwd suffices unless a parent needs the earlier
			# directory changes, or an absolute path would discard them.
			# A physical parent needs them too: Windows drops `name/..'
			# from a path before it looks at name.
			$resolve = 1 if $dir =~ m{(?:^|/)\.\.(?:/|$)};
			$resolve = 1 if @parts && $dir =~ m{^/};
			push @parts, "('$kind', " . _literal($dir) . ")";
			$cwd = defined $cwd ? "$cwd/$dir" : $dir;
			substr($line, 0, $end, '');
			$line = ':' unless length $line;
		}
		if (@parts) {
			$cwd = $resolve ? '[' . join(', ', @parts) . ']' : _literal($cwd);
		}
	}
	$argv = _exec($line, $word) if $mode eq 'exec';
	unless ($argv) {
		my @args;
		if ($mode eq 'cmdline') {
			$prefix = '' if _exec($line, $word);
			$line =~ s/\0([0-9]+)\0/
				push(@args, $word->[$1]);
				'"$' . '{' . $prefix . scalar(@args) . '}"'
			/ge;
			if (@args && length $prefix) {
				my @save = map { $prefix . $_ . '=${' . $_ . '}' } 1 .. @args;
				$line = join('; ', @save, 'shift ' . scalar(@args), $line);
			}
		} else {
			$line =~ s/\0([0-9]+)\0/RdKw::WwW::SiteConf::Builder::shell_quote($word->[$1])/ge;
		}
		$argv = [@$sh, '-c', $line, 'sh', @args];
	}
	'[' . ($ignore ? 'True' : 'False') . ', ' . _list(@$argv) . ', '
		. (defined $cwd ? $cwd : 'None') . ']';
}

sub _commands
{
	my ($recipe, $mode, $prefix, $no_chdir, $sh) = @_;
	my @word;
	# The text stays characters: the module is ASCII, with escapes.
	my $text = sub {
		my ($s, $where) = @_;
		$s =~ /\0/ and die _status 0, tagmsg(E => diag(__(
			"%s: NUL in shell command"), $where));
		$s;
	};
	# A :Q word is a placeholder, \0N\0, which _action replaces, so
	# that a word is never read as anything but a word.
	my @cmd = RdKw::WwW::SiteConf::Builder::recipe_to_shell($recipe,
		encode => $text,
		word => sub { push @word, $text->(@_); "\0$#word\0"; });
	map { _action(($_->[0] =~ /-/) ? 1 : 0, $_->[1], \@word, $mode, $prefix, $no_chdir, $sh) } @cmd;
}

sub emit
{
	my ($class, $plan, $file) = @_;
	die _status 0, tagmsg(E => diag(__(
		"%q: doit needs an output name of the form name.py"),
		$file))
		if defined $file && $file !~ /\A[^.]+\.py\z/;
	my $out = <<'PY' . RdKw::WwW::SiteConf::Builder::header_comment($plan);
# -*- coding: utf-8 -*-
# doit dodo.py!
PY
	my $opt = $plan->{opt} || {};
	my $mode = exists $opt->{mode} ? ($opt->{mode} || '') : 'shell';
	die _status 0, tagmsg(E => diag(__("unknown recipe mode %q"), $mode))
		unless $mode =~ /\A(?:cmdline|exec|shell)\z/;
	my $no_chdir = exists $opt->{no_chdir} && (!defined $opt->{no_chdir} || $opt->{no_chdir} ne '0');
	my $prefix = $opt->{arg_prefix};
	# The shell, as words: parse_cmd_option rejects blanks alone and what the
	# file system encoding cannot represent.
	my $default_sh = RdKw::WwW::SiteConf::Builder::default_sh();
	RdKw::WwW::SiteConf::Builder::parse_cmd_option($opt, sh => $default_sh);
	my @sh = split ' ', defined $opt->{sh} ? $opt->{sh} : $default_sh;
	if (defined $prefix && length $prefix) {
		$prefix =~ /\A[A-Za-z_][A-Za-z0-9_]*\z/ && $mode eq 'cmdline'
			or die _status 0, tagmsg(E => diag(__(
				"-Sarg_prefix needs a shell identifier and -Smode=cmdline")));
	}
	$prefix = 'arg' unless defined $prefix;
	# One rule for each name of a selected goal (see goal_rules).
	my @goal = RdKw::WwW::SiteConf::Builder::goal_rules($plan);
	my @default = @goal ? _goal($goal[0]->{name}) : ();
	$out .= <<'PY';

import errno
import os
import sys
from doit.action import CmdAction
from doit.tools import config_changed

PY
	$out .= "DOIT_CONFIG = {'default_tasks': " . _list(@default) . "}\n";
	$out .= <<'PY';


class WorkingDirectory:
    """Deferred evaluation of POSIX cd -P and cd -L (or cd plainly)."""
    def __init__(self, parts):
        self.parts = parts

    def __fspath__(self):
        path = os.getcwd()
        for mode, directory in self.parts:
            if os.path.isabs(directory):
                path = '/'
            for part in directory.split('/'):
                if part == '..':
                    # Check the directory before dropping its name. Merely
                    # normalizing missing/.. would let the command run.
                    os.stat(os.path.join(path, '.'))
                    # With -P, .. is the parent of where the symlinks lead.
                    # Resolve them first: Windows drops name\.. from a path
                    # before it looks at name.
                    if mode == 'P':
                        path = os.path.realpath(path)
                    path = os.path.dirname(path)
                elif part not in ('', '.'):
                    path = os.path.join(path, part)
            os.stat(os.path.join(path, '.'))
            if mode == 'P':
                path = os.path.realpath(path)
        return path


class IgnoreFailure(CmdAction):
    """Imitation of the - Make prefix."""
    def execute(self, out=None, err=None):
        try:
            super().execute(out, err)
        except OSError as error:
            print(error, file=err or sys.stderr)


def file(name, target, inputs, commands):
    """Construct a build artifact with the provided parameters."""
    actions = []
    parent = os.path.dirname(target)
    if parent:
        actions.append((os.makedirs, [parent], {'exist_ok': True}))
    for ignore, argv, cwd in commands:
        if isinstance(cwd, list):
            cwd = WorkingDirectory(cwd)
        action = IgnoreFailure if ignore else CmdAction
        actions.append(action(argv, shell=False, cwd=cwd))
    return dict(basename=name, targets=[target], file_dep=inputs,
                actions=actions, clean=True,
                uptodate=[config_changed({'commands': commands})])


def task_make():
PY
	my %marker = map { $_->{marker} => 1 } @{ $plan->{dirs} };
	for my $f (@{ $plan->{order} }) {
		my $node = $plan->{node}->{$f};
		my $target = $node->{bpath};
		my @cmd = _commands($node->{recipe}, $mode, $prefix, $no_chdir, \@sh);
		die _status 0, tagmsg(E => diag(__("%#q: no recipe to make it"), $target)) unless @cmd;
		my @deps = grep { !$marker{$_} } @{ $node->{deps} };
		$out .= '    yield file(' . _literal(_task_name('file', $target)) . ', '
			. _literal($target) . ', ' . _list(@deps) . ", [\n";
		$out .= "        $_,\n" for @cmd;
		$out .= "    ])\n";
	}
	for my $g (@goal) {
		my @deps = map { _task_name('file', $plan->{node}->{$_}->{bpath}) } @{ $g->{files} };
		$out .= '    yield dict(basename=' . _literal(_goal($g->{name}))
			. ', actions=None, task_dep=' . _list(@deps) . ")\n";
	}
	my @clean = @{ $plan->{clean} || [] };
	for my $rule (@clean) {
		my $name = _literal(_goal($rule->{name}));
		$out .= "    yield dict(basename=$name, actions=[CmdAction([sys.executable, __file__, $name], shell=False)])\n";
	}
	$out .= "    pass\n" unless @goal || @clean || @{ $plan->{order} };
	if (@clean) {
		$out .= "\n\nif __name__ == '__main__':\n    files = {\n";
		for my $rule (@clean) {
			$out .= '        ' . _literal(_goal($rule->{name})) . ': ' . _list(@{ $rule->{files} }) . ",\n";
		}
		$out .= <<'PY';
    }
    warnings = []
    for path in files[sys.argv[1]]:
        try:
            os.remove(path)
        except OSError as error:
            if error.errno != errno.ENOENT:
                warnings.append("W: %r: %s" % (path, error.strerror))
    for warning in warnings:
        print(warning, file=sys.stderr)
    sys.exit(bool(warnings))
PY
	}
	my %value = (%$opt, mode => $mode, no_chdir => $no_chdir ? 1 : 0);
	$value{arg_prefix} = $prefix if $mode eq 'cmdline';
	for my $key (qw(clean purge)) {
		$value{$key} = $key unless defined $value{$key} && length $value{$key};
	}
	my @options;
	for my $key ($class->options) {
		next unless exists $opt->{$key};
		my $arg = "-S$key";
		$arg .= "=$value{$key}" if defined $value{$key};
		push @options, RdKw::WwW::SiteConf::Builder::shell_quote($arg);
	}
	$out .= "\noptions = " . _literal(join ' ', @options) . "\n" if @options;
	[ $file, $out ];
}

sub build_command
{
	my ($class, $prog, $B, $file, $goal) = @_;
	my $q = \&RdKw::WwW::SiteConf::Builder::shell_quote;
	my @cmd = ($prog, 'run', (defined $file ? ('-f', $q->($file)) : ()),
		(defined $goal ? $q->(_goal($goal)) : ()));
	$B eq '.' ? @cmd : ('(', 'cd', $q->($B), '&&', @cmd, ')');
}

1;

=head1 SEE ALSO

L<RdKw::WwW::SiteConf::Builder>, L<RdKw::WwW::SiteConf/generate>.

=cut
