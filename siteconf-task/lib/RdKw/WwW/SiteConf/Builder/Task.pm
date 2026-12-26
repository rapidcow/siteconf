package RdKw::WwW::SiteConf::Builder::Task;

use 5.008;
use strict;
use warnings;

use version 0.9913;
our $VERSION = '0.03_00';
$VERSION = version->parse( $VERSION );

=head1 NAME

WwW::SiteConf::Builder::Task - Taskfile.yml backend for siteconf

=head1 SYNOPSIS

    $siteconf->generate('task');   # siteconf -g -G task

=head1 DESCRIPTION

The generator C<task> of L<RdKw::WwW::SiteConf/generate>.  It writes
F<Taskfile.yml> for Task (L<https://taskfile.dev/>), version 3 of the
schema.  Run C<task> in the build directory to build the first goal,
or C<task> I<goal> for another one.  We have tested it with Task 3.54.

Each goal is a task that has the tasks of its files as C<deps>.  The
first goal also has the alias C<default>, which a bare C<task> runs.
Each file is a task called C<file:>I<path>, with:

=over

=item *

C<deps>: the tasks of the files it needs that are made here, and that
of the marker of its directory.  Task runs
the C<deps> of a task in parallel.  C<run: once> makes a task run
at most once in each call of C<task>.

=item *

C<status>: C<[ -e> I<file> C<]>, and C<[ !> I<need> C<-nt> I<file>
C<]> for each file it needs but the marker.  Task runs the task unless
all of them succeed: if the file is not there, or something it needs is
newer, as make decides.  A needed file that does not exist does not
make the task run.  Task runs these with its own shell after the
C<deps>.  Its C<[> reads C<[ ! -n -nt x ]> as some other test, so
a name that does not begin with a letter, a digit, C<_>, C<.> or C</>
is written C<./>I<name> there.  Task's C<method>, C<sources> and
C<generates> are not used, except as described for L</method>.

=item *

C<cmds>: the recipe.

=back

Each directory has a marker whose name is C<.ok> by default and can be set
with C<-Se>: a task C<file:>I<marker>, with the task of the marker of its
parent as C<deps>, C<[ -e> I<marker> C<]> as C<status>, and C<[ -d> I<dir>
C<] || mkdir --> I<dir> and C<touch --> I<marker> as C<cmds>.  With
C<-Smkpath=1> there are no markers, and the C<cmds> of a file begin with
C<mkdir -p --> I<dir>.

Recipes are written as for L<make(1)>, and this undoes make's reading of
them: each line is a command of its own, a backslash joins lines,
a leading C<@> is dropped, and a leading C<-> is C<ignore_error: true>.
Each line is a command C<sh -c '>I<line>C<'> (see C<sh> under L</OPTIONS>), which Task echoes
and runs, so each line runs in a new shell, as in make.  Task's own
shell interpreter (from L<mvdan.cc/sh|https://github.com/mvdan/sh>)
runs only that shell, the C<mkdir>, C<touch> and C<rm>, and the
C<[>: it does not
take C<cd -->, which siteconf's recipes use.  Task reads C<{{> as the
start of a Go template, so C<{{> in a command is written C<{{"{{"}}>.

The name of a goal or a cleaning rule is the task name if Task can
take it as an argument.  A name with C<*> (a wildcard to Task), C<=>
(an assignment), C<{>, C<}>, C<:>, C<%> or a C<-> in front, and a goal
C<default> that is not the first goal, is written C<goal:> and the name
with each such character as C<%> and two hex digits.  C<a=b> is then
C<goal:a%3db>.  The command that C<siteconf -g> prints uses the same encoding
way.

F<Taskfile.yml> is UTF-8, and Task reads it as UTF-8.  A file name is
encoded with the file system encoding (L<RdKw::I18N::CodeSets/filesys>),
and a goal as an argument is (L<RdKw::I18N::CodeSets/argv>).  Either
byte representation must be valid UTF-8, or it is an error.  A line
terminator that an expansion brings into a recipe is kept, escaped in
the YAML string: each command runs in its own C<sh -c>.

=head1 OPTIONS

Those of C<-S> of C<siteconf -g>.  Each is as for
L<RdKw::WwW::SiteConf::Builder::Make/Options>, except as described
here.

=over

=item C<clean>

A cleaning rule is a task that runs C<rm -f --> on the files.

=item C<purge>

As C<clean>, for the rules of C<-Spurge>.

=item C<arg_max>

Limits the bytes of file names on one C<rm>, with no cap for
C<-Sarg_max=auto>: Task runs C<rm> with the names as separate
arguments.

=item C<mkpath>

With C<-Smkpath=1>, there are no marker tasks, and the C<cmds> of
a file begin with C<mkdir -p --> I<dir> (see L</DESCRIPTION>).

=item C<method>

How a file is checked against the files it needs.  With C<none>, the
default, it is out of date if one of them is newer (see
L</DESCRIPTION>).  C<-Smethod>, C<-Smethod=> and C<-Smethod=0> mean the
same.

With C<checksum>, it is out of date if their contents have changed
since its recipe last ran.  Its task has C<method: checksum> and
the files it needs, except the marker, as C<sources>.  C<status> only
checks that the file exists.  Task keeps the checksums in F<.task>, in
the directory of F<Taskfile.yml>.  A file that needs no others has no
C<sources>.

With C<timestamp>, it is out of date if one of them is newer than the
last time Task checked it.  Its task has C<method: timestamp>, with
C<sources> and C<status> as for C<checksum>.  Task keeps that time as
the modification time of a file in F<.task>.  The modification time of
the output is not used, so a recipe can set it, for example to the date
of a document.  Task records the time before it runs the recipe: if the
recipe fails and the output exists, the next run of Task 3.55 treats it as
up to date.  Run C<task --force> after such a failure.
If a recipe sets an old time on a file that another file needs, the
other file is not made again when the first one is.  Use C<checksum>
there.

Task names the file of a checksum after the C<label> of the task, with
C<-> for each character but an ASCII letter or digit.  The C<label> is
therefore a digest of the path (see L</label_digest>), so that
F<out/a-b> and F<out/a.b> do not share a checksum, and a long path does
not make a file name that is too long.  Task prints the C<label> in place
of the task name; search F<Taskfile.yml> for it to find the file.
Task names the file of a timestamp after the task itself.  With
C<timestamp>, the task is therefore C<file:> and the digest, and its
C<label> has the path.

Task reads C<sources> as glob patterns.  The names are quoted, but Task
puts the path of the directory of F<Taskfile.yml> in front of them
without quoting it.  If that path contains a character special to
the shell, such as C<[>, C<{>, C<$> or C<'>, Task may find no sources, and
does not rebuild a file when they change.

=item C<label_digest>

The digest of the path in each C<label> of C<-Smethod=checksum>, and in
each task name of C<-Smethod=timestamp>: C<MD5> (the default), C<SHA1> or
C<SHA256>.  It is written as this name, a C<->
and the digest in the base32 of Douglas Crockford, in upper case, such as
C<MD5-0C8YVJTMHJMT8ZRNYHHTZCNHD4>.  C<SHA1> and C<SHA256> require
L<Digest::SHA>, which comes with Perl 5.10 or later.  Changing it changes
each of these names, so Task runs each recipe again.

=item C<cmd.mkdir>

The command that makes a directory, in the task of the directory's
marker: C<mkdir --> by default.

=item C<cmd.mkdir_p>

The command that begins the C<cmds> of a file with C<-Smkpath=1>:
C<mkdir -p --> by default.

=item C<cmd.rm_f>

The command that removes the files of a cleaning rule: C<rm -f -->
by default.

=item C<cmd.touch>

The command that makes a directory marker, in the task of the marker:
C<touch --> by default.

=item C<sh>

The shell that runs each line of a recipe, as I<sh> C<-c '>I<line>C<'>:
by default C<$Config{sh}>, or F</bin/sh> if that is empty, and C<sh>
on MSWin32 (see L<RdKw::WwW::SiteConf::Builder/default_sh>).  Task's own
shell reads it as words, so C<-Ssh='/usr/bin/env sh'> is two.

=back

A command (C<-Scmd_>I<name>) is run by Task's own shell, as it is: a
C<@>, C<-> or C<+> in front of it is not for Task.  The marker is made
with C<touch --> by default.  A C<{{> in a command is escaped, as in
a recipe.  A command must be UTF-8 with the file system encoding, as
a name must.

=head1 METHODS

These are the L<RdKw::WwW::SiteConf::Builder/GENERATOR METHODS>.
They change with siteconf: they are not a stable interface.

=over

=item B<options>

C<clean>, C<purge>, C<arg_max>, C<mkpath>, C<method>,
C<label_digest>, C<sh> and the C<cmd.> options.

=item B<default_output>

F<Taskfile.yml>.

=item B<emit> I<plan>, I<file>

F<Taskfile.yml>, as C<[ >I<file>C<, >I<bytes>C< ]>.

=item B<build_command> I<generator>, I<builddir>, I<file>, I<goal>

C<task>, with C<-t> I<builddir>C</>I<file> if I<file> is defined (or
else C<-d> I<builddir> unless it is C<.>), and I<goal> if it is.

=back

=cut

use Encode ();
use RdKw::I18N::CodeSets::Functions qw( diag tagmsg );
# Use the same gettext domain as SiteConf.pm.
use RdKw::L10N::TextDomain ':module' => 'RdKw::WwW::SiteConf::L10N';
use RdKw::WwW::SiteConf::Builder 0.03_00 ();
our @ISA = qw( RdKw::WwW::SiteConf::Builder );

sub _status { $! = 0; $? = shift; @_; }

sub options { qw( clean purge arg_max mkpath method label_digest cmd.mkdir cmd.mkdir_p cmd.rm_f cmd.touch sh ); }

sub default_output { 'Taskfile.yml'; }

sub emit { my ($class, $plan, $file) = @_; [ $file, $class->_text($plan) ]; }

sub build_command
{
	my ($class, $prog, $B, $file, $goal) = @_;
	my $q = \&RdKw::WwW::SiteConf::Builder::shell_quote;
	($prog,
		(defined $file ? ('-t', $q->($B eq '.' ? $file : "$B/$file"))
			: $B eq '.' ? () : ('-d', $q->($B))),
		(defined $goal ? $q->(_task_name($goal, 1)) : ()));
}

# Bytes as characters, if they are UTF-8; else undef
sub _decode_utf8
{
	my ($bytes) = @_;
	my $s = eval { Encode::decode('UTF-8', $bytes, Encode::FB_CROAK) };
	$s;
}

# A name as Task reads it: the bytes that the file system (or argv)
# encoding produces, which must be UTF-8 since the file is.  A file is a
# host path in the plan, and is written with `/' between directories, as
# for make (see slash_path).
sub _name
{
	my ($s, $argv) = @_;
	my $b = $argv ? RdKw::WwW::SiteConf::Builder::argv_text($s)
		: RdKw::WwW::SiteConf::Builder::fs_text(
			RdKw::WwW::SiteConf::Builder::slash_path($s));
	my $c = _decode_utf8($b);
	defined $c or die _status 0, tagmsg(E => diag(__(
		"task cannot name %q: it is not UTF-8 in the encoding of this"
		. " locale, and Taskfile.yml is UTF-8"),
		$s));
	$c;
}

# What Task may take as the name of a goal or a rule (see DESCRIPTION),
# or `goal:' and the name with %XX escapes.  The first goal is the
# `default' alias, so another goal may not be called that.
sub _task_name
{
	my ($s, $first) = @_;
	return $s unless $s =~ /[*=:{}%]|\A-/ || !$first && $s eq 'default';
	$s =~ s/([*=:{}%]|\A-)/sprintf '%%%02x', ord $1/ge;
	"goal:$s";
}

# The task of a file: referenced internally in `deps', which Task
# expands as a template and matches as a wildcard
sub _file_task
{
	(my $s = $_[0]) =~ s/([*=:{}%\x00-\x1f\x7f])/sprintf '%%%02x', ord $1/ge;
	"file:$s";
}

# A command, with what Task would read as a template escaped
sub _template { (my $s = $_[0]) =~ s/\{\{/{{"{{"}}/g; $s; }

# A shell word for a name
sub _quote { RdKw::WwW::SiteConf::Builder::shell_quote($_[0]); }

# A shell word for a name as an operand of `[': Task's `[' reads
# `[ ! -n -nt x ]' and `[ ! ! -nt x ]' as other tests, so a name that
# could be an operator is ./name
sub _operand { _quote($_[0] =~ m{\A[^A-Za-z0-9_./]} ? "./$_[0]" : $_[0]); }

# A name as a pattern of `sources' that matches only itself.  Task puts a
# backslash before each space, &, ( and ), so these stay outside the
# quotes.  On MSWin32 it reads a backslash as a slash, so none is used.
sub _glob_quote
{
	my ($s) = @_;
	$s =~ s{(')|([^A-Za-z0-9_./\- &()'\x80-\x{10ffff}]+)}{defined $1 ? q("'") : "'$2'"}ge;
	$s;
}

# Bytes in the base32 of Crockford, which has one case, so that two labels
# are two files even if the file system ignores case.  Zero bits fill the
# last digit.
sub _base32
{
	my $bits = unpack 'B*', $_[0];
	$bits .= '0' x (-length($bits) % 5);
	join '', map { substr '0123456789ABCDEFGHJKMNPQRSTVWXYZ', oct("0b$_"), 1 } $bits =~ /(.{5})/g;
}

# The digests of -Slabel_digest, as git-annex names them
my %DIGEST = (
	MD5 => [ 'Digest::MD5', 'md5' ],
	SHA1 => [ 'Digest::SHA', 'sha1' ],
	SHA256 => [ 'Digest::SHA', 'sha256' ],
);

# The function that makes a digest of a path, which names the checksum or
# the timestamp of the file in .task
sub _parse_label_digest
{
	my ($opt) = @_;
	my $v = $opt ? $opt->{label_digest} : undef;
	$v = 'MD5' unless defined $v && length $v;
	my $digest;
	unless ($digest = $DIGEST{$v}) {
		my $valid = join ', ', sort keys %DIGEST;
		die _status 0, tagmsg(E => diag(__(
			# HEY!  %Q is the value of -Slabel_digest, such as MD5.
			# %s is a comma-separated list of valid digest algorithms.
			"-Slabel_digest=%Q: unknown digest algorithm (should be %s)"),
			$v, $valid));
	}
	my ($module, $function) = @$digest;
	(my $file = "$module.pm") =~ s{::}{/}g;
	eval { require $file; 1; }
		or die _status 0, tagmsg(E => diag(__(
			# HEY!  The first %s is a digest, such as SHA1, and the second
			# the Perl module that implements it, such as Digest::SHA.
			"-Slabel_digest=%Q: %s is required for this digest algorithm"),
			$v, $module));
	my $code = $module->can($function);
	sub { "$v-" . _base32($code->(Encode::encode('UTF-8', $_[0]))); };
}

# The method of -Smethod
sub _parse_method
{
	my ($opt) = @_;
	my $v = ($opt && $opt->{method}) || 'none';
	my @valid = qw( none checksum timestamp );
	grep { $_ eq $v } @valid
		or die _status 0, tagmsg(E => diag(__(
			# HEY!  %Q is the value of -Smethod, such as mtime.
			# %s is a comma-separated list of valid methods.
			"-Smethod=%Q: invalid method (should be %s)"),
			$v, join(', ', @valid)));
	$v;
}

# A YAML scalar: always double-quoted, so that none of it reads as
# anything but a string (a plain NULL is null to Task, and crashes it)
sub _qq_yaml
{
	my ($s) = @_;
	$s =~ s/([\\"])/\\$1/g;
	$s =~ s/([\x00-\x1F\x7F-\x9F\x{2028}\x{2029}\x{FEFF}])/sprintf '\\u%04X', ord $1/ge;
	qq("$s");
}

# Receive -S backend arguments.
sub _cmd
{
	my ($opt, $name, $default) = @_;
	my $c = _decode_utf8(RdKw::WwW::SiteConf::Builder::parse_cmd_option($opt, $name, $default));
	defined $c or die _status 0, tagmsg(E => diag(__(
		# HEY!  %s is the name of the option, such as cmd.rm_f.
		"-S%s: task cannot run it: it is not UTF-8 in the encoding of this"
		. " locale, and Taskfile.yml is UTF-8"),
		$name));
	$c;
}

sub _list { '[' . join(', ', map { _qq_yaml($_) } @_) . ']'; }

sub _text
{
	my ($class, $plan) = @_;
	# One rule for each name of a selected goal (see goal_rules).
	my @goal = RdKw::WwW::SiteConf::Builder::goal_rules($plan);
	my $opt = $plan->{opt};
	my %marker = map { $_->{marker} => 1 } @{ $plan->{dirs} };
	# (with -Smkpath=1, each task makes its directory, and there are no
	# markers to make)
	my $mkpath = $opt && $opt->{mkpath} ? 1 : 0;
	my $method = _parse_method($opt);
	my $digest = ($method eq 'none') ? undef : _parse_label_digest($opt);
	# The task of a file that is not a marker.  Task names a checksum
	# after the label of its task, but a timestamp after the task itself.
	my $file_task = sub {
		my ($name) = @_;
		($method eq 'timestamp') ? 'file:' . $digest->($name) : _file_task($name);
	};
	my @dirs = $mkpath ? () : @{ $plan->{dirs} };
	my %made = map { $_ => 1 } (map { $plan->{node}->{$_}->{bpath} } @{ $plan->{order} }),
		map { $_->{marker} } @dirs;
	my %cmd = (
		mkdir => _cmd($opt, 'cmd.mkdir' => q(mkdir --)),
		mkdir_p => _cmd($opt, 'cmd.mkdir_p' => q(mkdir -p --)),
		rm => _cmd($opt, 'cmd.rm_f' => q(rm -f --)),
		touch => _cmd($opt, 'cmd.touch' => q(touch --)),
		sh => _cmd($opt, sh => RdKw::WwW::SiteConf::Builder::default_sh()),
	);

	my $out = "#\n# Taskfile.yml!\n" . RdKw::WwW::SiteConf::Builder::header_comment($plan) . "#\n";
	utf8::upgrade($out);
	$out .= qq(version: "3"\nrun: "once"\n\ntasks:);
	my $tasks = '';

	my $first = 1;
	for my $goal (@goal) {
		my $name = _name($goal->{name}, 1);
		$tasks .= "\n  " . _qq_yaml(_task_name($name, $first)) . ":\n";
		$tasks .= qq(    aliases: ["default"]\n) if $first && $name ne 'default';
		$tasks .= "    deps: " . _list(map { $file_task->(_name($plan->{node}->{$_}->{bpath})) }
			@{ $goal->{files} }) . "\n";
		$first = 0;
	}

	my $max = RdKw::WwW::SiteConf::Builder::parse_arg_max($opt);
	for my $rule (@{ $plan->{clean} }) {
		$tasks .= "\n  " . _qq_yaml(_task_name(_name($rule->{name}, 1))) . ":\n    cmds:\n";
		# So many files go on several lines (0: one line)
		my @file = map { _quote(_name($_)) } @{ $rule->{files} };
		while (@file) {
			my $line = shift @file;
			$line .= ' ' . shift @file
				while @file and (!$max || length($line) + 1 + length($file[0]) <= $max);
			$tasks .= "      - " . _qq_yaml(_template("$cmd{rm} $line")) . "\n";
		}
	}

	# A task for each directory marker.  Its status is `[ -e marker ]',
	# and its commands create the directory and then the marker.
	for my $dir (@dirs) {
		my $m = _name($dir->{marker});
		my $d = _quote(_name($dir->{dir}));
		$tasks .= "\n  " . _qq_yaml(_file_task($m)) . ":\n";
		$tasks .= "    deps: " . _list(map { _file_task(_name($_)) } @{ $dir->{deps} }) . "\n"
			if @{ $dir->{deps} };
		$tasks .= "    status: " . _list(_template("[ -e " . _operand($m) . " ]")) . "\n    cmds:\n";
		$tasks .= "      - " . _qq_yaml(_template($_)) . "\n"
			for "[ -d $d ] || $cmd{mkdir} $d", "$cmd{touch} " . _quote($m);
	}

	for my $file (@{ $plan->{order} }) {
		my $node = $plan->{node}->{$file};
		my $target = _name($node->{bpath});
		my @need = grep { !$marker{$_} } @{ $node->{deps} };
		# (a marker has only to be there: it is a dep, and never newer)
		my @mark = grep { $marker{$_} && $made{$_} } @{ $node->{deps} };
		# Each command runs in sh -c, and _qq_yaml escapes a line
		# terminator that an expansion brings into it.
		my @cmd = RdKw::WwW::SiteConf::Builder::recipe_to_shell($node->{recipe});
		@cmd or die _status 0, tagmsg(E => diag(__("%#q: no recipe to make it"), $file));

		$tasks .= "\n  " . _qq_yaml($file_task->($target)) . ":\n";
		my @dep = ((map { $file_task->(_name($_)) } grep { $made{$_} } @need),
			(map { _file_task(_name($_)) } @mark));
		$tasks .= "    deps: " . _list(@dep) . "\n" if @dep;
		# Up to date if it is there, and nothing it needs is newer, which
		# Task finds from the sources if there is a method
		my $t = _operand($target);
		my @source = ($method eq 'none') ? () : @need;
		my @older = ($method eq 'none') ? @need : ();
		$tasks .= "    label: "
			. _qq_yaml(($method eq 'checksum') ? $digest->($target) : _file_task($target)) . "\n"
			if @source || $method eq 'timestamp';
		$tasks .= "    method: " . _qq_yaml($method) . "\n"
			. "    sources: " . _list(map { _template(_glob_quote(_name($_))) } @source) . "\n"
			if @source;
		$tasks .= "    status: " . _list(map { _template($_) } "[ -e $t ]",
			map { "[ ! " . _operand(_name($_)) . " -nt $t ]" } @older) . "\n    cmds:\n";
		my ($dir) = $target =~ m{\A(.*)/};
		$tasks .= "      - " . _qq_yaml(_template("$cmd{mkdir_p} " . _quote($dir))) . "\n"
			if $mkpath and defined $dir;
		for (@cmd) {
			my ($prefix, $line) = @$_;
			my $text = _decode_utf8($line);
			defined $text or die _status 0, tagmsg(E => diag(__(
				"%#q: task cannot run its recipe: it is not UTF-8, and"
				. " Taskfile.yml is UTF-8"),
				$file));
			# (Task's own shell does not take `cd --')
			$text = _qq_yaml(_template("$cmd{sh} -c " . _quote($text)));
			$tasks .= ($prefix =~ /-/) ? <<IGN : "      - $text\n";
      - cmd: $text
        ignore_error: true
IGN
		}
	}
	$out .= length $tasks ? "$tasks" : " {}\n";
	utf8::encode($out);
	$out;
}

1;

=head1 SEE ALSO

L<RdKw::WwW::SiteConf::Builder>, L<RdKw::WwW::SiteConf/generate>.

=cut
