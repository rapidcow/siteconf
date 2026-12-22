package RdKw::WwW::SiteConf::Builder::Ninja;

use 5.008;
use strict;
use warnings;

use version 0.9913;
our $VERSION = '0.03_00';
$VERSION = version->parse( $VERSION );

=head1 NAME

WwW::SiteConf::Builder::Ninja - build.ninja backend for siteconf

=head1 SYNOPSIS

    $siteconf->generate('ninja');   # siteconf -g -G ninja

=head1 DESCRIPTION

The generator C<ninja> of L<RdKw::WwW::SiteConf/generate>.  Each
goal is a C<phony> build statement, the first of which is the
C<default>.  Every file gets a rule of its own (C<rule1>, C<rule2>,
...), holding the recipe from
F<Makefile.in>, since by now it has been expanded for that
file; the sources and the first dependency are the explicit inputs,
the rest are implicit, and the directory marker is order-only.

Recipes are written as for L<make(1)>, so this undoes make's reading
of them: each line is a command of its own (and so is run in a
subshell, as C<cd> would not carry over in make either), a backslash
joins lines, a leading C<@> is dropped and a leading C<-> ignores
failure.  For clean-up there is C<ninja -t clean>.  A command of
F<build.ninja> is one line, so a vertical space in a recipe (from an
expansion) is an error, and so is a recipe that is empty.

A recipe line with only a comment is dropped, and a recipe with only
comments runs C<:> (see C<cmd.noop> under L</options>).  A comment after
a command (C<cp a b # why>) is not supported: it would hide the rest of
the one-line command from the shell, which then reports a syntax error.
Put the comment on a line of its own.

Each directory has a marker whose name is C<.ok> by default and can be set
with C<-Se>, which the rule C<mkdir_marker> makes: C<[ -d >I<dir>C< ] ||
mkdir -- >I<dir>, then C<< > >>I<marker>.  With C<-Smkpath=1> there are no
markers, and the command of each file begins with C<mkdir -p -- >I<dir>C<
&&>.

A space, C<:> or C<$> in a name is escaped (as C<$ >, C<$:> and
C<$$>).  A C<|> has no escape, and is C<${pipe}>, a variable that
F<build.ninja> sets to C<|>.  Any other character is as it is, a tab
and a C<#> included.  A vertical space (a line break, CR, form feed,
...) cannot be represented and causes an error.

F<build.ninja> is bytes, as the Makefile of
L<RdKw::WwW::SiteConf::Builder::Make> is.  Ninja reads F<build.ninja> as
bytes, so every name and every recipe is encoded with the file system
encoding: L<RdKw::I18N::CodeSets/filesys>. A name the file system encoding
cannot represent is an error.

=head1 METHODS

These are the L<RdKw::WwW::SiteConf::Builder/GENERATOR METHODS>.
They change with siteconf: they are not a stable interface.

=over

=item B<options>

C<cmd.noop>, the command of a recipe with only comments (C<:> by
default), and C<cmd.true>, the command that runs when a recipe line with
a leading C<-> fails (C<true> by default).  Both must succeed, or the
target fails.

C<mkpath>, C<cmd.mkdir> and C<cmd.mkdir_p>, as for
L<RdKw::WwW::SiteConf::Builder::Make/Options>, but a C<@>, C<-> or C<+>
in front of a command is as it is: ninja reads nothing in front of
a command.  A C<$> in a command is the shell's (ninja reads it as
C<$$>).  There is no cleaning rule: C<ninja -t clean> cleans.

=item B<default_output>

F<build.ninja>.

=item B<emit> I<plan>, I<file>

F<build.ninja>, as C<[ >I<file>C<, >I<bytes>C< ]>.

=item B<build_command> I<generator>, I<builddir>, I<file>, I<goal>

C<ninja>, with C<-C> I<builddir> unless it is C<.>, C<-f> I<file> if
it is defined, and I<goal> if it is.

=back

=cut


use RdKw::I18N::CodeSets::Functions qw( diag tagmsg );
# Use the same gettext domain as SiteConf.pm.
use RdKw::L10N::TextDomain ':module' => 'RdKw::WwW::SiteConf::L10N';
use RdKw::WwW::SiteConf::Builder 0.03_00 ();
our @ISA = qw( RdKw::WwW::SiteConf::Builder );

sub _status { $! = 0; $? = shift; @_; }

# A name with the file system encoding, or an error prefixed `E:' (see
# RdKw::WwW::SiteConf::Builder::fs_text for what that is).
sub _fs { RdKw::WwW::SiteConf::Builder::fs_text($_[0]); }

# Every string from the plan goes through _fs, so the result is bytes
# throughout.  Make.pm reports the reason.
sub options { qw( mkpath cmd.mkdir cmd.mkdir_p cmd.noop cmd.true ); }

sub default_output { 'build.ninja'; }

sub emit { my ($class, $plan, $file) = @_; [ $file, $class->_text($plan) ]; }

sub build_command
{
	my ($class, $prog, $B, $file, $goal) = @_;
	my $q = \&RdKw::WwW::SiteConf::Builder::shell_quote;
	($prog, ($B eq '.' ? () : ('-C', $q->($B))),
		(defined $file ? ('-f', $q->($file)) : ()),
		(defined $goal ? $q->($goal) : ()));
}

sub _text
{
	my ($class, $plan) = @_;
	# One rule for each name of a selected goal (see goal_rules).
	my @goal = RdKw::WwW::SiteConf::Builder::goal_rules($plan);
	# (with -Smkpath=1, each command makes its directory, and there are no
	# markers to make)
	my $mkpath = $plan->{opt} && $plan->{opt}->{mkpath} ? 1 : 0;
	my @dirs = $mkpath ? () : @{ $plan->{dirs} };
	my $mkdir = _cmd($plan->{opt}, 'cmd.mkdir' => q(mkdir --));
	my $mkdir_p = _cmd($plan->{opt}, 'cmd.mkdir_p' => q(mkdir -p --));
	my $noop = _cmd($plan->{opt}, 'cmd.noop' => ':');
	my $true = _cmd($plan->{opt}, 'cmd.true' => 'true');

	my $out = "#\n# build.ninja!\n" . RdKw::WwW::SiteConf::Builder::header_comment($plan) . "#\n" . <<NINJA;
ninja_required_version = 1.3

pipe = |

NINJA
	$out .= <<NINJA if @dirs;
rule mkdir_marker
  command = [ -d \$dir ] || $mkdir \$dir && > \$out
  description = MKDIR \$dir

NINJA

	foreach my $dir (@dirs) {
		my $line = "build " . _path($dir->{marker}) . ": mkdir_marker";
		$line .= " || " . join ' ', map { _path($_) } @{ $dir->{deps} }
			if @{ $dir->{deps} };
		_check_vertical_space($dir->{dir});
		$out .= "$line\n  dir = "
			. _escape(RdKw::WwW::SiteConf::Builder::shell_quote(_fs($dir->{dir}))) . "\n";
	}
	$out .= "\n" if @dirs;

	my $n = 0;
	foreach my $file (@{ $plan->{order} }) {
		my $node = $plan->{node}->{$file};
		my @cmd = RdKw::WwW::SiteConf::Builder::recipe_to_shell($node->{recipe});
		@cmd or die _status 0, tagmsg(E => diag(__(
			"%#q: empty recipe"), $file));
		# A comment would hide the rest of the one-line command.  If an
		# expansion brings a line feed into it, what follows is a
		# command, so it is kept for the error below.
		@cmd = grep { $_->[1] !~ /\A#.*\z/ } @cmd;
		# A command of build.ninja is one line.
		grep { $_->[1] =~ /[\n\cK\f\r]/ } @cmd
			and die _status 0, tagmsg(E => diag(__(
				"%#q: vertical space in recipe"), $file));
		my $command = @cmd ? _command($true, @cmd) : "( $noop )";
		my ($dir) = $node->{bpath} =~ m{\A(.*)/};
		if ($mkpath and defined $dir) {
			_check_vertical_space($dir);
			$command = "$mkdir_p " . _escape(RdKw::WwW::SiteConf::Builder::shell_quote(_fs($dir)))
				. " && $command";
		}
		my $rule = 'rule' . ++$n;
		$out .= "rule $rule\n  command = $command\n";

		# Input first, then what we need but is not an input; what is
		# a marker only has to be there, not newer.
		my @dep = @{ $node->{deps} };
		my $input = $node->{nosrc} ? undef : shift @dep;
		my (@need, @order);
		for (@dep) {
			if (m{(?:\A|/)\Q$plan->{D}->{e}\E\z}) { push @order, $_ unless $mkpath; }
			else { push @need, $_; }
		}
		my $build = "build " . _path($node->{bpath}) . ": $rule";
		$build .= " " . _path($input) if defined $input;
		$build .= " | " . join ' ', map { _path($_) } @need if @need;
		$build .= " || " . join ' ', map { _path($_) } @order if @order;
		$out .= "$build\n\n";
	}

	# A goal is typed after `ninja', so it is encoded as an argument is.
	$out .= "build " . RdKw::WwW::SiteConf::Builder::argv_text($_->{name}) . ": phony "
		. join(' ', map { _path($plan->{node}->{$_}->{bpath}) } @{ $_->{files} })
		. "\n" for @goal;
	$out .= "\ndefault " . RdKw::WwW::SiteConf::Builder::argv_text($goal[0]->{name}) . "\n" if @goal;
	$out;
}

# A command of -S (see L<RdKw::WwW::SiteConf::Builder/parse_cmd_option>),
# with each `$' doubled to `$$', so that ninja expands no variable in it.
# A command of build.ninja is one line.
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
	$b =~ s/\$/\$\$/g;
	$b;
}

# A path, as ninja wants to read it (which is never with a line
# break, and with a `|' as ${pipe}): bytes.
sub _path
{
	my ($s) = @_;
	_check_vertical_space($s);
	(my $b = _escape(_fs($s))) =~ s/\|/\${pipe}/g;
	$b;
}

# An error if ninja cannot represent the string, whatever it escapes.
sub _check_vertical_space
{
	my ($s) = @_;
	$s =~ /([\n\cK\f\r\x{85}\x{2028}\x{2029}])/
		and die _status 0, tagmsg(E => diag(__(
			# HEY!  %s is a Unicode character (e.g., U+000A)
			"ninja cannot represent %q (with inescapable %s)"),
			$s, sprintf('U+%04X', ord $1)));
}

# What ninja reads as a space, a colon or a variable in bytes, escaped.
sub _escape { (my $b = $_[0]) =~ s/([ :\$])/\$$1/g; $b; }

# The commands of recipe_to_shell as one command of ninja.  Each command
# is grouped, so that `|| $true' is not for what came before.  Ninja
# reads a `$' as its own, so each `$' for the shell is written `$$'.
# _cmd has already done so in $true.
sub _command
{
	my ($true, @cmd) = @_;
	join ' && ', map {
		my ($prefix, $line) = @$_;
		$line =~ s/\$/\$\$/g;
		($prefix =~ /-/) ? "( ( $line ) || $true )" : "( $line )";
	} @cmd;
}

1;

=head1 SEE ALSO

L<RdKw::WwW::SiteConf::Builder>, L<RdKw::WwW::SiteConf/generate>.

=cut
