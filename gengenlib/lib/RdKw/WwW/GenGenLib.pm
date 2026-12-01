package RdKw::WwW::GenGenLib;

use 5.008;
use strict;
use warnings;

use version;
our $VERSION = '0.01_00';
$VERSION = version->parse( $VERSION );

use Exporter ();
our @ISA = qw( Exporter );

=head1 NAME

WwW::GenGenLib - general-purpose generation utilities

=head1 SYNOPSIS

    use RdKw::WwW::GenGenLib qw( load_state );

    my %S = load_state($B);        # ${B}/MY/{config,option}.mk
    my $D = $S{config};
    my $O = $S{option};

=head1 DESCRIPTION

This module has been stripped down to the core of the build
system and now operates without web-specific libraries (i.e.,
L<URI> and L<URI::Escape>).  For the web-specific parts see
L<RdKw::WwW::GenLib>.

File names are character strings, encoded for system calls using
L<RdKw::I18N::CodeSets/filesys>.  File contents are always UTF-8.

Errors use translations from the C<siteconf> text domain when
L<RdKw::WwW::SiteConf::L10N> provides the catalog location and
L<Locale::Messages> can read a matching translation.  Otherwise,
they use the original message IDs.  Diagnostic display follows
C<< RdKw::I18N::CodeSets->locale >>; for example:

    local $RdKw::I18N::CodeSets::LOCALE
        = RdKw::I18N::CodeSets->new(diag => 'ascii');

=cut

use Encode ();
use File::Basename qw( basename dirname );
use File::Compare ();
use File::Path ();
use File::Spec;
use File::Temp ();
use IO::Handle ();

# Whether File::Temp::tempfile takes PERMS (see write_file)
use constant HAS_PERMS => eval { File::Temp->VERSION('0.2310'); 1; };

# Import locale and set up gettext.
use RdKw::I18N::CodeSets qw( MAX_RUNE );
use RdKw::I18N::CodeSets::Functions qw( diag tagmsg to_env to_fs );
use RdKw::L10N::TextDomain ':module' => 'RdKw::WwW::SiteConf::L10N';

sub _status { $! = 0; $? = shift; @_; }

our @EXPORT_OK = qw(
	read_make write_make write_file load_vars load_opts
	parse_opts write_mdir
	read_deps norm_deps norm_dep subs_deps subs_dep
	escape_vars escape_var
	escape_deps escape_dep
	unescape_vars unescape_var
	scan_string
	unescape_deps unescape_deps
	split_dep walk_deps follow_ok
	enroot uproot
	read_manifest
);

# POSIX white space since [[:space:]] is too broad.
# (This is the same character set used in SiteConf.pm)
my $SP = '\t\n\cK\f\r ';

=head1 ROUTINES

=over

=item B<read_make> I<file>[, B<prog> => 'read_make']

This reads user-configured F<MY/*.mk> files.
They're kind of like DOS-INI / GNU libconfini, but
well... dumber.  Namely, there is no line continuation,
and whitespaces are heartlessly stripped.  And
certainly no comments but whole lines.  We also want to
see C<=>, which is admittedly unnecessary, but
that's what we call ourselves: read L<make(1)>-like
declarations.  Helps keep the mind sane. ;D

A value escapes characters that cannot appear literally, using header syntax:
C<${U+0020}> is a space and C<${$}> a C<$> (see L</unescape_vars>).

A value of exactly C<${.UNDEF}> is undef.  C<${.UNDEF}> anywhere
else in a value is an error.

Errors are prefixed with B<prog>, else C<'read_make'>.
The B<prog> option and escaped values were added in 0.0100.

=cut

{
	my $nil = {};

	sub _getkwds
	{
		my ($args) = @_;
		@$args && ref($args->[-1]) eq 'HASH' ? pop @$args : $nil;
	}

	sub _getprog
	{
		my ($kwds, $default) = @_;
		exists $kwds->{prog} ? $kwds->{prog} : $default;
	}
}

sub read_make
{
	local ($_, $.);
	my ($file, %opt) = @_;
	my $prog = _getprog(\%opt, 'read_make');
	my $kwds = { prog => $prog };

	open my $fh, '<', to_fs($file, $kwds)
		or die tagmsg($prog => diag(__(
			"cannot open file %q: %m"), $file));
	binmode $fh, ':encoding(UTF-8)';

	my %O;
	while (<$fh>) {
		next if /^\s*#/ or /^\s*$/;
		my ($k, $v) = split /=/, $_, 2;
		defined $v or die _status 0, tagmsg($prog => diag(__(
			"%#q line %d: missing `='"), $file, $.));
		$k =~ s/^[$SP]+|[$SP]+$//g;
		$v =~ s/^[$SP]+|[$SP]+$//g;
		if ($v eq '${.UNDEF}') {
			$O{$k} = undef;
			next;
		}
		$O{$k} = unescape_vars($v, $kwds);
	}

	close $fh;
	%O;
}

=item B<write_make> I<file>, I<\%vars>[, B<prog> => 'write_make']

The reverse of L</read_make>, through L</write_file>.  Keys are
sorted by length, then alphabetically.  Values are escaped by
L</escape_vars>, and an undef value is written C<${.UNDEF}>.

Errors are prefixed with B<prog>, else C<'write_make'>.
The B<prog> option and escaped values were added in 0.0100.

=cut

sub write_make
{
	my ($file, $H, %opt) = @_;
	my $prog = _getprog(\%opt, 'write_make');
	# Quote with $cs->diag in case $prog contains
	# a newline, and breaks the whole file for us.
	my $text = "";
	foreach my $k (sort { length($a) <=> length($b) || $a cmp $b } keys %$H) {
		$k =~ /\A[^\s=#]+\z/ or die _status 0, tagmsg(
			# HEY!  The variable name is name because it
			# contains whitespace or a make metacharacter.
			$prog => diag(__("bad name: %q"), $k));
		my $s = defined $H->{$k} ? escape_vars($H->{$k}) : '${.UNDEF}';
		$text .= "$k=\t" . $s . "\n";  # no $opt
	}
	write_file($file, $text, prog => $prog);
}

=item B<escape_vars> I<value>, ...

=item B<escape_var> I<value>

I<value> as one line of a F<MY/*.mk> file can hold it, which is as it is
but for what a line, a shell reading it, or a person reading it could
take for something else.  A character that is a control, a format
character (a zero-width joiner, a bidirectional override), a private use
or surrogate code point, or any white space (even a no-break space)
is C<${U+XXXX}>, and so is a space at either end of the value or next to
another space.  A space with something else on both sides is just a space,
and every other character, including those of any script, is itself.
A C<$> is C<${$}> if a C<{> comes next, so that it cannot be taken for the
start of an escape; any other C<$> is just a C<$>.

This is much less than what L</escape_deps> does, which escapes whatever
means something to make, a shell or a header, because a file made for
L</read_make> (and a shell loop that reads a line at a time) does not
need those extra escapes.  Names are never escaped.

Added in 0.0100.  EXPERIMENTAL.

=cut

sub escape_vars
{
	my $opt = _getkwds(\@_);
	wantarray ? map { escape_var($_, %$opt) } @_ : escape_var($_[0], %$opt);
}

sub escape_var
{
	my ($v) = @_;
	return undef unless defined $v;
	my $n = length $v;
	my $out = '';
	for my $i (0 .. $n - 1) {
		my $c = substr $v, $i, 1;
		if ($c eq ' ') {
			$out .= $i > 0
				&& $i < $n - 1
				&& substr($v, $i - 1, 1) ne ' '
				&& substr($v, $i + 1, 1) ne ' '
				? ' ' : '${U+0020}';
		} elsif ($c eq '$') {
			$out .= substr($v, $i + 1, 1) eq '{' ? '${$}' : '$';
		} elsif ($c =~ /[\p{Cc}\p{Cf}\p{Cs}\p{Co}\p{Z}]/) {
			$out .= sprintf '${U+%04X}', ord $c;
		} else {
			$out .= $c;
		}
	}
	$out;
}

=item B<unescape_vars> I<text>, ...

=item B<unescape_var> I<text>

The inverse of L</escape_vars>: C<${U+XXXX}> (one to eight hexadecimal
digits, and C<u+> will do) is the character of that code point, and
C<${$}> is a C<$>.  Anything else, a C<$> that comes before a C<{>
included, is itself.

Added in 0.0100.

=cut

sub unescape_vars
{
	# Ignore up to one trailing HASH.  (See escape_vars)
	my $opt = _getkwds(\@_);
	wantarray ? map { unescape_var($_, %$opt) } @_ : unescape_var($_[0], %$opt);
}

sub unescape_var
{
	my ($text, %opt) = @_;
	my $prog = _getprog(\%opt, 'unescape_vars');
	$text =~ s{\$\{(?:(\$)|[Uu]\+([0-9A-Fa-f]{1,8})|"((?:[^"\\]|\\.)*)")\}}{
		my $all = $&;
		if (defined $1) {
			'$';
		}
		elsif (defined $2) {
			my $cp = hex $2;
			$cp <= MAX_RUNE() or
				die _status 0, tagmsg($prog => diag("%q: %s", $all, __('bad rune')));
			chr $cp;
		}
		else {
			my $s = _decode_string($3);
			defined $s ? $s : $all;
		}
	}gesx;
	$text;
}

=item B<scan_string> I<text>[, B<prog> => 'scan_string']

If I<text> starts with a string literal, return its characters and what
follows its closing quote; else return nothing.  A string is in double
quotes, and a backslash begins one of these:

    \a \b \t \n \v \f \r \e   the control characters of C
    \s                        a space
    \x{hex}                   a code point (1 to 8 hex digits)
    \\ \"                     a backslash, a double quote

Anything else after a backslash, a code point above U+10FFFF, and a
string that is not closed are errors.  Nothing else is special in
there, so C<$> and C<}> are as they are.

A string uses the syntax C<${"...">C<}> in a value or a name, where it is the
same as C<${U+...}> for each of its characters, or the C<"..."> alone,
where the caller enables string literals.  L</unescape_vars> and L</norm_deps>
read C<${"...">C<}>; a string that is malformed is left as it is by
the former.  The code point of C<\x{...}> may be written
C<\x{3b1}> as well as C<\x{03B1}>.

Added in 0.0100.

=cut

my %ESCAPE = (
	a => "\a", b => "\b", t => "\t", n => "\n", v => "\cK", f => "\f",
	r => "\r", e => "\e", s => ' ', '\\' => '\\', '"' => '"',
);

sub _decode_string
{
	my ($body) = @_;
	eval { $body =~ s{\\(?:x\{([0-9A-Fa-f]{1,8})\}|(.))}{
		if (defined $1) {
			my $cp = hex $1;
			$cp <= MAX_RUNE()
				? chr $cp
				: die diag(__('bad rune: %s'),
					diag('U+%04X', $cp)) . "\n";
		}
		else {
			$ESCAPE{$2}
				? $ESCAPE{$2}
				: die diag(__('bad escape: %s'),
					diag('%#Q', $2)) . "\n";
		}
	}gesx; };
	$@ ? return : $body;
}

sub scan_string
{
	my ($text, %opt) = @_;
	my $prog = _getprog(\%opt, 'scan_string');
	$text =~ /\A"/ or return;
	$text =~ /\A"((?:[^"\\]|\\.)*)"/s or die _status 0, tagmsg(
		$prog => diag(__("unterminated string: %q"), $text));
	my ($body, $end) = ($1, $+[0]);
	defined (my $s = _decode_string($body))
		or die _status 0, tagmsg($prog =>
			diag("%q: %s", $body, $@));
	($s, substr($text, $end));
}

=item B<write_file> I<file>, I<text>[, B<prog> => I<prog>, B<encoding> => "UTF-8", B<mode> => 0666, B<raw> => 1]

Replace I<file> with I<text> (characters, written as UTF-8) -- but
only if that would change its content or its mode.  Preserving the
mtime means a reconfiguration that changes nothing will not rebuild
the world.
Return 2 if the file is created, 1 if updated, and 0 if not modified.

The B<encoding> option sets the Perl IO layer to that encoding.
The B<mode> option sets the file mode via L<perlfunc/chmod>,
after applying the current process's umask.  For File::Temp 0.2310
or newer, this is passed to L<perlfunc/sysopen> directly.  A file
with the same content but another mode is replaced too.

With B<raw> => 1, I<text> is bytes.  They are written as they are.
Use this for a Makefile: its names are encoded by
L<RdKw::I18N::CodeSets/to_fs>, and make reads them as bytes.

This function is not compatible with the original B<update_file>
in genlib 0.0000; use
C<< $r > 1 ? 'created' : $r ? 'updated' : 'unchanged' >>.

The B<prog>, B<raw>, and B<encoding> options were added in 0.0100.

=cut

sub write_file
{
	my ($file, $text, %opt) = @_;

	my $prog = _getprog(\%opt, 'write_file');
	defined $opt{encoding} or $opt{encoding} = "UTF-8";
	my $mode = defined $opt{mode} ? $opt{mode} : 0666;
	my $layer = $opt{raw} ? ':raw' : ":encoding($opt{encoding})";

	# The temporary file is in the same directory, so that we are
	# not crossing file systems, thus rename remains atomic.  Also,
	# since we deal now with redo *.do files (whose file names are
	# beyond our control), we generate a unique file name with
	# File::Temp::tempfile since a fixed prefix does not suffice.
	my $dir = dirname($file);
	my $file_fs = to_fs($file, { prog => $prog });
	my $dir_fs = to_fs($dir, { prog => $prog });
	# The template is ASCII, so the name is the same in bytes; but it
	# must be bytes, or perl would upgrade $dir_fs when it joins them.
	(my $template = '.' . basename($file)) =~ tr/A-Za-z0-9._-/_/c;
	utf8::downgrade($template);
	# File::Temp makes the file 0600.  A file we write should have the
	# mode that open() gives it: 0666 less the umask.  File::Temp 0.2310
	# and later take PERMS, which goes to sysopen (and so the umask
	# applies); before that, we chmod it later ourselves (which, by the
	# way, is the same solution given in RT#82516: <https://rt.cpan.org
	# /Public/Bug/Display.html?id=82516>)
	my ($fh, $tmp_fs) = eval {
		File::Temp::tempfile("$template.XXXXXXXX",
			DIR => $dir_fs,
			(HAS_PERMS() ? (PERMS => $mode) : ()),
			UNLINK => 0) }
		or die tagmsg($prog => diag(__(
			"cannot create file %q: %m"),
			File::Spec->catfile($dir, "$template.XXXXXXXX")));
	my $tmp = File::Spec->catfile($dir, basename($tmp_fs));
	my $fail = sub {
		my $msg = diag(@_);
		{
			local $!;
			close $fh;
			unlink $tmp_fs;
		}
		die tagmsg($prog => $msg);
	};
	chmod $mode & ~umask, $tmp_fs
		or $fail->(__("cannot chmod file %q: %m"), $tmp)
		unless HAS_PERMS();
	binmode $fh, $layer
		or $fail->(__("cannot write file %q: %m"), $tmp);
	print $fh $text
		or $fail->(__("cannot write file %q: %m"), $tmp);
	close $fh
		or $fail->(__("cannot write file %q: %m"), $tmp);

	my $exists = -e $file_fs;
	# The modes come from fresh stat calls on both files, so the mode
	# that the umask left on the temporary file is what is compared.
	if ($exists && File::Compare::compare($tmp_fs, $file_fs) == 0
		&& _file_mode($tmp_fs) == _file_mode($file_fs))
	{
		unlink $tmp_fs;
		return 0;  # numeric falsehood, so `>' isn't upset
	}
	rename $tmp_fs, $file_fs
		or $fail->(__("cannot rename %q to %q: %m"), $tmp, $file);
	$exists ? 1 : 2;
}

# The permission bits of a file, or -1 if stat fails.
sub _file_mode
{
	my @st = stat $_[0];
	@st ? $st[2] & 07777 : -1;
}

=item B<load_vars> I<B>[, B<prog> => 'load_vars', B<pick> => [...], B<optional> => 0, B<nullable> => 0 ]

=item B<load_opts> I<B>[, B<prog> => 'load_opts', B<pick> => [...], B<optional> => 0, B<nullable> => 0 ]

Read F<${B}/MY/config.mk> and F<${B}/MY/option.mk> respectively.
Dies kindly if you have not configured.

If B<pick> is specified, boldly peer under F<${B}/MY/var> and
F<${B}/MY/opt> first and grabbing what is there.  You must
enumerate all leaf nodes explicitly; no wildcards.  The nodes
you enumerate will be all you got, even if the C<*.mk> files
are used as a fallback.

B<optional> and B<nullable> are policies regarding the permitted
state of each variable's value: the former relaxes existence, and
the latter relaxes undef.  The default for both is 0 (deny all
missing and undefined variables).

Added in 0.0100.

=cut

BEGIN {
	foreach my $spec (
		[ vars => ('config.mk', 'var',
			N__("missing variable %q"),
			N__("undefined variable %q"),
			) ],
		[ opts => ('option.mk', 'opt', 'option',
			N__("missing option %q"),
			N__("undefined option %q"),
			) ],
	) {
		my ($what, $make, $mdir, @mesg) = @$spec;
		no strict 'refs';
		*{"load_$what"} = sub {
			my ($Bdir, %opt) = @_;
			my $prog = _getprog(\%opt, "load_$what");
			# TODO: look in mdir first (read first; policy later.)
			my $file = File::Spec->canonpath(File::Spec->catfile($Bdir, "MY/$make"));
			unless (-f to_fs($file, { prog => $prog })) {
				die _status 0, tagmsg($prog => diag(__(
				# HEY!  Keep a winky face in the translation ;)
				# This message is likely to get seen by newbies,
				# so we want to keep it fun.
				"You have not configured! (no %q)\n"
				. "You should ./configure first. ;)"),
				$file));
			}
			my %vars = read_make($file, prog => $prog);
			return %vars unless $opt{pick};
			# TODO: optional and nullable may be arrays.
			my %pick;
			foreach (@{ $opt{pick} }) {
				exists $vars{$_} || $opt{optional}
					or die _status 0, tagmsg($prog => diag(__(
						$mesg[0]),
						$_));
				defined $vars{$_} || $opt{nullable}
					or die _status 0, tagmsg($prog => diag(__(
						$mesg[1]),
						$_));
				$pick{$_} = $vars{$_};
			}
			%pick;
		};
	}
}

=item B<parse_opts> I<O>, I<Ok>, I<arg>[, I<name>, I<Od>, I<OK>, B<prog> => 'parse_opts', B<closed> => 0, B<spec> => \%S]

Parse a single option argument and updates the
option hash I<O> with the option sidecar I<Ok>.

Optionally, the option name with I<name>; option
defaults with I<Od> (as a read-only allowlist);
and sidecar defaults I<OK>.

If B<closed>, new keys not found in I<OK> may not
be added.  The default is not B<closed>, meaning
new keys may materialize freely.

B<spec> is an optional hash reference to store
the canonical command-line specifications, for
display purposes.

=cut

sub parse_opts
{
	my ($O, $Ok, $arg, $flag, $Od, %opt) = @_;
	my $prog = _getprog(\%opt, 'parse_opts');
	my $me = defined $flag ? "-$flag" : undef;
	$Od or $Od = { map {( $_ => undef )} keys %$O };

	my ($name, $val) = length $arg ? split(/=/, $arg, 2) : ('');
	my ($key, $mod) = ($name =~ /\A(\w+(?:[.\/]\w+)*|)([@!~]?)\z/)
		or die _status 0, tagmsg($prog => tagmsg($me => diag(__(
			"bad name: %q"), $name)));
	# Canonical hash map key delimiter is `/'
	$key =~ tr|.|/|;
	# Canonical command-line delimiter is `.'
	(my $ckey = $key) =~ tr|/|.|;

	if (!defined $val) {
		# In the absence of `=', exactly one of
		# $O and $Ok is mutated depending on the
		# modifier's presence: branch accordingly.
		goto CHMOD if $mod;
		_o_reset($O, $Od, $key, _o_kids($key, $O));
		_o_write($opt{spec}, $key, 1) if $opt{spec};
		return;
	}
	foreach (_o_parents($key), _o_kids($key, $O, $Od)) {
		defined $O->{$_} and
			die _status 0, tagmsg($prog => tagmsg($me => diag(__(
				"%q conflicts with defined name %q"),
				$key, $_)));
		delete $O->{$_};
		exists $Od->{$_} and
			die _status 0, tagmsg($prog => tagmsg($me => diag(__(
				"%q conflicts with reserved name %q"),
				$key, $_)));
	}
	if ($opt{closed} && !exists $Od->{$key}) {
		die _status 0, tagmsg($prog => tagmsg($me => diag(__(
			"illegal name: %q"), $key)));
	}
	$O->{$key} = $val;
	_o_write($opt{spec}, $key, 1, $val) if $opt{spec};
	return unless $mod;
CHMOD:
	if ($mod eq '@') {
		$val = 1;
		$Ok->{$key} = 1;
	} elsif ($mod eq '!') {
		$val = 0;
		$Ok->{$key} = 0;
	} else {
		$val = undef;
		_o_reset($Ok, {}, $key);
	}
	_o_reset($Ok, {}, _o_kids($key, $Ok));
	_o_write($opt{spec}, $key, 0, $val) if $opt{spec};
	return;
}

sub _o_parents
{
	my ($name) = @_;
	my @parents;
	while ($name =~ s/\/[^\/]+\z//) {
		push @parents, $name;
	}
	push @parents, '' unless $name eq '';
	@parents;
}

sub _o_kids
{
	my $name = shift;
	my %once;
	if (length $name) {
		# Help keep %once small!
		grep { /\A\Q$name\E\// && !$once{$_}++ } map { keys %$_ } @_;
	} else {
		# Everything excluding the root node.
		grep { length && !$once{$_}++ } map { keys %$_ } @_;
	}
}

sub _o_reset
{
	my ($O, $Od, $key) = splice @_, 0, 2;
	foreach (@_) {
		exists $Od->{$_} ? $O->{$_} = $Od->{$_} : delete $O->{$_};
	}
}

sub _o_write
{
	my ($ocmd, $key, $ind, $val) = @_;
	$ocmd->{$key} ||= [undef, undef];
	$ocmd->{$key}[$ind] = $val;
	foreach (_o_kids($key, $ocmd)) {
		if ($ocmd->{$_}) {
			undef $ocmd->{$_}[$ind];
			grep { defined } @{$ocmd->{$_}} or delete $ocmd->{$_};
		}
	}
}

=item B<write_mdir> I<md>, I<mf>, I<O>, I<oO>, I<Ok>, I<OK>[, B<prog> => 'write_mdir', B<publish> => \&publish ]

Materialize defined options selected by the sidecar policy.  Overrides
in I<Ok> take precedence over defaults in I<OK>, including inherited
policies.  Values are encoded in the environment encoding, with a
trailing LF.  An unencodable value is represented by an empty file.

I<oO> is the previous configuration.  A sibling F<mdir.pending> file
records the union of potentially materialized names before any sidecar
is changed.  A subsequent call can recover from an interrupted call
without walking the directory.  The caller must serialize writers and
retain the previous configuration until this function has recorded it.
The optional B<publish> callback publishes the new configuration after
the journal is written and before sidecars are changed.  This is not a
power-loss durability guarantee.

=cut

sub _o_keep
{
	my ($key, @maps) = @_;
	foreach my $map (@maps) {
		foreach ($key, _o_parents($key)) {
			return $map->{$_} if exists $map->{$_};
		}
	}
	0;
}

sub write_mdir
{
	my ($md, $mf, $O, $oO, $Ok, $OK, %opt) = @_;
	my $prog = _getprog(\%opt, 'write_mdir');
	my $kwds = { prog => $prog };

	my $journal = "$md.old";
	my $jfs = to_fs($journal, $kwds);
	my %pending = -e $jfs ? read_make($journal, prog => $prog) : ();
	my %all = map { $_ => 1 } keys %pending, keys %$O, keys %$oO;
	my (%paths, %want);
	foreach my $key (keys %all) {
		$key =~ /\A\w+(?:\/\w+)*\z/ or die tagmsg($prog => diag(__(
			"bad name: %q"), $key));
		$paths{$key} = to_fs(File::Spec->catfile($md, split('/', $key)), $kwds);
		exists $O->{$key} && _o_keep($key, $Ok, $OK) or next;
		my $value = defined $O->{$key} ? "$O->{$key}\n" : "";
		$want{$key} = to_env($value);
	}
	write_make($journal, \%all, prog => $prog);

	# Publish the manifest (*.mk).
	write_make($mf, $O, prog => $prog);

	# Remove obsolete leaves before creating new ones:
	# a former leaf may now be a directory, or vice versa.
	foreach my $key (sort { length($b) <=> length($a) || $a cmp $b } keys %all) {
		next if exists $want{$key};
		my $path = $paths{$key};
		unless (-d $path && !-l $path) {
			if (unlink $path) {
				$opt{report}->($key, -1) if $opt{report};
			} else {
				$!{ENOENT} || $!{ENOTDIR}
					or die tagmsg($prog => diag(__(
					"cannot remove %q: %m"), $path));
			}
		}
		foreach my $parent ($key, _o_parents($key)) {
			my $dir = File::Spec->catdir($md, split('/', $parent));
			my $dir_fs = to_fs($dir, $kwds);
			-d $dir_fs && !-l $dir_fs or next;
			if (rmdir $dir_fs) {
				$opt{report}->("$key/", -1) if $opt{report};
			} else {
				$!{ENOTEMPTY} || $!{EEXIST} || $!{ENOENT}
					or die tagmsg($prog => diag(__(
					"cannot remove %q: %m"), $dir));
			}
		}
	}
	foreach my $key (sort keys %want) {
		my $dir_fs = dirname($paths{$key});
		File::Path::make_path($dir_fs, { error => \my $err });
		foreach (@$err) {
			my (undef, $why) = %$_;
			my $dir = RdKw::I18N::CodeSets->locale->un_fs($dir_fs);
			die _status 0, tagmsg($prog => diag(__(
				# HEY!  %s is the system error message.
				"cannot create directory %q: %s"), $dir, $why));
		}
		my $res = write_file($paths{$key}, $want{$key}, raw => 1, prog => $prog);
		$opt{report}->($key, $res) if $opt{report};
	}
	unlink $jfs or die tagmsg($prog => diag(__("cannot remove %q: %m"), $journal));
	return;
}

=item B<read_deps> I<file>[, B<forgive_missing> => 0, B<prog> => 'read_deps', B<lines> => \%lines, B<sniff> => 31]

This is an ambitious one.  Essentially, we're trying
to propose a framework for a lean, but robust build
dependency specification.  This function itself doesn't
do much, but it reads/parses outgoing edges of what's
conceptually a I<dependency graph>.  Here's how.

=over

=item *

We have the reflexive node name called C<HAVE>.
This is a unique value; you cannot be Heisenberg.

=item *

Dependency C<NEED> is just normal dependency.
Its absence would cause any attempts at building
the target explode on the spot.  Such fellas are
called hard-dependency retronymically due to...

=item *

Soft-dependency C<WANT> conceptually means that the
transformation rule responsible for producing some
target from this node I<can> utilize this resource
but will degrade accordingly if it is absent.  In
practice, soft-dependencies are checked at configuration
time, and if it is missing, it is removed from the
dependency list, optionally emitting a warning.

=item *

C<JUST-NEED> and C<JUST-WANT> are the same two, but what they name
is only a name: its own header is not read, and what it declares
is not followed.  They are for files that are not text (for example,
a serialized binary file), or whose header is none of our business.
C<JUST> is an alias for C<JUST-NEED>.
Added in 0.0100.

=item *

C<PATH> takes one name, as C<HAVE> does, and is returned the same
way (a string, not a list).  More than one is an error.

=back

This function returns a hash map.  So:

   [%#
   # HAVE: ethan
   # WANT: art music
   # WANT: 2-draw
   # NEED: puterz!!!
   -%]
   # WANT: jork-off :,<

becomes

   (
      HAVE => "ethan",
      WANT => [ "art", "music", "2-draw" ],
      NEED => [ "puterz!!!" ],
   )

The header is found within the first few lines, and ends at the
first line that is not another header line.  For this reason,
you won't see my evil desires following the TT2 closing tag...

A header line is a comment (in any of the styles listed in the
source, after nothing but blanks and punctuation, as in C<[%- # NEED: ...>),
blanks, a field name and a colon.  A comment after code, as in
C<x = 1  # NEED: ...>, is not a header line.  The fields are C<HAVE>, C<PATH>, C<NEED>, C<WANT>,
C<JUST-NEED> (or C<JUST>) and C<JUST-WANT>, in capitals; a field of any other name (C<USE:>, C<vim:>, C<Have:>)
is someone else's, and is skipped: it neither ends the header nor
begins one.  The names a field lists are separated by blanks (spaces
and tabs) and by nothing else, so a no-break space is part of a name.
A line with C<${"> may have a string, C<${"...">C<}>, in a name, with
blanks and colons in it: C<NEED: ${"two words"}> is one name.  Names
end at the end of the line, or at a colon (touching the last
name or not), as a vim modeline does; what follows is not read.
That is what makes a block comment work:

   <!-- NEED: to-get-some-sleep: -->
   /*** WANT: evil${U+0020}file: ***/
   [%# HAVE: ${a}/abc :  # and anything else at all -%]

and so a colon in a name is C<${U+003A}> (see L</escape_deps>).

The names undergo no parameter expansions.  So:

   # HAVE: ${a}/index.html
   # JUST: ${B}/${b}/style.css

becomes

   (
     HAVE => '${a}/index.html',
     'JUST-NEED' => [ '${B}/${b}/style.css' ],
   )

But you may use L</norm_deps> and L</subs_deps> to
interpret those.

The scan for header goes on for a while (see B<sniff> below)
but stops at the first line that is malformed UTF-8.
This means that B<read_deps> is safe to call on binary
files.  (Prior to 0.0001, B<read_deps> would choke on
malformed UTF-8.)

I<file> is a character string (see L</DESCRIPTION>);
one that cannot be encoded for the file system is an error,
forgiven or not.

B<forgive_missing> is an optional boolean that decides
whether a file that cannot be opened to begin with can
be forgiven.  Defaults to 0 (false; do not forgive).

B<lines> is an optional reference to a hash, which is filled with
the line numbers of what is read, in the shape of the result: a
number for C<HAVE>, and for each other field a list as long as its
names, the line of each.  For example, a C<NEED> of two names on
line 3 and one on line 4 gives C<< NEED => [3, 3, 4] >>.  What it
held before is gone.

B<sniff> is the number of lines that may come before a header.
A header that begins on line B<sniff> + 1 or earlier is read; after
that, the scan gives up.  A header that has begun is read to its end,
however long.  Defaults to 31, so a header may begin as late as line
32.  A B<sniff> of 0 has no limit.

The B<forgive_missing> option was added in 0.0002.
The B<prog>, B<lines>, and B<sniff> options were added in 0.0100.

=cut

# A header line, as read_deps sees it: a comment, then a field
# name and a colon.  What other tools put in their headers looks like
# this too, and should, so that the one does not end the other's.
my $header_field = qr{
	\A
	(?:
	# BASIC and MS-DOS batch script REM...
	[ \t]*			# leading whitespace only
	(?: [0-9]+ [ \t]+ )?	# optional BASIC line number + mandatory space
	(?:
	\@? (?i:rem)		# REM (optional @ for batch)
	| '			# GW-BASIC
	) |
	# Other non-punct comment labels.
	[ \t]*
	(?:
	| NB\.			# J
	| BTW			# LOLCODE
	) |
	# ... everybody else.
	[\t !-/:-\@\[-`\{-~]*?	# Only blanks and ASCII punctuation
				# come before the comment, as in `[%- #'.
				# Code does not, so `x = 1  # NEED: ...'
				# is not a header line.  The \{ keeps the
				# qr{} balanced.
				#
				# The first comment that works is the one,
				# so we're not chasing the comments after
				# this comment.
	(?:
		\#		# UNIX sh, scripting languages
	|	;		# BIND zone, DOS-INI, Lisp, ledger
	|	\*		# C89/ANSI/K&R /* ... */
	|	//		# C++, Java, C99 line-comment
	|	--		# lua, SQL (also covers SGML!)
	|	"		# pre-Vim9 Vimscript (and roff .\")
	|	'		# BASIC; and Spin (documentation comments)
	|	%		# TeX, lilypond
	|	::		# DOS batch, the empty label?
				# This one is powerful beyond DOS,
		# actually, since you can end with the same sequence at the
		# end; so this gives you symmetry on even the esoteric block
		# comments not listed here!  e.g.:
		#
		#    {-:: HAVE: file.hs  ::-}     Haskell
		#    #=:: HAVE: file.jl  ::=#     Julia
		#    #|:: HAVE: file.scm ::|#     Scheme
		#
		# (Of course, you could also just use the line comment
		# syntax in those respective languages. ;)
	|	!		# Fortran 90 (no fixed-form C, sorry :c)
	|	\@		# 32-bit ARM assembly
	|	\+		# D (via /+ ... +/)
	|	\\		# Forth
	|	dnl		# m4 (dnl = ``delete to new line'')
	|	\.\.		# ReStructured Text
	|	NB[.]		# J
	|	\x{235D}	# APL (U+235D)
	))
	[\t ]+			# Blanks are necessary both due to my
				# subjective aesthetics and preventing
				# false positives (e.g. a quoted string or
				# part of a word, in the case of REMember.)
	(?: (?:I|ME) [ \t+] )?	# Optional English first-person pronouns.
	([A-Za-z._-]+)		# The field: any name, in any case (ours
				# are HAVE, PATH, NEED, WANT, JUST and
				# JUST-NEED/WANT, and only so)
	[\t ]* :		# ... mandatory starting with ":"
	(?=			# with exceptions for:
	$			#   * EOL termination;
	| :			#   * Explicit self-termination (e.g. `WANT::');
	| [\t ]			# ... require mandatory space forecast
	)			# the start of this dependency list.
}x;

sub read_deps
{
	local ($_, $.);
	my ($file, %opt) = @_;
	my $missing_ok = $opt{forgive_missing};
	my $prog = _getprog(\%opt, 'read_deps');
	my $onit = 0;
	my $nosy = defined $opt{sniff} ? $opt{sniff} : 31;
	my %I = ();
	my $L = $opt{lines} || {};
	%$L = ();

	# An unencodable path is an error, even when missing files are allowed.
	open (my $fh, '<', to_fs($file, { prog => $prog })) or ($missing_ok
		? return ()
		: die tagmsg($prog => diag(__("cannot open file %q: %m"), $file)));

	while (<$fh>) {
		# Not UTF-8 is not text, and so has no header: give up on the
		# spot, and quietly (the :encoding layer would warn per line).
		# A line break is never inside a character, so this is safe.
		eval { $_ = Encode::decode('UTF-8', $_, Encode::FB_CROAK()); 1; }
			or last;
		# (a CR of a CRLF is not part of the last name)
		s/\r?\n\z//;
		if (/$header_field/gc) {
			my $type = $1;
			# What is not ours (USE:, vim:, NEED-ONLY: for now,
			# and HAVE in any other case) is skipped: it does not
			# end the header, nor does it begin one.
			unless ($type =~ /\A(?:HAVE|PATH|WANT|NEED|JUST|JUST-WANT|JUST-NEED)\z/) {
				last if !$onit && ($nosy && $. > $nosy);
				next;
			}
			# Names are split at blanks (space and tab), and only
			# at blanks: anything else is part of a name, but for
			# a colon, which ends them (as it does a vim modeline),
			# so that what closes a comment is not one.
			my @list = /\$\{"/
				? _words(substr($_, pos), blank => '\t ', colon => 1)
				: /\G[\t ]*([^\t :]+)/gc;
			$onit = 1;
			next unless @list;
			# JUST is short for JUST-NEED, as it is in Makefile.in.
			$type = 'JUST-NEED' if $type eq 'JUST';

			if ($type eq 'PATH') {
				die _status 0, tagmsg($prog => diag(__(
					"%#q line %d: more than one PATH"), $file, $.))
					if @list > 1 or exists $I{$type};
				$I{PATH} = $list[0];
				$L->{PATH} = $.;
			} elsif ($type eq 'HAVE') {
				die _status 0, tagmsg($prog => diag(__(
					# HEY!  Keep the second-person pronoun.
					# It's mildly sarcastic (with that period
					# at the end) -- imagine a "wtf" stare as
					# in... "you HAVE too many.  The hell are
					# you tryin' to be, the whole universe?"
					# Like that.
					"%#q line %d: You HAVE too many."), $file, $.))
					if @list > 1 or exists $I{$type};
				$I{HAVE} = $list[0];
				$L->{HAVE} = $.;
			} else {
				push @{$I{$type}}, @list;
				push @{$L->{$type}}, ($.) x @list;
			}
			next;
		}
		# Not a header line: that is the end of it,
		# or we never found one, and it is a long
		# way down to look for one.
		last if $onit || ($nosy && $. > $nosy);
	}

	if ($fh->error()) {
		die tagmsg($prog => diag(__("cannot read file %q: %m"), $file));
	}

	close $fh;
	%I;
}

=item B<enroot> I<root>, I<path>...

Plant I<path> onto the I<root> directory.  Up to one
trailing slash is removed from I<root> (provided the
slash isn't the only character), and the empty string
or C<"."> is the identity which preserves I<path>.

The variadic form is defined by a left-fold on the
binary form.  That is, C<enroot(A, B, C)> is computed
as C<enroot(enroot(A, B), C)>.  When no paths are
provided, B<enroot> simply appends a trailing slash
to I<root>.

Added in 0.0002.

=item B<uproot> I<root>, I<path>

Un-plant I<path> from the I<root> directory, if
possible.  This function returns the empty string
if I<root> and I<path> are equivalent modulo at
most one trailing slash, undef if I<root> and
I<path> are unrelated, and a non-empty string if
I<root> is a prefix of I<path> such that
C<enroot(root, uproot(root, path))> equals
C<path>.  A leading slash is part of the root: a
relative root never contains an absolute path, nor
the other way around.  (What is returned is merely
the rest, and may begin with a slash itself, as in
C<uproot('a', 'a//x')>.)

Added in 0.0002.

=cut

sub enroot
{
	my ($path, @path) = @_;
	@path or @path = ("");
	foreach my $comp (@path) {
		if ($path eq '' || $path eq '.') {
			unless ($comp =~ /\A\//) {
				$path = $comp;
				next;
			}
			$path = '.';
		}
		$path =~ s/\/\z//;
		$path .= '/' . $comp;
	}
	return $path;
}

sub uproot
{
	my ($base, $path) = @_;
	if ($base eq '' || $base eq '.') {
		return $path unless $path =~ /\A\//;
		return;
	}
	$base =~ s/\/\z//;
	# The lone root slash "/" may be mistaken for a
	# courteous trailing slash, but it's really not.
	if ($base eq '' && $path !~ /\A\//) {
		return;
	}
	return "" if ($path eq $base);
	if ($path =~ s/\A\Q$base\E\///) {
		return $path;
	}
	return;
}

=item B<norm_dep> I<spec>, [ B<strict> => 0, B<pass_thru> => 0 ]

=item B<norm_deps> I<spec>... { B<strict> => 0, B<pass_thru> => 0 }

Symbolically normalize dependency specification,
as read by L</read_deps>.  Variables are demarcated
with braces, and the C<'${A}/'> prefix is stripped.

In the case that I<spec> is literally C<'${A}'>,
return the empty string.

In list context; in scalar context, normalize just
the first argument.

A variable is C<${name}>, where the name is anything up to
the closing brace (there are no escapes in there), or C<$n>
for a single word character as it is in L<siteconf(1)>; and
C<$$> is a literal C<$>.  C<${U+>I<hex>C<}> is not a variable
but a character, by its code point: 1 to 8 hex digits, in any
case (and so is the C<U>), up to C<FFFFFFFF> (it fits an unsigned
32-bit int; Unicode validity is not checked); it is normalized to
C<${U+>I<hex>C<}>, in capitals and of at least 4 digits, and the
character is what L</subs_deps> gives (see L</escape_deps>).  A string,
C<${"...">C<}>, is escaped with the same rules as L</escape_deps>:
C<${"hello world"}> is C<hello${U+0020}world>.  Any
other C<$> is malformed: a trailing one, an unterminated C<${>,
an empty C<${}>, a C<${U+>I<hex>C<}> that is no code point, a C<$>
before a C<}> or a C<.>, and so on.  The optional B<strict>
option decides whether to die on malformed input, or to
replace unpaired dollar signs
with literal dollar signs.  Defaults to B<strict> => 0.

With B<pass_thru> => 1, unrecognized dollar signs are
left unchanged, for example C<$@>, rather than escaped.
Recognized variables and the project root are still normalized.
B<strict> takes precedence: malformed input still dies even
with B<pass_thru> enabled.  Defaults to B<pass_thru> => 0.

Added in 0.0002.  The option B<pass_thru> was added in 0.0003,
and the C<${U+>I<hex>C<}> escapes were added in 0.0100.

=cut

# The code point that `U+hex' is, if it is one
#
# (We can accept leading zeros provided that
# they don't overflow a 32-bit int.)
sub _code_point
{
	my ($name) = @_;
	# 8 hex digits caps this at 0xFFFFFFFF, i.e. it always
	# fits in an unsigned 32-bit int; Unicode validity is
	# not our concern here, so nothing above this is checked.
	return unless $name =~ /\A[Uu]\+0*([0-9A-Fa-f]{1,8})\z/;
	hex $1;
}

sub norm_deps
{
	my $kwds = _getkwds(\@_);
	my $prog = _getprog($kwds, 'norm_deps');
	my $keep = $kwds->{pass_thru};
	my (@ret);
	foreach (@_) {
		my $out = '';
		pos($_) = 0;
		for (;;) {
			if (/\G([^\$]+)/gc) {
				$out .= $1;
			} elsif (/\G\$\{([Uu]\+[^}]*)\}/gc) {
				# Unicode character, not a variable.
				# (I never liked variables with + anyways. >:P)
				my $name = $1;
				my $n = _code_point($name);
				if (defined $n) {
					$out .= sprintf '${U+%04X}', $n;
				} else {
					$kwds->{strict} and die _status 0, tagmsg($prog => diag(__(
						"cannot normalize %q: %s"),
						$_, diag(__('bad rune: %s'), "\${$name}")));
					$out .= ($keep ? '$' : '${$}') . "{$name}";
				}
			} elsif (/\G\$\{("(?:[^"\\]|\\.)*")\}/gc) {
				# string literal
				my $str = $1;
				my $s = _decode_string(substr $str, 1, -1);
				if (defined $s) {
					# Typically these guys are good citizens
					# with occasional dangerous characters,
					# so give them a second chance and only
					# re-escape the specials and wide chars.
					$out .= escape_deps($s);
				} else {
					$kwds->{strict} and die _status 0, tagmsg($prog => diag(__(
						"cannot normalize %q: %s"), $_, $@));
					$out .= ($keep ? '$' : '${$}') . "{$str}";
				}
			} elsif (/\G\$\{"/gc) {
				# Runaway string literal?
				$kwds->{strict} and die _status 0, tagmsg($prog => diag(__(
					"cannot normalize %q: bad string after \${"), $_));
				$out .= ($keep ? '$' : '${$}') . '{"';
			} elsif (/\G\$\{([^}]+)\}/gc) {
				$out .= "\${$1}";
			} elsif (/\G\$([\w\$])/gc) {
				# includes "$$"
				$out .= "\${$1}";
			} elsif (/\G\$/gc) {
				# Anything else is not a variable we recognize.
				if ($kwds->{strict}) {
					die _status 0, tagmsg($prog => diag(__(
						"cannot normalize %q: trailing \$"), $_))
						if /\G\z/gc;
					die _status 0, tagmsg($prog => diag(__(
						"cannot normalize %q: unterminated or empty \${"), $_))
						if /\G\{/gc;
					die _status 0, tagmsg($prog => diag(__("stray \$ in %q"), $_));
				}
				$out .= ($keep ? '$' : '${$}');
			} else {
				last;
			}
		}
		my $path = uproot('${A}', $out);
		$out = $path if defined $path;
		return $out unless wantarray;
		push @ret, $out;
	}
	@ret;
}

sub norm_dep
{
	my ($spec, %kwds) = @_;
	scalar norm_deps($spec, \%kwds);
}

=item B<subs_dep> I<\%D>, I<spec>, [ B<strict> => 0, B<on_missing> => 'vanish' ]

=item B<subs_deps> I<\%D>, I<spec>... { B<strict> => 0, B<on_missing> => 'vanish' }

Substitute dependency specifications with
the given definitions.  L</norm_deps> is
called to normalize the specification (and
is given the options, if any).  The map is
optional since 0.0100, so this could be an
inverse operation of L</escape_deps>.
B<strict> is passed to L</norm_deps>.
The B<on_missing> option (added in 0.0100) may be one of:

=over

=item C<"croak">

Missing variables result in an error.

=item C<"vanish"> (default)

Missing variables are the empty string.

=item a unary callback

Missing variables invoke the callback to get
a string suitable for substitution.

=back

A variable that makes up a whole path segment
and is followed by a slash is a directory, and
is planted like L</enroot> does: it keeps one
trailing slash, so C<${a}/x> is F<site/x> when
C<${a}> is either C<site> or C<site/>, and a
C<.> or empty one vanishes altogether (just
F<x>).  Everywhere else it is plain text, and
nothing is special about C<.> there: C<x-${a}/y>
is F<x-./y>, and C<${B}/${p}> is just
C<< enroot($B) . $p >>.

A C<${U+...}> is its character, and is nothing more:
C<${U+002E}${U+002E}/> is F<../> as much as C<../> is,
and C<${U+002F}> is a slash like any other.
These character escapes were added in 0.0100.

Added in 0.0002.

=cut

sub _bad_subs
{
	my ($prog) = @_;
	sub {
		# HEY!  A substitution is ``bad'' if its variable is undefined,
		# or if only escapes are allowed and it references a variable.
		die _status 0, tagmsg($prog, diag(__("bad substitution: %s"), "\${$_[0]}"));
	};
}

sub subs_deps
{
	my $kwds = _getkwds(\@_);
	my $prog = _getprog($kwds, 'subs_deps');
	my $D = shift;
	# pass_thru is not for us :)  Unpaired $s
	# will round-trip when we substitute them.
	if ($kwds->{pass_thru}) {
		$kwds = { %$kwds };
		delete $kwds->{pass_thru};
	}
	my $fb;
	if (defined $kwds->{on_missing}) {
		$kwds = { %$kwds };
		my $missing = delete $kwds->{on_missing};
		if (ref($missing) eq 'CODE') {
			$fb = $missing;
		} elsif ($missing eq 'croak') {
			$fb = _bad_subs($prog);
		} else {
			# $missing could be "vanish"
			# but i don't really care.
		}
	}
	my @ret;
	foreach my $spec (norm_deps(@_, $kwds)) {
		my $out = '';
		# Whether we are at the start of a path segment
		my $seg = 1;
		# Normalized: every "$" that is left is followed by "{name}"
SSS:		while ($spec =~ /\G([^\$]*)\$\{([^}]+)\}/gc) {
			my $name = $2;
			if (length $1) {
				$out .= $1;
				$seg = ($1 =~ /\/\z/);
			}
			if ($name eq '$') {
				# "$$" escapes "$"
				$out .= $name;
				$seg = 0;
				next SSS;
			}
			if ($name =~ /\AU\+([0-9A-F]+)\z/) {
				# a character (normalized: it is a code point)
				my $c = chr hex $1;
				$out .= $c;
				$seg = $c eq '/';
				next SSS;
			}
			my $value = $D ? $D->{$name} : undef;
			# Undefined = empty to us.
			unless (defined $value) {
				$value = $fb ? $fb->($name) : '';
			}
			if ($seg && $spec =~ /\G\//gc) {
				# Perform naive directory concatenation.
				# The unary version of enroot(ROOT)
				# vanishes on current directories and
				# appends a trailing slash otherwise.
				$out .= enroot($value);
				next SSS;
			}
			# Anything else is just text
			$out .= $value;
			$seg = 0;
		}
		$out .= substr($spec, pos($spec) || 0);
		return $out unless wantarray;
		push @ret, $out;
	}
	@ret;
}

sub subs_dep
{
	my ($D, $spec, %opt) = @_;
	scalar subs_deps($D, $spec, \%opt);
}

=item B<escape_deps> I<name>... { B<unicode> => 0, B<unicode_space> => 0 }

=item B<escape_dep> I<name>, [ B<unicode> => 0, B<unicode_space> => 0 ]

Quote a literal name as a spec that is read as that name and
nothing else: L</subs_deps> (without definitions, or with any)
gives it back, L</split_dep> finds no root in it, and
L</read_deps> reads it as one name, whatever is in it.  The
escaped dependency specifications are returned as a copy (in
scalar context, the first).

What is safe is left as it is: letters and digits (in ASCII), and
C</ . _ - + @>.  A C<$> is C<${$}>, and anything else is
C<${U+>I<hex>C<}>, its code point (as in C<${U+0020}> for a space,
or C<${U+003A}> for a colon).  That is any metacharacter (of the
shell, make, a header line) and any comment character, whether or
not it means anything where the name is going: C<;>, C<#>, C<:>,
C<%>, quotes, globs, braces and the like.  It is uglier than it has
to be, but it does not need to know where it is going.

With B<unicode> => 1, what is above C<~> is safe too, but for
controls (C<DEL> and the C1s), surrogates, the line and
paragraph separators, and white space (such as the no-break
space).  B<unicode_space> => 1 leaves that white space alone
as well, though there is little good in a name that looks like
it is two; a space, tab or vertical space is escaped regardless.

Added in 0.0100.

=cut

# What is left as it is: what a file name is made of, and nothing
# that means anything to a shell, make or a header line
my $ESCAPE = qr/[^A-Za-z0-9\/._+\@-]/;

sub _escape_char
{
	my ($c, $opt) = @_;
	return '${$}' if $c eq '$';
	return $c if $opt->{unicode} && ord($c) > 0x7E
		&& $c !~ /[\p{Cc}\p{Cs}\x{2028}\x{2029}]/
		&& ($opt->{unicode_space} || $c !~ /\p{Space}/);
	sprintf '${U+%04X}', ord $c;
}

sub escape_deps
{
	my $opt = ref($_[-1]) eq 'HASH' ? pop : {};
	my @s = @_;
	s/($ESCAPE)/_escape_char($1, $opt)/ge for @s;
	wantarray ? @s : $s[0];
}

sub escape_dep
{
	my ($s, %opt) = @_;
	scalar escape_deps($s, \%opt);
}

=item B<split_dep> I<spec>

Split a dependency specification into its symbolic
root and the remainder of the path.  The symbolic
root consists of C</>-separated segments entirely
derived from a variable.

Added in 0.0002.

=cut

sub split_dep
{
	my $spec = norm_deps($_[0]);
#	pos($spec) = 0;
	my $root = '';
	# (an escaped $, ${$}, is no variable, and so no root; nor
	# is any other character, ${U+...})
	while ($spec =~ /\G(\$\{(?!\$\}|U\+)[^}]+\})(\/|\z)/gc) {
		$root .= '/' if length($root);
		$root .= $1;
	}
	my $rest = substr($spec, pos($spec) || 0);
	($root, $rest);
}

=item B<walk_deps> I<\%D>, I<spec>... { B<prog> => 'walk_deps', B<graph> => I<\%G>, B<follow> => \&follow_ok, B<essential> => 0, B<terminal> => 0 }

An optional B<prog> names the program in file and header diagnostics.

Enumerate all dependencies of a path specification.
I<\%D> is a required map of variable definitions.
I<\%G> is an optional map for normalized path
specifications associated with their header values.
Every specification is normalized (see L</norm_deps>)
on its way in, so the list returned and the keys of
I<\%G> are normalized too, and C<$a/x> and C<${a}/x>
are the same entry.

Return the dependencies (NEEDs, JUST-NEEDs, WANTs and
JUST-WANTs) of the given path specifications pooled,
recursively with the dependents of all relative
non-build dependents, and update I<\%G> as a side-effect.
This list is deduplicated symbolically, and files that
are either not regular files, are build dependents, or
lack headers are returned without their dependents.

Note that build dependents are solely identified
symbolically by the C<${B}> prefix.

A C<JUST-NEED> or C<JUST-WANT> lists the file without
opening it or adding it to I<\%G>.  An ordinary dependency
on the same file can still expand it.
With B<essential> => 1, C<WANT> and C<JUST-WANT>
lines are dropped.  With B<terminal> => 1, only
leaf nodes are returned.  These are nodes with no outgoing
edges in the walk, including files reached only through
C<JUST-NEED> or C<JUST-WANT>.

Every specification reached for expansion is a key of I<\%G>,
so the graph is a negative cache too.  Its value is:

=over

=item *

the header (what L</read_deps> returns, as a hash
reference), for a regular file that was read;

=item *

an empty hash, for what has no header to read: a file
without one, or one that is not a regular file, or is
not there at all (so a WANT that is missing is still in
the list, and is not looked for again);

=item *

C<undef>, for what B<follow> denied: it is listed, but
was never read (see L</follow_ok>).

=back

C<exists> records only that the walk reached this path;
whether it was read is whether the value is defined.
A graph passed to another walk is taken as it is, and
what it holds is not read or followed again.

Added in 0.0002.  The options B<essential> and B<terminal>
were added in 0.0100.

=item B<follow_ok> I<\%D>, I<spec>

Default implementation of the B<follow> option.
Entries denied this way are permanently cached
as C<undef> in the graph.

Added in 0.0002.

=cut

sub follow_ok
{
	my ($D, $spec) = @_;
	my ($root, $path) = split_dep($spec);
	# Build dependents are terminal
	return if $root =~ /\A\$\{B\}(?:\/|\z)/;
	my $name = subs_deps($D, $path);
	# Nor does a path that has left the root lead anywhere safe,
	# however it got there: not just "/etc" but also ${a}//etc
	return if $name =~ m{\A/};
	# Directory traversal is bad: this part we must
	# also expand fully ahead of time, since it may be
	# concatenated from seemingly innocent components
	# For example, ${A}${A} may expand to ".." when ${A} is ".".
	return if $name =~ /(?:\A|\/)\.\.(?:\/|\z)/;
	1;
}

sub walk_deps
{
	my $kwds = _getkwds(\@_);
	my $D = shift;
	my $G = $kwds->{graph} || {};
	my $ok = $kwds->{follow} || \&follow_ok;
	# Put NEEDs before WANTs.  (The fields are
	# listed in reverse since @todo is a FIFO.)
	#
	# And non-JUST before JUST, since they are
	# typically non-derivative / binary assets.
	my @fields = reverse qw( NEED JUST-NEED ),
		($kwds->{essential} ? () : qw( WANT JUST-WANT ));

	# Everything is kept in normalized form, so that $a/x and ${a}/x
	# are one and the same node, regardless of the path used in a header.
	# A spec is listed (in @pool) once, but it is expanded (read, and
	# its own deps followed) the first time it is met as anything but
	# a JUST: it may be met as one first, and as a NEED later.
	my (@pool, %pool, %expanded, %inner);
	my @todo = map { [ $_, 0 ] } reverse norm_deps(@_);

	while (@todo) {
		my ($spec, $term) = @{ pop @todo };
		push @pool, $spec unless $pool{$spec}++;
		next if $term or $expanded{$spec}++;
		my $Imap = do {
			if (exists $G->{$spec}) {
				$G->{$spec};
			} elsif ($ok->($D, $spec)) {
				# Only a regular file has a header to read: a directory
				# opens fine but cannot be read, and a FIFO would hang
				my $file = subs_deps($D, $spec);
				$G->{$spec} = -f to_fs($file, { prog => _getprog($kwds, 'walk_deps') })
					? { read_deps($file, forgive_missing => 1, prog => _getprog($kwds, 'read_deps')) }
					: {};
			} else {
				$G->{$spec} = undef;
			}
		};
		if (defined $Imap) {
			for my $field (@fields) {
				my @dep = norm_deps(@{ $Imap->{$field} || [] }) or next;
				$inner{$spec} = 1;
				my $just = ($field =~ /\AJUST-/);
				push @todo, map { [ $_, $just ] } reverse @dep;
			}
		}
	}

	$kwds->{terminal} ? grep({ !$inner{$_}; } @pool) : @pool;
}

# `${"..."}' as one unit, with whatever is in it
my $STRING_UNIT = qr/\$\{"(?:[^"\\]|\\.)*"\}/s;

# The words of a line that has a `${"', where a string may have blanks
# (and a colon, and a #) in it.  `blank' is the inside of a character
# class; with `colon', a colon ends the words; with `hash', so does a
# # that begins a word.
sub _words
{
	my ($text, %o) = @_;
	my $b = $o{blank};
	my $word = $o{colon} ? qr/(?:$STRING_UNIT|[^$b:])+/ : qr/(?:$STRING_UNIT|[^$b])+/;
	my @w;
	pos($text) = 0;
	for (;;) {
		$text =~ /\G[$b]+/gc;
		last if $o{hash} && $text =~ /\G#/gc;
		$text =~ /\G($word)/gc or last;
		push @w, $1;
	}
	@w;
}

=item B<read_manifest> I<\%D>, I<file>[, { B<prog> => 'read_manifest' }]

The goals in I<file> (a name, or a reference to the text), as an
L<RdKw::WwW::GenGenLib::Manifest>, which documents the manifest format.
The names in it are unescaped, as L</subs_dep> does without definitions:
C<${U+0020}> is a space, and C<${$}> a C<$>.  I<\%D> is required, as
for L</walk_deps>, and is substituted in the paths of C<INCLUDE> only;
those are opened from the current directory, which is taken to be
C<${A}>.  An empty map reads a manifest that includes nothing that
needs a definition.

Errors are prefixed with B<prog>, else C<'read_manifest'>.

Added in 0.0100.

=cut

sub read_manifest
{
	require RdKw::WwW::GenGenLib::Manifest;
	RdKw::WwW::GenGenLib::Manifest->read(@_);
}

=back

=cut

1;
