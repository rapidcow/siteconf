package RdKw::WwW::SiteConf::Builder;

use 5.008;
use strict;
use warnings;

# Same as SiteConf.pm (have to do this
# way to avoid circular dependency).
use version 0.9913;
our $VERSION = '0.03_00';
$VERSION = version->parse( $VERSION );

=encoding UTF-8

=head1 NAME

WwW::SiteConf::Builder - siteconf build script generators

=head1 SYNOPSIS

    use RdKw::WwW::SiteConf::Builder;
    my $builder = RdKw::WwW::SiteConf::Builder->new('ninja');

    # A generator of its own
    package RdKw::WwW::SiteConf::Builder::Example;
    use RdKw::WwW::SiteConf::Builder 0.03_00 ();
    our @ISA = qw( RdKw::WwW::SiteConf::Builder );

=head1 DESCRIPTION

The C<-G> option of L<siteconf> selects a generator by name.
Each hyphen-separated part starts with a lowercase ASCII letter and
contains only lowercase ASCII letters and digits.  To find the module
in C<@INC>, siteconf capitalizes the first letter of each part, drops
the hyphens, and prefixes C<RdKw::WwW::SiteConf::Builder::>.  For
example, C<-G plan9-mk> would look for C<RdKw::WwW::SiteConf::Builder::Plan9Mk>.

Run C<siteconf -VV> to list the installed generators.
L<RdKw::WwW::SiteConf/generate> calls the methods in
L</GENERATOR METHODS>.

=head1 GENERATORS

The core generators write F<Makefile> for
L<POSIX-compatible make|RdKw::WwW::SiteConf::Builder::Make>
(C<-G make>, the default),
L<NetBSD make|RdKw::WwW::SiteConf::Builder::Bmake> (C<-G bmake>), and
L<GNU Make|RdKw::WwW::SiteConf::Builder::Gmake> (C<-G gmake>).
The GNU Make generator supports file names containing spaces.

The following generators ship separately.  Their default output files appear
in parentheses.
L<doit|RdKw::WwW::SiteConf::Builder::Doit> (F<dodo.py>),
L<ninja|RdKw::WwW::SiteConf::Builder::Ninja> (F<build.ninja>),
L<redo|RdKw::WwW::SiteConf::Builder::Redo> (a F<.do> file for each
target and goal), and
L<task|RdKw::WwW::SiteConf::Builder::Task> (F<Taskfile.yml>).

=head1 METHODS

=over

=item B<new> I<generator>

Loads the module of I<generator> and returns an instance of it.  It is
an error if I<generator> is not a valid name, or if its module is not
installed.  An error that the module itself raises while it loads is
passed on as it is.

=back

=head1 GENERATOR METHODS

A generator module has these methods.  They are for the generators
that come with siteconf or are released with it, and change with it:
they are not a stable interface.  At present, each module only pledges
to work with the F<SiteConf.pm> that agrees with its own version.

=over

=item C<options>

The names of the options (C<-S>) that it knows.

=item C<default_output>

The default I<file>, or C<undef> if the generator writes a file for
each target and so takes no I<file>.

=item C<recipe_target> I<options>

Optional.  True if the generator supplies its own recipe output path
for its target; I<options> are those of C<options>.  Then C<${@}> and
C<${@:Q}> (and C<${.TARGET}>) in a recipe are not text: each is a run
C<[ target =E<gt> >I<name>C<, >I<where>C<, >I<quoted>C< ]>, which the
generator expands with the B<target> option of
L</recipe_to_make>.  With any
other modifier, C<${@}> is the target's own name.  A node whose recipe
has such a run has C<recipe_target> in the plan: what C<${@}> is (the
target's name, relative to C<${b}> or C<${c}>).  (The redo
generator has a recipe write C<$3>, which is redo's to name.)

=item C<emit> I<plan>, I<file>

The files to write: a list of C<[ NAME, BYTES ]> or
C<[ NAME, BYTES, EXEC ]>, each I<NAME> relative to the build directory.
A true I<EXEC> makes the file executable (as C<chmod +x> would, under
the umask), for a build tool that runs it as a program.  I<plan> is
what L<RdKw::WwW::SiteConf/plan> returns, with C<opt>, C<prog> and
C<args>; I<file> is the name of the file that L</default_output> names,
or C<undef> for F</dev/null>.  A file whose I<NAME> is C<undef> is not
written.

=item C<build_command> I<generator>, I<builddir>, I<file>, I<goal>, I<plan>

The words of what to type to build I<goal> (or the default, if
C<undef>), quoted for the shell.  I<file> is C<undef> unless
supplied explicitly.  I<plan> is that of C<emit>, with C<output>:
the I<file> that C<emit> was given.  An empty list means that there is
nothing to suggest.

=item C<warnings> I<plan>

Optional.  Warnings about I<plan> to print before the files are
written, each a line with its line feed.  I<plan> is that of C<emit>,
with C<o>: true if C<-o> was given, F</dev/null> included.

=back

=head1 FUNCTIONS

=over

=item B<generators>

The generators that are installed (that have a module in C<@INC>),
sorted by name: a list of C<[ NAME, FILE ]>, where I<FILE> is the
module that C<require> would load.

=back

=head1 SUBCLASS UTILITIES

These functions are for the generator modules.  F<SiteConf.pm> itself
calls only L</fs_text>.  None of them is a method.

The functions whose names begin with C<parse_> read the options of
C<-S>.  The functions whose names begin with C<recipe_to_> write a
recipe in the syntax of a build tool.  They check nothing that only
some build tools cannot represent: a generator rejects what its own
build tool cannot represent, after these functions return.

=over

=item B<fs_text> I<string> [, I<where> ]

I<string> with the file system encoding (bytes), or an error.  It is an
error, too, if a character that is not ASCII is encoded with a byte that
is: the file system encoding may encode a character using a C<\> or a
C<`> (Shift_JIS, GBK and Big5 do), and a program that reads ASCII would
take that byte for itself.  Only letters, digits and C<_.+,@-> pass.  A
byte of such a character cannot be escaped, so nothing here tries.
F<SiteConf.pm> calls this one too, to check the names of files.

=item B<argv_text> I<string> [, I<where> ]

Like L</fs_text>, but using the argument encoding (the encoding of
C<argv>, which is what a person types after C<make>): the names of
rules, which one asks of a build tool by name.

=item B<shell_quote> I<string>

Quotes I<string> for the shell, unless that is needless.

=item B<default_sh>

The POSIX shell that a generator runs recipes with if C<-Ssh> does not
name one: C<$Config{sh}>, or F</bin/sh> if that is empty.  On MSWin32,
C<$Config{sh}> is C<cmd /x /c>, so it is C<sh>, which the system
finds in C<PATH>.

=item B<slash_path> I<path>

Returns the host path I<path> with C<\> between its directories
written as C</>.  This changes I<path> only where C<\> separates
directories, as on MSWin32: a C<\> can be in a file name elsewhere.
make and sh read C<\> as an escape, and Windows takes C</> as well.

=item B<goal_rules> I<plan>

The rules of the goals that I<plan> selects, for a generator that makes
a goal by the name of a rule: a list of C<{ name, goal, files }>, where
I<goal> is the goal of the plan and I<files> its files.  The default
goal comes first, named by its alias (C<-t ,goal=alias>) or by its own
name; a goal of its own is named by its alias (C<-t goal=alias>) or by
its own name.  A goal that is both has one rule for each name, or one
rule if both names are the same.

=item B<parse_arg_max> I<opt> [, I<cap> ]

How many bytes of file names a generator puts on one command line (a
C<rm> of a cleaning rule), as C<-Sarg_max> in I<opt> (the options of
the generator) specifies:

=over

=item no C<-Sarg_max>, or C<-Sarg_max> with no value

16384: an eighth of 128 KiB, the least ARG_MAX we know of (Linux).

=item C<-Sarg_max=>I<bytes>

That many.  C<-Sarg_max=0> and C<-Sarg_max=> give 0: no limit, and so
one command for all of the files.

=item C<-Sarg_max=auto>

An eighth of C<sysconf(_SC_ARG_MAX)> on the machine that runs
C<siteconf -g>, and no more than I<cap> if that is given; 16384 if
C<sysconf> does not specify a limit.

=back

Any other value is an error.

=item B<parse_cmd_option> I<opt>, I<name>, I<default>

The command that C<-S>I<name> in I<opt> specifies, as one string, or
I<default> if there is no C<-S>I<name> or it has no value.  A generator
puts the command in front of the names it runs on, as
C<-Scmd.rm_f='rm -f --'> does.  The string has the file system encoding
(bytes, see L</fs_text>).  A space, tab, line feed,
vertical tab, form feed or carriage return at either end is removed.
It is an error if nothing is left, or if the file system encoding cannot
represent the command.

Nothing in the command is escaped here, and a line terminator inside it
is kept.  A generator escapes what its build tool would read in it as a
variable, so that the shell gets the command as it is, and rejects what
its build tool cannot represent.

=item B<header_comment> I<plan>

The lines of a build file's header that record what generated it:
C<prog> of the I<plan>, and then its C<args>, as comment lines.  They
are ASCII, whatever the locale: an argument of printable ASCII is as
the shell would read it, and any other is quoted as Perl would quote it
(see L<RdKw::I18N::CodeSets/qq_ascii>), C<\n> and all.

=item B<recipe_to_make> I<recipe> [, I<options> ]

I<recipe> is the C<recipe> of a node of L<RdKw::WwW::SiteConf/plan>:
a list of logical lines, each a list of runs.  This returns one entry
for each logical line, in make's syntax: a list of the physical lines
that make it up, as bytes, without the tab in front or the line feed
at the end.  Write them joined by a line feed and a tab.

A run is C<[ >I<kind>C<, >I<value>C<, >I<where>C< ]>, and I<kind> is one
of these:

=over

=item C<text>

Text in make's syntax, as written in F<Makefile.in> or as a variable
expands to without C<:Q>.  It is written as it is, with the file system
encoding.

=item C<word>

The value of a C<:Q> expansion.  It is encoded with the file system
encoding, quoted for the shell by bytes, and then each C<$> is doubled
to C<$$>.

=item C<target>

C<${@}> or C<${@:Q}>, if the generator supplies its own path for the
target (see L</recipe_target>).  The
run has a fourth element, which is true for C<${@:Q}>.  The option
B<target>, a function, is given the name and that element, and returns
what to write, in the syntax of the result.  Without B<target>, the
name is written as C<text> is, or as C<word> is if it is quoted.

=item C<fold>

A continuation line: the blanks before the backslash, as written, the
backslash and the line feed.  A fold with no blanks before the
backslash joins the two physical lines.  A fold with blanks ends the
physical line, which is kept as written.

=back

A line terminator that a C<text>, C<word> or C<target> run contains came
from an expansion.  It is kept.

=item B<recipe_to_shell> I<recipe> [, I<options> ]

The same I<recipe> as L</recipe_to_make> takes, as the commands that
make would run.  This returns a list of C<[ >I<prefix>C<, >I<command>C< ]>,
one for each logical line that is not blank.  I<prefix> is the C<@>,
C<-> and C<+> that make would read in front of the line, in any number
and mix, with the blanks removed.  They may come from the text written
in F<Makefile.in> or from a variable, so a C<${NOECHO}> of C<@> counts;
a C<word> never does.  A C<-> in I<prefix> asks that a failure be
ignored.

I<command> is in the syntax of the shell.  In C<text>, C<$$> is a C<$>.
A fold leaves its blanks and drops the backslash and the line feed.  A
line terminator that a run contains is kept.  These options change what
is written for a run, and each function is given the value and the
I<where> of the run:

=over

=item B<encode>

For C<text>, and for C<word> unless B<word> is given.  The file system
encoding by default.

=item B<word>

For C<word>, and for a quoted C<target> without B<target>.  By default,
the value that B<encode> returns, quoted for the shell.

=item B<target>

As in L</recipe_to_make>, but what it returns is in the syntax of the
shell.

=back

=back

=cut

use Config ();
use File::Spec ();
use RdKw::I18N::CodeSets::Functions qw( diag tagmsg to_fs to_argv qq_ascii );
# Use the same gettext domain as SiteConf.pm.
use RdKw::L10N::TextDomain ':module' => 'RdKw::WwW::SiteConf::L10N';

sub _status { $! = 0; $? = shift; @_; }

# Convert characters to file system bytes; or an error prefixed `E:'.
sub _to_fs { to_fs($_[0], { prog => 'E' }); }

# What has been found safe, for each encoding: `filesys', `argv'.
my %SAFE;
sub fs_text { _spell_text('filesys', @_); }

sub argv_text { _spell_text('argv', @_); }

sub _spell_text
{
	my ($cat, $s, $where) = @_;
	my $encode = sub { _to_fs_or_argv($cat, $_[0]); };
	my $bytes = $encode->($s);
	return $bytes unless $s =~ /[^\x00-\x7F]/;
	my %seen;
	foreach my $c (grep { !$seen{$_}++ } $s =~ /([^\x00-\x7F])/g) {
		next if $SAFE{$cat}->{$c};
		my $b = $encode->($c);
		if ($b =~ /([\x00-\x2A\x2F\x3A-\x3F\x5B-\x5E\x60\x7B-\x7F])/) {
			require RdKw::I18N::CodeSets;
			my $enc = RdKw::I18N::CodeSets->locale->$cat;
			my $msg = diag(__(
				# HEY!  The first %s is where (as in the messages above), %s
				# the character (U+0041) and %s its byte representation (0x5C).
				"%s: %s is encoded as %s in file system encoding%s,"
				. " which contains ASCII metacharacters"),
				defined $where ? $where : 'name', sprintf('U+%04X', ord $c),
				join(' ', map { sprintf '0x%02X', ord } split //, $b),
				defined $enc ? diag(' (%#q)', $enc) : "");
			die _status 0, tagmsg(E => $msg);
		}
		$SAFE{$cat}->{$c} = 1;
	}
	$bytes;
}

sub _to_fs_or_argv
{
	my ($cat, $s) = @_;
	$cat eq 'argv' ? to_argv($s, { prog => 'E' }) : to_fs($s, { prog => 'E' });
}

# POSIX white space.
my $SP = '\t\n\cK\f\r ';

# A generator is the module Builder::Name: each part of
# its name in Pascal case, without the `-' between them.
my $NAME = qr/\A[a-z][a-z0-9]*(?:-[a-z][a-z0-9]*)*\z/;

sub _module
{
	my ($name) = @_;
	'RdKw::WwW::SiteConf::Builder::' . join '', map { ucfirst } split /-/, $name;
}

sub new
{
	my ($class, $name) = @_;
	$name =~ $NAME or die _status 0, tagmsg(E => diag(__(
		"invalid generator name: %q"), $name));
	my $module = _module($name);
	(my $pm = "$module.pm") =~ s!::!/!g;
	unless (eval { require $pm; 1; }) {
		# Re-throw the error *only* if it isn't
		# "Can't locate Builder::XXX in @INC".
		# Check the first line only: a backend that lacks a module
		# of its own fails with the name of that module there.
		$@ =~ /\ACan't locate \Q$pm\E in \@INC/ or die $@;
		die _status 0, tagmsg(E => diag(__(
			# HEY!  %q is the name of the non-core generator
			# (like redo), and %s is its module identifier.
			"unknown generator: %q (is %s installed?)"),
			$name, $module));
	}
	bless { name => $name }, $module;
}

# NOTE: DO NOT call this in error messages!
# siteconf -VV should be the ONLY consumer.
sub generators
{
	my %found;
	foreach my $dir (grep { !ref } @INC) {
		my $sub = "$dir/RdKw/WwW/SiteConf/Builder";
		opendir my $dh, $sub or next;
		while (defined(my $file = readdir $dh)) {
			my ($leaf) = ($file =~ /\A((?:[A-Z][a-z0-9]*)+)\.pm\z/) or next;
			# Translate file names back into -G names:
			# so Gmake => gmake, Plan9Mk => plan9-mk...
			my $name = join '-', map { lc } ($leaf =~ /([A-Z][a-z0-9]*)/g);
			$found{$name} ||= "$sub/$file";
		}
		closedir $dh;
	}
	map { [ $_, $found{$_} ] } sort keys %found;
}

# Whether `\' separates directories in a host path, as on MSWin32
our $BACKSLASH_DIRS = File::Spec->catdir('a', 'b') eq 'a\\b' ? 1 : 0;

sub default_sh
{
	$^O eq 'MSWin32' and return 'sh';
	$Config::Config{sh} || '/bin/sh';
}

sub goal_rules
{
	my ($plan) = @_;
	my @rule;
	foreach my $goal (@{ $plan->{goals} }) {
		my @name;
		push @name, defined $goal->{default_alias}
			? $goal->{default_alias} : $goal->{name}
			if defined $goal->{default};
		push @name, defined $goal->{select_alias}
			? $goal->{select_alias} : $goal->{name}
			if defined $goal->{select} || !@name;
		@name = ($name[0]) if @name > 1 && $name[0] eq $name[1];
		push @rule, map { +{ name => $_, goal => $goal, files => $goal->{files} } } @name;
	}
	@rule;
}

sub slash_path
{
	my ($path) = @_;
	$path =~ tr{\\}{/} if $BACKSLASH_DIRS;
	$path;
}

sub shell_quote
{
	my ($s) = @_;
	# Nothing to mangle for the shell?  Then leave it be.
	return $s if $s =~ m!\A[A-Za-z0-9_./:@%+=,-]+\z!;
	# Otherwise: single quotes, and ' itself as '\''
	$s =~ s!'!'\\''!g;
	"'$s'";
}

my $ARG_MAX = 16384;

sub parse_arg_max
{
	my ($opt, $cap) = @_;
	my $v = $opt ? $opt->{arg_max} : undef;
	defined $v or return $ARG_MAX;
	length $v or return 0;
	$v =~ /\A[0-9]+\z/ and return 0 + $v;
	$v eq 'auto'
		or die _status 0, tagmsg(E => diag(__(
			# HEY!  %Q is the value of -Sarg_max, such as lots.
			"-Sarg_max=%Q: expected a number of bytes, or auto"), $v));
	require POSIX;
	my $n = eval { POSIX::sysconf(POSIX::_SC_ARG_MAX()) };
	$n = defined $n && $n > 0 ? int($n / 8) : $ARG_MAX;
	defined $cap && $n > $cap ? $cap : $n;
}

sub parse_cmd_option
{
	my ($opt, $name, $default) = @_;
	my $v = $opt ? $opt->{$name} : undef;
	$v = $default unless defined $v;
	(my $s = $v) =~ s/\A[$SP]+//;
	$s =~ s/[$SP]+\z//;
	length $s
		or die _status 0, tagmsg(E => diag(__(
			# HEY!  %s is the name of the option, such as cmd.rm_f.
			"-S%s: no command to run"), $name));
	fs_text($s, "-S$name");
}

sub header_comment
{
	my ($plan) = @_;
	my $quote_arg = sub {
		$_[0] =~ /\A[\x20-\x7e]*\z/ ? shell_quote($_[0]) : qq_ascii($_[0]);
	};
	my $args = join ' ', map { $quote_arg->($_) } @{ $plan->{args} || [] };
	my $prog = join ' ', map { $quote_arg->($_) } split / /, $plan->{prog};
	my $text = "# (generated by `$prog' :D)\n";
	$text .= "#\n# options: $args\n" if length $args;
	# The header is bytes, as the rest of the build file is.
	utf8::downgrade($text);
	$text;
}

# `$' for make is $$; for what the shell reads, which make must not
sub _dollars { (my $s = $_[0]) =~ s/\$/\$\$/g; $s; }

# The blanks of a fold, without its backslash and line feed.
sub _fold_blanks { (my $s = $_[0]) =~ s/\\\n\z//; $s; }

sub recipe_to_make
{
	my ($recipe, %opt) = @_;
	my @line;
	foreach my $runs (@$recipe) {
		my @part = ('');
		foreach (@$runs) {
			my ($kind, $s, $where, $quoted) = @$_;
			if ($kind eq 'fold') {
				my $blanks = _fold_blanks($s);
				length $blanks or next;
				$part[-1] .= "$blanks\\";
				push @part, '';
			} elsif ($kind eq 'target' && $opt{target}) {
				$part[-1] .= $opt{target}->($s, $quoted);
			} elsif ($kind eq 'word' || $kind eq 'target' && $quoted) {
				$part[-1] .= _dollars(shell_quote(_to_fs($s)));
			} else {
				$part[-1] .= _to_fs($s);
			}
		}
		push @line, \@part;
	}
	@line;
}

sub recipe_to_shell
{
	my ($recipe, %opt) = @_;
	my $encode = $opt{encode} || \&_to_fs;
	my $word = $opt{word} || sub { shell_quote($encode->(@_)) };
	my @cmd;
	foreach my $runs (@$recipe) {
		my ($prefix, $line, $lead) = ('', '', 1);
		foreach (@$runs) {
			my ($kind, $s, $where, $quoted) = @$_;
			if ($lead && $kind eq 'text') {
				# Make reads any run of @, - and + in front of the
				# line, after expansion.
				$prefix .= $1 while $s =~ s/\A[ \t]*([-\@+])//;
				$s =~ s/\A[ \t]+//;
				length $s or next;
			}
			$lead = 0;
			if ($kind eq 'fold') {
				$line .= _fold_blanks($s);
			} elsif ($kind eq 'target' && $opt{target}) {
				$line .= $opt{target}->($s, $quoted);
			} elsif ($kind eq 'word' || $kind eq 'target' && $quoted) {
				$line .= $word->($s, $where);
			} else {
				# Make's $$ is the shell's $.
				$s =~ s/\$\$/\$/g;
				$line .= $encode->($s, $where);
			}
		}
		$line =~ s/[ \t]+\z//;
		push @cmd, [ $prefix, $line ] if length $line;
	}
	@cmd;
}

1;

=head1 SEE ALSO

L<siteconf>, L<RdKw::WwW::SiteConf/generate>.

=cut
