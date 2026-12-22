package RdKw::WwW::SiteConf::Builder::Redo;

use 5.008;
use strict;
use warnings;

use version 0.9913;
our $VERSION = '0.03_00';
$VERSION = version->parse( $VERSION );

=head1 NAME

WwW::SiteConf::Builder::Redo - redo backend for siteconf

=head1 SYNOPSIS

    $siteconf->generate('redo');   # siteconf -g -G redo

=head1 DESCRIPTION

The generator C<redo> of L<RdKw::WwW::SiteConf/generate>.  It writes a
F<.do> file for each target, next to the target (F<site/index.html.do> for
F<site/index.html>, in the build directory), and one for each goal in the
build directory, I<goal>F<.do> (with the directories specified by its path:
F<demo/index.do> for C<demo/index>).  The default goal (C<-t ,>, C<-t
,goal>; see C<-t> of L<siteconf(1)>) is F<all.do> instead, so that C<redo>
alone makes it, and is I<goal>F<.do> too only if it is a goal of its own as
well; so if there is a default goal, no goal of its own may be called
C<all>.  C<-o> I<name>F<.do> names that file instead (and then a goal may be
called C<all>), and C<-o /dev/null> writes none.  Without a default goal,
C<-o> names nothing, and siteconf warns.  An alias of C<-t> names the
F<.do> file of its goal: C<-t =top> writes F<top.do> for the default
goal in place of F<all.do>, and C<-t site=site/all> writes F<site/all.do>
for the goal C<site>.  A file of any of those
names that is already there is overwritten.  So the output tree holds the
F<.do> files too.

The header of a F<.do> file records how C<siteconf -g> was run, but for
the goals: a goal's header records only how it was selected (C<-t goal>,
or C<-t WANT:goal>; F<all.do>, C<-t ,goal> or C<-t ,>), and a target's no
goal at all.  So a F<.do> file is the same whatever other goals are asked
for, and is left unchanged when its contents have not changed.

A goal's F<.do> file runs C<redo-ifchange> on the files of the goal.
A target's F<.do> file goes to the build directory (a F<.do> file runs
in its own directory), runs C<redo-ifchange> on what the target
needs, and then runs the recipe from F<Makefile.in>, as make would
run it from the build directory.  A F<.do> may not write the target
itself: it writes C<$3>, and redo makes the target of that.  So in the
recipe, C<${@}> and C<${@:Q}> (and C<${.TARGET}>) name C<$3>: they are
C<$O> and C<"$O">, which is the target's directory, as represented by C<${@}>,
and then the last part of the name of C<$3>, which is in that
directory.  Its name is dependent on your specific redo implementation,
which namely may not preserve the target's file extension, so a program
that infers output file type from the file extension may fail; and as
such it is advised that you explicitly specify the output file type.
The use of any other modifier (such as C<${@:R}> and C<${@:T}>) resets
C<${@}> to the target's original name, as specified in the prerequisites.
So if you need the original name, C<${@:S///}> is one way to preserve it.

A recipe that uses no plain C<${@}> or C<${@:Q}> (or C<${.TARGET}>)
must write the target at its own path in the build directory.  The
F<.do> file then moves the target to C<$3> with C<cmd.mv_f>.
C<-Sliteral_target=1> substitutes the target's own name everywhere, and moves
the target (see L</OPTIONS>).  What the recipe writes to the standard
output goes to the standard error, so that redo does not take it for
the target.

Recipes are written as for L<make(1)>, so this undoes make's reading
of them: each line is a command of its own, in a subshell of its own
(so a C<cd> does not carry over, as in make), and the F<.do> file stops
at the first that fails (C<set -e>); a backslash joins lines, a leading
C<@> is dropped, a leading C<-> ignores failure, and a C<$$> is a C<$>.
Directory markers are not made: the directory of a target is made when
its F<.do> file is written.

Comments in a recipe are kept in the F<.do> file.  A comment after a
command (C<cp a b # why>) works here, but other generators, such as
L<RdKw::WwW::SiteConf::Builder::Ninja>, do not support it.  A comment on
a line of its own is portable.

Each C<redo-ifchange> names a file after the files of the same list
that it takes to make it.  A list in that order already is left as it
is.  JdeBP's redo chooses which names of a C<redo-ifchange> to
make before it makes any of them, so it would make such a file twice.

A F<.do> file keeps names in shell variables: the build directory,
seen from where the F<.do> runs, in C<$d>; and the expansion of C<${@}>
(above), in C<$O>, or, if the F<.do> moves the target to C<$3>, the
absolute name of C<$3>, in C<$o>.  The recipes run in the same shell
(in subshells), so they see these too.  C<-Sarg_prefix> puts a prefix
on the names (see L</OPTIONS>).

A cleaning rule of C<-Sclean> or C<-Spurge> (with names configured as in
L<RdKw::WwW::SiteConf::Builder::Make/Options>) is I<name>F<.do> in the build
directory, which goes to the build directory and removes the files with C<rm
-f>.  So C<redo clean> removes them, and a later C<redo> makes them again.
Cleaning rule names follow the same restrictions as goal names, and may not
have the name of the default goal's F<.do> (F<all.do>, or the path supplied
with C<-o>).  Nor may a cleaning rule be C<default> or C<default.>I<ext>, in
any directory: redo runs F<default.do> and F<default.>I<ext>F<.do> for a
name that has no F<.do> of its own.  The F<.do> of a target or a goal does
not record C<-Sclean>, C<-Spurge>, C<-Sarg_max> or C<-Sdir_len> in its
header.  C<-Sclean> and C<-Spurge> do not change it.  C<-Sarg_max> and
C<-Sdir_len> change it only where they change how its C<redo-ifchange>
lines are split; only then does redo make the target again.

Each target or goal name is used both in a file path and as an argument
to C<redo> or C<redo-ifchange>.  Its encodings under
L<RdKw::I18N::CodeSets/argv> and L<RdKw::I18N::CodeSets/filesys> must
produce identical bytes.  The encodings themselves may differ: ASCII
names work with UTF-8 file names and ASCII arguments.  It is an error,
too, if a goal or a cleaning rule has the name of a file that a target
makes or needs (redo would take the goal for that file, and not make it),
if a F<.do> file would have the name of such a file, and if a target,
a goal or a cleaning rule is out of the build directory (where its
F<.do> file could not find the build directory again: for example, a
C<..> in its name).  The name of a directory is all right.  Any other
name is quoted for the shell, a line break included.

=head1 OPTIONS

Those of C<-S> of C<siteconf -g>:

=over

=item C<arg_prefix>

The prefix of the shell variables of a F<.do> file: C<-Sarg_prefix=sc_>
names them C<$sc_d>, C<$sc_O> and C<$sc_o>.  The default is no prefix
(C<$d>, C<$O> and C<$o>), and so is C<-Sarg_prefix> with no value, or
an empty one.  A prefix is a letter or C<_>, and then letters, digits
and C<_>.  Choose one that the recipes do not use.

=item C<clean>, C<purge>

As with L<RdKw::WwW::SiteConf::Builder::Make/Options>: a F<.do> file for
each cleaning rule.

=item C<arg_max>

How many bytes of file names a C<rm> line of a cleaning rule, or a
C<redo-ifchange> line, may have, as with
L<RdKw::WwW::SiteConf::Builder::Make/Options>.  Each name counts 1 byte
more for the NUL that ends an argument.  The F<.do> runs C<rm> and
C<redo-ifchange> with each name an argument of its own, so
C<-Sarg_max=auto> is an eighth of C<sysconf(_SC_ARG_MAX)>, with no other
limit.  See L<RdKw::WwW::SiteConf::Builder/parse_arg_max>.

=item C<dir_len>

How many bytes C<$d> is expected to have, for L</arg_max>.  A redo that
runs a F<.do> in the directory of the F<.do> (apenwarr's redo, goredo
and redo-c) makes C<$d> a C<../> for each directory in the name of the
F<.do>, and these bytes are counted exactly.  A redo that runs every
F<.do> where redo was started (JdeBP's) makes C<$d> the path from there
to the build directory.  The generator cannot know that path, so
C<-Sdir_len=>I<bytes> estimates it.  Each name that C<redo-ifchange>
takes from the build directory counts the larger of the two numbers of
bytes more.  Defaults to 0 when omitted or empty, which fits a redo
started in the build directory.  Any other value is an error.

=item C<cmd.rm_f>

=item C<cmd.mv_f>

The command that removes the files of a cleaning rule (C<rm -f -->
by default), and the one that moves the target to C<$3> (C<mv -f -->
by default), for a recipe that writes the target (one that does not
reference C<${@}>, or with L</literal_target>).  The commands are
are directly interpolated so you may include arbitrary shell code.

The value is validated as described in L<RdKw::WwW::SiteConf::Builder/parse_cmd_option>;
namely, it may not span multiple lines.

=item C<cmd.noop>

=item C<cmd.true>

The command that goes in front of a comment on a line of its own (C<:>
by default), since a subshell must contain a command; and the one that
runs when a recipe line with a leading C<-> fails (C<true> by default).
Both must succeed, or the F<.do> stops there.  They are validated as
L</cmd.mv_f> is.

=item C<literal_target>

Without it, or with C<-Sliteral_target=0> or no value, C<${@}> in a
recipe names C<$3> (see L</DESCRIPTION>).  With
C<-Sliteral_target=1>, C<${@}> in a recipe is the target's own name,
which the recipe writes, and which is then moved to C<$3>.

This mode should be used only as a last resort when C<Makefile.in>
(and its constituent recipe commands) cannot be rewritten to adapt
to the special meaning of C<${@}>, as is known to be incompatible
with at least one redo implementation; see L</COMPATIBILITY>.

=item C<sh>

The interpreter on the C<#!> line of every F<.do>.  Without it, or with
no value, it is C<$Config{sh}>, or F</bin/sh> if that is empty, and C<sh>
on MSWin32 (see L<RdKw::WwW::SiteConf::Builder/default_sh>).  A redo may run a F<.do> as a program, and
a system may not have F</bin/sh> (Termux on Android has its shell in
F</data/data/com.termux/files/usr/bin/sh>), so
C<-Ssh=/data/data/com.termux/files/usr/bin/sh> names it.  It may be
several words, as C<-Ssh='/usr/bin/env sh'>; the kernel sets the limit
it takes.  Blanks at either end are dropped.  It is an error if nothing
is left, if a line feed is left in it, or if the file system cannot
encode it.

=back

=head1 METHODS

These are the L<RdKw::WwW::SiteConf::Builder/GENERATOR METHODS>.
They change with siteconf: they are not a stable interface.

=over

=item B<options>

L</arg_prefix>, C<clean>, C<purge>, L</arg_max>, L</dir_len>,
C<cmd.rm_f>, C<cmd.mv_f>, L</cmd.noop>, L</cmd.true>, L</sh> and L</literal_target>.

=item B<recipe_target> I<options>

True, for C<${@}> in a recipe to name C<$3>; false with
L</literal_target>.

=item B<default_output>

F<all.do>: the file of the default goal, which C<-o> may name.

=item B<warnings> I<plan>

A warning if C<-o> was given and there is no default goal for it to
name.

=item B<emit> I<plan>, I<file>

The F<.do> files, as C<[ >I<name>C<, >I<bytes>C< ]>; I<file> is that of
the default goal, or C<undef> for none.

=item B<build_command> I<generator>, I<builddir>, I<file>, I<goal>, I<plan>

C<( cd >I<builddir>C< && redo >I<name>C< )>, run from the build
directory as C<make -C> would be (and so with the database of redo
there); C<redo> I<name> if I<builddir> is C<.>.  I<name> is that of the
default goal's F<.do> (C<all>, or I<name> for C<-o> I<name>F<.do> or
C<-t =>I<name>), or if there is none, the first goal of its own, by its
alias if it has one; or there is no I<name>.  An
C<-o> that names no F<.do> file (C<-o /dev/null>, or C<-o x.mk> without a
default goal) gives no command.

=back

=head1 COMPATIBILITY

This module has been tested (loosely by building a handful
of my sites which have been migrated to siteconf) against:

=over

=item *

L<apenwarr's redo|https://github.com/apenwarr/redo>;

=item *

L<JdeBP's redo|https://jdebp.uk/Softwares/redo/index.html>);

=item *

L<Leah Neukirchen's redo-c|https://github.com/leahneukirchen/redo-c>;

=item *

L<Stargrave's goredo|http://www.goredo.stargrave.org/>;

=back

The original behavior (which can be restored with
C<-Sliteral_target=1>) is known to break goredo:
for recipes that build to the same file by content
hash, goredo tries to chmod the original file,
which is removed by C< -f>.  There is no mitigation
known to me without modifying the original recipe,
since redo implementations are stateful and are
sensitive to inode changes, so the practical way
out is to discipline our recipes by accepting that
C<${@}> may be different (as in the current default
behavior).


=cut

use Config ();
use File::Spec;
use RdKw::I18N::CodeSets::Functions qw( diag tagmsg );
# Use the same gettext domain as SiteConf.pm.
use RdKw::L10N::TextDomain ':module' => 'RdKw::WwW::SiteConf::L10N';
use RdKw::WwW::SiteConf::Builder 0.03_00 ();
our @ISA = qw( RdKw::WwW::SiteConf::Builder );

sub _status { $! = 0; $? = shift; @_; }

sub options { qw( arg_prefix clean purge arg_max dir_len cmd.rm_f cmd.mv_f cmd.noop cmd.true sh literal_target ); }

# True if ${@} in a recipe expands to $3 (see DESCRIPTION and _target).
# -Sliteral_target=1 makes ${@} the target's own path instead.
sub recipe_target
{
	my ($class, $opt) = @_;
	!($opt && $opt->{literal_target});
}

# The expansion of ${@}, or of ${@:Q} if `quoted' is true: $O, which
# _preamble sets to the target's directory and the last part of $3.
# recipe_to_shell takes it in the syntax of the shell.
sub _target
{
	my ($v, $name, $quoted) = @_;
	$quoted ? qq("\$$v->{O}") : "\$$v->{O}";
}

sub default_output { 'all.do'; }

# -o names the .do of the default goal, so it does nothing without one.
sub warnings
{
	my ($class, $plan) = @_;
	$plan->{o} && !grep { defined $_->{default} } @{ $plan->{goals} }
		or return;
	tagmsg(W => __("-G redo: -o supplied but default goal was not requested."));
}

sub emit
{
	my ($class, $plan, $default) = @_;
	# A goal's .do header records how that goal was asked for (-t goal,
	# or -t WANT:goal), and no other; a target's header records no goal.
	# So a .do is the same file whatever else is asked for, and is then
	# left alone.  The #! comes first: a redo may run a .do as a program,
	# by execve(2).  The options of the cleaning rules are recorded only
	# in their own .do (a redo makes a target again if its .do changes).
	# -Sarg_max and -Sdir_len change a target's .do only where they
	# change how its redo-ifchange lines are split.
	my $clean_opt = qr/\A-S(?:clean|purge|arg_max|dir_len|cmd\.rm_f)(?:=|\z)/;
	my $sh = _sh($plan->{opt});
	my $head = sub {
		my ($all, @goal) = @_;
		"#!$sh\n#\n# redo!\n" . RdKw::WwW::SiteConf::Builder::header_comment(
			{ %$plan, args => [ grep { $all || !/$clean_opt/ }
				_with_goals($plan->{args} || [], @goal) ] }) . "#\n";
	};
	my $target_head = $head->(0);
	my $v = _vars($plan->{opt});
	my $marker = qr{(?:\A|/)\Q$plan->{D}->{e}\E\z};
	# The commands of -S go in as they are: a .do is a shell script.
	my $mv = _cmd($plan->{opt}, 'cmd.mv_f' => q(mv -f --));
	my $rm = _cmd($plan->{opt}, 'cmd.rm_f' => q(rm -f --));
	my $noop = _cmd($plan->{opt}, 'cmd.noop' => ':');
	my $true = _cmd($plan->{opt}, 'cmd.true' => 'true');
	# Each redo-ifchange runs with the names as separate arguments, so
	# -Sarg_max=auto has no other limit.
	my $max = RdKw::WwW::SiteConf::Builder::parse_arg_max($plan->{opt});
	my $dir_len = _dir_len($plan->{opt});
	# The key of the node that makes each name, for _prereqs_first
	my %key = map { ($plan->{node}->{$_}->{bpath} => $_) } @{ $plan->{order} };
	my @file;

	# Check for illegal goal names: a file, which redo would take for
	# that file (a target, as the same .do file; or a source, which redo
	# does not make).  A directory is all right.
	my %taken;
	foreach my $file (@{ $plan->{order} }) {
		my $node = $plan->{node}->{$file};
		$taken{$_} = 1 for $node->{bpath}, grep { !/$marker/ } @{ $node->{deps} };
	}

	foreach my $file (@{ $plan->{order} }) {
		my $node = $plan->{node}->{$file};
		my $target = $node->{bpath};
		# A .do file is a shell script, so a line terminator that an
		# expansion brings into a command stays in its subshell.
		my @cmd = RdKw::WwW::SiteConf::Builder::recipe_to_shell(
			$node->{recipe}, target => sub { _target($v, @_) });
		@cmd or die _status 0, tagmsg(E => diag(__(
			"%#q: no recipe to make it (and redo has no way to make"
			. " nothing)"),
			$file));
		my $text = $target_head . _preamble($v, $target, 'out', $node->{recipe_target});
		my @need = _prereqs_first($plan->{node}, \%key,
			grep { !/$marker/ } @{ $node->{deps} });
		$text .= _ifchange($v, $max, $dir_len, $target, @need);
		# redo-c creates $3 with mkstemp(3), which has the
		# side-effect of also creating the file with mode 0600
		# (irrespective of our umask).  Remove it so we can
		# ensure that recipes that rely on the implicit file
		# mode of the output behaves consistently cross other
		# redo implementations that do not create $3.
		$text .= "rm -f -- \"\$3\"\n" if defined $node->{recipe_target};
		# The recipe runs from the build directory.
		$text .= _cd($v);
		# Each `)' goes on a line of its own, so that a comment at the
		# end of a command does not hide it.  A subshell must contain a
		# command, so a line with only a comment gets $noop.
		$text .= join('; ', map {
			my ($prefix, $line) = @$_;
			$line = "$noop $line" if $line =~ /\A#/;
			($prefix =~ /-/) ? "( $line\n) || $true" : "( $line\n)";
		} @cmd) . "\n";
		# A recipe using ${@} wrote $3; other recipes wrote the target.
		$text .= "$mv " . _word($target) . " \"\$$v->{o}\"\n"
			unless defined $node->{recipe_target};
		push @file, [ "$target.do", $text, 1 ];
	}

	# The default goal's .do is all.do, which a bare redo makes, or the
	# path given with -o, or its alias of -t (-t =alias) with .do.
	# -o /dev/null writes none.  The name must end in .do, and must not
	# be the name of a file or of another goal.  -o names nothing
	# without a default goal: -t goal selects no default.
	my ($first) = grep { defined $_->{default} } @{ $plan->{goals} };
	undef $default unless $first;
	my $alias;
	if ($first && defined $first->{default_alias}) {
		$alias = $first->{default_alias};
		$plan->{o}
			and die _status 0, tagmsg(E => diag(__(
				# HEY!  %q is the alias of the default goal
				# (-t =alias), which names its .do file.
				"-G redo: -o should not be given with alias %q"
				. " of the default goal"),
				$alias));
		$taken{$alias}
			and die _status 0, tagmsg(E => diag(__(
				"redo cannot name the default goal %q: a file has that name"),
				$alias));
	} elsif (defined $default) {
		($alias = $default) =~ s/\.do\z//
			or die _status 0, tagmsg(E => diag(__(
				# HEY!  %s is the name given with -o, for the default goal.
				"redo cannot find %q: the name of a .do file ends in .do"),
				$default));
		length $alias && !$taken{$alias}
			or die _status 0, tagmsg(E => diag(__(
				# HEY!  %s is the name given with -o (e.g. default.do)
				"redo cannot name the default goal %q: a file has that name"),
				$default));
	}

	# A goal of its own (-t goal) is goal.do; the default goal
	# (-t , or -t ,goal) is the alias, and is not goal.do unless
	# it is a goal of its own too (-t ,goal,goal)
	foreach my $goal (@{ $plan->{goals} }) {
		my $name = defined $goal->{select_alias}
			? $goal->{select_alias} : $goal->{name};
		my @files = _prereqs_first($plan->{node}, \%key,
			map { $plan->{node}->{$_}->{bpath} } @{ $goal->{files} });
		my @do;
		if (defined $goal->{select}) {
			defined $alias && $name eq $alias
				and die _status 0, tagmsg(E => diag(__(
					# HEY!  the second %s is the .do file of the default goal.
					"redo cannot name goal %q: %s is the default goal's"),
					$name, "$alias.do"));
			$taken{$name}
				and die _status 0, tagmsg(E => diag(__(
					# HEY!  %s is the name of a goal, which a .do file
					# takes its name from.
					"redo cannot name goal %q: a file has that name"),
					$name));
			push @do, [ $name, $goal->{select} ];
		}
		push @do, [ $alias, $goal->{default} ]
			if defined $goal->{default} && defined $alias;
		foreach (@do) {
			my ($do, $how) = @$_;
			my $text = $head->(0, $how) . _preamble($v, $do);
			$text .= _ifchange($v, $max, $dir_len, $do, @files);
			push @file, [ "$do.do", $text, 1 ];
		}
	}

	# A cleaning rule (-Sclean, -Spurge) is name.do, which removes the
	# files of the rule from the build directory.  Its name has the same
	# restrictions as a goal's.
	foreach my $rule (@{ $plan->{clean} || [] }) {
		my $name = $rule->{name};
		defined $alias && $name eq $alias
			and die _status 0, tagmsg(E => diag(__(
				# HEY!  the second %s is the .do file of the default goal.
				"redo cannot name cleaning rule %q: %s is the default goal's"),
				$name, "$alias.do"));
		$taken{$name}
			and die _status 0, tagmsg(E => diag(__(
				# HEY!  %s is the name of a cleaning rule (-Sclean),
				# which a .do file takes its name from
				"redo cannot name cleaning rule %q: a file has that name"),
				$name));
		# redo would run default.do or default.EXT.do for other names,
		# in that directory and below.
		$name =~ m{(?:\A|/)default(?:\.[^/]*)?\z}
			and die _status 0, tagmsg(E => diag(__(
				# HEY!  %s is the name of a cleaning rule; default.do is what
				# redo runs for a name that has no .do of its own.
				"redo cannot name cleaning rule %q: redo would run its .do"
				. " for other names"),
				$name));
		my $text = $head->(1) . _preamble($v, $name) . _cd($v);
		$text .= "$rm $_\n" for _lines($max,
			map { [ _word($_) ] } grep { !/$marker/ } @{ $rule->{files} });
		push @file, [ "$name.do", $text, 1 ];
	}

	# No .do may be written over a file that a target makes or needs, or
	# over another .do (goal `x' and target `x.do' would both be x.do)
	my %seen;
	foreach (@file) {
		my $do = $_->[0];
		$taken{$do} || $seen{$do}++
			and die _status 0, tagmsg(E => diag(__(
				# HEY!  %s is the name of a .do file to be written.
				"redo cannot write %q: another file has that name"),
				$do));
	}
	@file;
}

sub build_command
{
	my ($class, $prog, $B, $file, $goal, $plan) = @_;
	my $q = \&RdKw::WwW::SiteConf::Builder::shell_quote;
	# An -o that names no .do file (/dev/null, or x.mk without a default
	# goal) leaves no command to suggest.
	return if $plan && !defined $plan->{output};
	return if defined $file && $file !~ /\.do\z/;
	# The default goal, by its .do (all, unless -o or an alias of -t
	# names it), or else the first goal of its own, by its alias or name
	my ($first) = $plan ? @{ $plan->{goals} } : ();
	my ($own) = $plan ? grep { defined $_->{select} } @{ $plan->{goals} } : ();
	my $name = !$first ? $goal
		: defined $first->{default} && defined $first->{default_alias}
		? $first->{default_alias}
		: defined $first->{default} && defined $plan->{output}
		? ($plan->{output} =~ /\A(.*)\.do\z/s)[0]
		: !$own ? undef
		: defined $own->{select_alias} ? $own->{select_alias}
		: $own->{name};
	my @redo = ($prog, defined $name ? $q->($name) : ());
	# cd in a subshell, so that the shell stays where it is.
	$B eq '.' ? @redo : ('(', 'cd', ($B =~ /\A-/ ? '--' : ()),
		$q->($B), '&&', @redo, ')');
}

# A command of -S (see L<RdKw::WwW::SiteConf::Builder/parse_cmd_option>).
# It must be one line, as the .do runs it as one command.
sub _cmd
{
	my ($opt, $name, $default) = @_;
	my $b = RdKw::WwW::SiteConf::Builder::parse_cmd_option($opt, $name, $default);
	$b =~ /([\n\cK\f\r])/
		and die _status 0, tagmsg(E => diag(__(
			# HEY!  The first %s is the name of the option, such as
			# cmd.rm_f, and the second a character, such as U+000A.
			"-S%s: a command is one line, and this one has %s in it"),
			$name, sprintf('U+%04X', ord $1)));
	$b;
}

# The interpreter of a .do (after its #!), as set by -Ssh: /bin/sh by
# default (and with no value).  The blanks at either end go; what is
# left is one line, and the file system encoding represents it.
sub _sh
{
	my ($opt) = @_;
	my $v = $opt ? $opt->{sh} : undef;
	# If this Perl has a better idea of where sh(1) lives, we steal
	# that instead (but not cmd /x /c of MSWin32: see default_sh).
	defined $v or return RdKw::WwW::SiteConf::Builder::default_sh();
	(my $s = $v) =~ s/\A[\t\n\cK\f\r ]+//;
	$s =~ s/[\t\n\cK\f\r ]+\z//;
	length $s
		or die _status 0, tagmsg(E => diag(__(
			"-Ssh: no interpreter to run")));
	$s =~ /\n/
		and die _status 0, tagmsg(E => diag(__(
			# HEY!  #! is the first line of a script.
			"-Ssh: the line of #! cannot contain a line terminator")));
	RdKw::WwW::SiteConf::Builder::fs_text($s, "-Ssh");
}

# The arguments of the command line, with each -t and its value
# replaced by -t for each of these goals.  The new -t options go where
# the first -t was, or else before the first -S, or else at the end.
sub _with_goals
{
	my ($args, @goal) = @_;
	my @arg = @$args;
	my @t = map { ('-t', $_) } grep { defined } @goal;
	my @keep;
	# (-t is followed by its value; -S has its own glued on, as -Sname=value)
	while (@arg) {
		my $opt = shift @arg;
		if ($opt eq '-t') {
			shift @arg;
			push @keep, splice(@t);
			next;
		}
		push @keep, splice(@t) if $opt =~ /\A-S/;
		push @keep, $opt;
	}
	(@keep, @t);
}

# Generate the preamble for the .do file at `name', relative to the
# build directory.  Stop on failure, preserve the output path in $3
# when `out' is true, locate the build directory, and redirect command
# output to standard error.
#
# A redo may run a .do where the .do is (apenwarr's: $0 is `x.do'), or
# where redo was run (JdeBP's: $0 is `build/site/x.do').  JdeBP's redo
# also keeps each prerequisite by the name it was given, and looks for it
# from where redo was run; so the .do stays where it was run, and names
# what it needs by way of $d (`d' of _vars): the build directory, seen
# from there (empty, or ending in a `/'; not beginning with a `-').  $3
# is kept in $o (if `out'), as an absolute name, for the mv(1) after the
# recipe's `cd'.
#
# JdeBP's redo runs the .do of a prerequisite as $d followed by its
# name, so $0 ends in `name.do' and $d is what is in front of it.
# Removing that suffix keeps $d the same at every level of the build.
# With `${0%/*}/../', each level would add a directory and a `../'.
#
# When `at' is enabled, $O is set to exactly the spoofed ${@}:
# its directory, and the basename of $3 included (see _target).
# mv is unused in this branch.
sub _preamble
{
	my ($v, $name, $out, $at) = @_;
	my ($d, $o, $O) = @$v{qw( d o O )};
	# For sanity, require that arguments and file names
	# are congruent, down to their byte representation.
	# It is common for redo implementations to pass the
	# raw bytes received from argv directly to syscalls;
	# ensure that this ``dumb'' path works.
	_argv_is_fs($name);
	my @up = split m!/!, $name, -1;
	pop @up;
	grep { $_ eq '..' || $_ eq '.' || $_ eq '' } @up
		and die _status 0, tagmsg(E => diag(__(
			# HEY!  %s is the name of a target, or a goal.
			"redo cannot name %q: it is not in the build directory"),
			$name));
	my $text = "set -e\n";
	if (defined $at) {
		my ($dir) = $at =~ m!\A(.*/)!s;
		$text .= "$O="
			. (defined $dir ? RdKw::WwW::SiteConf::Builder::shell_quote(
				RdKw::WwW::SiteConf::Builder::fs_text($dir)) : '')
			. "\${3##*/}\n";
	} elsif ($out) {
		# The recipe runs after a cd to the build directory,
		# so the mv after it needs $3 as an absolute path: $o.
		$text .= "case \$3 in "
			# An absolute $3 is kept as it is.
			. "/*) "
				. "$o=\$3 "
				. ";; "
			# A relative $3 is relative to the directory
			# that the .do starts in.  For apenwarr's redo,
			# this is the directory of the .do, and $3 is
			# `x.redo.tmp'.  For JdeBP's, it is where redo
			# was run (see above).
			. "*) "
				. "$o=\${PWD}/\$3 "
				. ";; "
			. "esac\n";
	}
	# Set $d to the build directory, as seen from the
	# directory that the .do starts in.  $0 is the path of
	# the .do.
	my $me = RdKw::WwW::SiteConf::Builder::shell_quote(
		RdKw::WwW::SiteConf::Builder::fs_text("${name}.do"));
	my $up = '../' x @up;
	$text .= "case \$0 in "
		# The .do starts in the build directory.
		. "${me}) "
			. "$d= "
			. ";; "
		# $0 is the build directory followed by ${name}.do
		# (e.g., `build/site/x.do' from JdeBP's redo).
		#
		# A $0 that begins with `-' gets `./' in front, so that
		# "$d"file is never mistaken for an option.  (The redo-
		# ifchange of JdeBP's redo and of redo-c would read it
		# as an option, though not the redo-ifchange of apenwarr
		# redo, of goredo, and of redo-sh.)
		#
		# For the record, no redo we know of runs a .do with such
		# a $0 that produces a leading dash like `sh -- -b/x.do'
		# does, so this is very much speculative.
		. "-*/${me}) "
			. "$d=./\${0%${me}} "
			. ";; "
		. "*/${me}) "
			. "$d=\${0%${me}} "
			. ";; "
		# Any other $0 with a `/' names the directory of the .do;
		# a `../' for each directory in ${name} goes from there
		# to the build directory.
		. "-*/*) "
			. "$d=./\${0%/*}/${up} "
			. ";; "
		. "*/*) "
			. "$d=\${0%/*}/${up} "
			. ";; "
		# A $0 without a `/' (e.g., `x.do' from apenwarr redo)
		# means that the .do starts in its own directory.
		. "*) "
			. "$d=${up} "
			. ";; "
		. "esac\n";
	# Certain redo implementations redirect standard
	# output to $3 for writing, which is inconsistent
	# with an ordinary Make backend.  So we'll merge
	# standard output into standard error (which is
	# normally the terminal in an interactive shell).
	$text . "exec >&2\n";
}

# Orders the names of one redo-ifchange so that each comes after the
# names of the same list that it takes to make it, each as early as
# that allows.  A list in that order already is left as it is.  JdeBP's
# redo chooses which names of a redo-ifchange to make before it makes
# any, and then runs the .do of each one it chose.  Without this order,
# a file that an earlier name made on the way is made a second time.
# If it comes out different, the next redo remakes what recorded the
# first copy.  `node' holds the nodes of the plan, and `key' maps the
# `bpath' of each node to its key.  A name that no rule makes needs
# nothing.
sub _prereqs_first
{
	my ($node, $key, @name) = @_;
	my %in = map { defined $key->{$_} ? ($key->{$_} => 1) : () } @name;
	my @below = map {
		my $k = $key->{$_};
		my (%seen, @todo);
		@todo = @{ $node->{$k}->{kids} || [] } if defined $k;
		while (@todo) {
			my $kid = shift @todo;
			$seen{$kid}++ and next;
			push @todo, @{ $node->{$kid}->{kids} || [] };
		}
		[ grep { $in{$_} } keys %seen ];
	} @name;
	my (%done, @out);
	my @left = 0 .. $#name;
	while (@left) {
		my $n = 0;
		$n++ while grep { !$done{$_} } @{ $below[$left[$n]] };
		my $i = splice @left, $n, 1;
		$done{$key->{$name[$i]}} = 1 if defined $key->{$name[$i]};
		push @out, $name[$i];
	}
	@out;
}

# Relative dependencies are resolved from the build directory (see
# _preamble.)  The names go on lines of at most `max' bytes (see _lines).
# A relative name is counted with the bytes of $d: those of the `../'
# for each directory in `name', the name of the .do without `.do', or
# `dir_len', whichever is more.
sub _ifchange
{
	my ($v, $max, $dir_len, $name, @need) = @_;
	my $up = 3 * (() = ($name =~ m!/!g));
	my $d_len = $up > $dir_len ? $up : $dir_len;
	join '', map { "redo-ifchange $_\n" } _lines($max, map {
		my $word = _word($_);
		File::Spec->file_name_is_absolute($_)
			? [ $word ]
			: [ qq("\$$v->{d}") . $word, $d_len + length($word) ];
	} @need);
}

# Joins words into lines whose arguments take no more than `max' bytes.
# A `max' of 0 sets no limit.  Each word is [ text, bytes ]: `bytes' is the length
# of its argument, or the length of `text' if it is not given.  Each
# argument takes 1 byte more for the NUL that ends it in execve(2).
# A word that is over the limit by itself has a line of its own.
sub _lines
{
	my ($max, @word) = @_;
	my (@line, $used);
	foreach (@word) {
		my ($text, $bytes) = @$_;
		my $n = (defined $bytes ? $bytes : length $text) + 1;
		if (@line && (!$max || $used + $n <= $max)) {
			$line[-1] .= " $text";
			$used += $n;
		} else {
			push @line, $text;
			$used = $n;
		}
	}
	@line;
}

# The estimate of the bytes in $d, as set by -Sdir_len.  Defaults to 0
# when omitted or empty.
sub _dir_len
{
	my ($opt) = @_;
	my $v = $opt ? $opt->{dir_len} : undef;
	defined $v && length $v or return 0;
	$v =~ /\A[0-9]+\z/
		or die _status 0, tagmsg(E => diag(__(
			# HEY!  %Q is the value of -Sdir_len, such as lots.
			"-Sdir_len=%Q: expected a number of bytes"), $v));
	0 + $v;
}

# Change to the build directory (see _preamble.)
sub _cd { "cd -- \"\${$_[0]->{d}:-.}\"\n"; }

# The names of the shell variables `d', `o' and `O' (see _preamble),
# each after the prefix of -Sarg_prefix.  There is no prefix by default,
# or if -Sarg_prefix has no value or an empty one.
sub _vars
{
	my ($opt) = @_;
	my $p = $opt ? $opt->{arg_prefix} : undef;
	$p = '' unless defined $p;
	$p =~ /\A(?:[A-Za-z_][A-Za-z0-9_]*)?\z/
		or die _status 0, tagmsg(E => diag(__(
			# HEY!  %Q is the value of -Sarg_prefix, such as 1x.
			"-Sarg_prefix=%Q: bad POSIX shell variable name"),
			$p));
	+{ d => "${p}d", o => "${p}o", O => "${p}O" };
}

# A name, as one word of the shell, with the file system encoding
# (and not as an option: `./-x')
sub _word
{
	my ($s) = @_;
	$s = "./$s" if $s =~ /\A-/;
	RdKw::WwW::SiteConf::Builder::shell_quote(RdKw::WwW::SiteConf::Builder::fs_text($s));
}

# argv-fs congruence check (see _preamble.)
#
# Note that we don't necessarily expect that argv-
# encoding to *equal* to fs-encoding; one may be a
# subset of the other.
sub _argv_is_fs
{
	my ($name) = @_;
	my $fs = RdKw::WwW::SiteConf::Builder::fs_text($name);
	my $argv = eval { RdKw::WwW::SiteConf::Builder::argv_text($name) };
	defined $argv
		or die _status 0, tagmsg(E => diag(__(
			# HEY!  %s is a target name.
			"redo cannot encode %q: argument encoding cannot "
			. "represent it"),
			$name));
	$fs eq $argv
		or die _status 0, tagmsg(E => diag(__(
			# HEY!  %s is a target name.  The encoding of arguments
			# and the encoding of file names give it different bytes.
			# Arguments are what is typed after redo.
			"redo cannot encode %q: argument and file name "
			. "encodings disagree on representation"),
			$name));
	1;
}

1;

=head1 SEE ALSO

L<RdKw::WwW::SiteConf::Builder>, L<RdKw::WwW::SiteConf/generate>.

=cut
