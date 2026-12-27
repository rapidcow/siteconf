package RdKw::WwW::GenGenLib::Deps;

use 5.008;
use strict;
use warnings;

use version 0.9913;
our $VERSION = '0.01_00';
$VERSION = version->parse( $VERSION );

=head1 NAME

WwW::GenGenLib::Deps - dependency specifications and headers

=head1 DESCRIPTION

L<RdKw::WwW::GenGenLib> exports and documents these functions.

=over

=item B<read_deps>

See L<RdKw::WwW::GenGenLib/read_deps>.

=item B<enroot>

See L<RdKw::WwW::GenGenLib/enroot>.

=item B<uproot>

See L<RdKw::WwW::GenGenLib/uproot>.

=item B<decomp>

See L<RdKw::WwW::GenGenLib/decomp>.

=item B<norm_deps>

See L<RdKw::WwW::GenGenLib/norm_deps>.

=item B<norm_dep>

See L<RdKw::WwW::GenGenLib/norm_dep>.

=item B<subs_deps>

See L<RdKw::WwW::GenGenLib/subs_deps>.

=item B<subs_dep>

See L<RdKw::WwW::GenGenLib/subs_dep>.

=item B<escape_deps>

See L<RdKw::WwW::GenGenLib/escape_deps>.

=item B<escape_dep>

See L<RdKw::WwW::GenGenLib/escape_dep>.

=item B<split_dep>

See L<RdKw::WwW::GenGenLib/split_dep>.

=item B<walk_deps>

See L<RdKw::WwW::GenGenLib/walk_deps>.

=item B<follow_ok>

See L<RdKw::WwW::GenGenLib/follow_ok>.

=item B<check_have>

See L<RdKw::WwW::GenGenLib/check_have>.

=back

=cut

use Encode ();
use File::Spec ();
use IO::Handle ();
use RdKw::WwW::GenGenLib::Misc qw( _status _getkwds _getprog _decode_string _words );

# I18N
use RdKw::I18N::CodeSets::Functions qw( diag tagmsg to_fs );
# Use the same gettext domain as GenGenLib.pm.
use RdKw::L10N::TextDomain ':module' => 'RdKw::WwW::SiteConf::L10N';

my %header_names = map { $_ => 1 } (
	# dep (build dependency subsystem):
	'HAVE', # (1) physical file name
	'WANT', # (*) recursive soft dependency
	'NEED', # (*) recursive hard dependency
	'JUST', # alias of JUST-NEED
	'JUST-WANT',  # (*) shallow soft dependency
	'JUST-NEED',  # (*) shallow hard dependency

	# www (web document routing subsystem):
	'GIVE', # (1) abstract file name
	'PAVE', # (1) document URI path

	# run (daemon service subsystem):
	'PROVIDE',  # (+) service name
	'REQUIRE',  # (*) service dependency
	'PRECEDE',  # (*) service to order after me
	'SUCCEED',  # (*) service to order before me
);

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
				# are HAVE, GIVE, PAVE, NEED, WANT, JUST and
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
	open (my $fh, '<', to_fs($file, { prog => $prog })) or
		$missing_ok && $!{ENOENT} ? return :
		die tagmsg($prog => diag(__(
			"cannot open file %q: %m"), $file));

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
			unless ($header_names{$type}) {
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

			if ($type eq 'HAVE') {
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
			}
			elsif ($type eq 'GIVE') {
				die _status 0, tagmsg($prog => diag(__(
					# HEY!  With this sentence I was thinking of
					# "you give too much; have some dignity for
					# yourself..."
					"%#q line %d: You GIVE too much."), $file, $.))
					if @list > 1 or exists $I{$type};
				$I{GIVE} = $list[0];
				$L->{GIVE} = $.;
			}
			elsif ($type eq 'PAVE') {
				die _status 0, tagmsg($prog => diag(__n(
					# HEY!  This was originally going to be GIVE-PATH;
					# but I figured PAVE would be more fun, because you
					# PAVE the pavement, which is where you walk, which
					# is the other meaning of a path...
					# It also reminds me of Robert Frost's "Two roads"
					# but two to us is goddamn *two* many!  (Only if
					# there's actually two paths though.)
					"%#q line %d: two many PAVEments",
					"%#q line %d: too many PAVEments",
					scalar @list - 1), $file, $.))
					if @list > 1 or exists $I{$type};
				$I{PAVE} = $list[0];
				$L->{PAVE} = $.;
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
	my $kwds = _getkwds(\@_);
	my ($base, $path) = @_;
	return undef unless defined $path;
	return _uproot_native($base, $path) if $kwds->{native};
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

# Whether a host pathname is relative, has no volume, and has no updir.
sub _relative_host_path
{
	my ($path) = @_;
	return if File::Spec->file_name_is_absolute($path);
	my ($volume, $directories) = File::Spec->splitpath($path, 1);
	return if length $volume;
	my $updir = File::Spec->updir;
	return if grep { $_ eq $updir } File::Spec->splitdir($directories);
	1;
}

sub _uproot_native
{
	my ($base, $path) = @_;
	foreach my $arg ($base, $path) {
		next if File::Spec->file_name_is_absolute($arg);
		my ($volume) = File::Spec->splitpath($arg);
		return if length $volume;
	}
	$base = File::Spec->curdir unless length $base;
	# Refuse a relative path with an updir before abs2rel
	# sees it: File::Spec 3.33 of perl 5.14 computes
	# abs2rel('../x', '.') as `x', so a climb would pass
	# for a match there.
	return unless File::Spec->file_name_is_absolute($path)
		|| _relative_host_path($path);
	my $rel = File::Spec->abs2rel($path, $base);
	return unless _relative_host_path($rel);
	return '' if $rel eq File::Spec->curdir;
	my (undef, $directories) = File::Spec->splitpath($rel, 1);
	join '/', File::Spec->splitdir($directories);
}

sub decomp
{
	my $kwds = _getkwds(\@_);
	my $prog = _getprog($kwds, 'decomp');
	my ($D, $path, @prefix) = @_;
	my %opt = (on_missing => 'croak', prog => $prog);
	$opt{strict} = 1 if $kwds->{strict};
	my ($best, $len, $rest);
	foreach (@prefix) {
		(my $prefix = $_) =~ s{/+\z}{};
		# Without strict, a prefix that does not expand leads nowhere.
		my $dir = $kwds->{strict}
			? subs_deps($D, $prefix, \%opt)
			: eval { subs_deps($D, $prefix, \%opt) };
		defined $dir or next;
		$dir = File::Spec->canonpath($dir);
		my $r = uproot($dir, $path, { native => 1 });
		defined $r or next;
		my $l = $dir eq '.' ? 0 : length $dir;
		next if defined $best and $l <= $len;
		($best, $len, $rest) = ($prefix, $l, $r);
	}
	defined $best ? ($best, $rest) : ('', $path);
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
				if ($name =~ /\A[Uu]\+0*([0-9A-Fa-f]{1,8})\z/) {
					$out .= sprintf '${U+%04X}', hex $1;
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
				my $c = do {
					no warnings 'utf8';
					chr hex $1;
				};
				$out .= $c;
				$seg = $c eq '/';
				next SSS;
			}
			# ${www.title} is the name www/title, as a make file writes it.
			(my $key = $name) =~ tr|.|/|;
			my $value = $D ? $D->{$key} : undef;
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

# Before Perl 5.14, a character class dies with "Malformed UTF-8
# character (fatal)" when it meets a surrogate.  split and ord work on
# surrogates, so those Perls split the string at each surrogate and run
# the regex only on the text between them.
use constant _CAN_REGEX_SURROGATE => $] >= 5.014;

# Surrogates are \xED\xA0\x80 to \xED\xBF\xBF in UTF-8.  A regex on
# those bytes does not die.
sub _has_surrogate
{
	my ($s) = @_;
	return 0 unless Encode::is_utf8($s);
	utf8::encode($s);
	($s =~ /\xED[\xA0-\xBF]/);
}

# What is left as it is: what a file name is made of, and nothing
# that means anything to a shell, make or a header line
my $ESCAPE = qr/[^A-Za-z0-9\/._+\@-]/;

sub _escape_char
{
	my ($c, $opt) = @_;
	return '${$}' if $c eq '$';
	my $o = ord $c;
	return $c if $opt->{unicode} && $o > 0x7E
		&& !($o >= 0xD800 && $o <= 0xDFFF)
		&& $c !~ /[\p{Cc}\x{2028}\x{2029}]/
		&& ($opt->{unicode_space} || $c !~ /\p{Space}/);
	sprintf '${U+%04X}', $o;
}

sub _escape_one
{
	my ($s, $opt) = @_;
	if (_CAN_REGEX_SURROGATE() || !_has_surrogate($s)) {
		$s =~ s/($ESCAPE)/_escape_char($1, $opt)/ge;
		return $s;
	}
	my ($out, $text) = ('', '');
	foreach my $c (split //, $s) {
		my $o = ord $c;
		if ($o >= 0xD800 && $o <= 0xDFFF) {
			$text =~ s/($ESCAPE)/_escape_char($1, $opt)/ge;
			$out .= $text . sprintf('${U+%04X}', $o);
			$text = '';
		} else {
			$text .= $c;
		}
	}
	$text =~ s/($ESCAPE)/_escape_char($1, $opt)/ge;
	$out . $text;
}

sub escape_deps
{
	my $opt = ref($_[-1]) eq 'HASH' ? pop : {};
	my @s = map { _escape_one($_, $opt) } @_;
	wantarray ? @s : $s[0];
}

sub escape_dep
{
	my ($s, %opt) = @_;
	scalar escape_deps($s, \%opt);
}

sub check_have
{
	my ($D, $apath, $have, %opt) = @_;
	my $prog = _getprog(\%opt, 'check_have');
	defined $have
		or die _status 0, tagmsg($prog => diag(__(
			"%#q: missing HAVE"), $apath));
	# ${A} is the project root, which is where we are.
	my $real = File::Spec->canonpath(subs_deps({ %$D, A => '.' },
		$have, { on_missing => 'croak', prog => $prog }));
	my $want = File::Spec->canonpath($apath);
	$real eq $want or die _status 0, tagmsg($prog => tagmsg($apath =>
		$real ne $have
		? diag(__(
			# HEY!  Keep the question mark: we are as puzzled as
			# anyone.  The (aka %q) is the expanded HAVE path.
			"You HAVE %q (aka %q),\nbut I got %q?"),
			$have, $real, $want)
		: diag(__("You HAVE %q,\nbut I got %q?"), $have, $want)));
	$real;
}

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

sub follow_ok
{
	my ($D, $spec) = @_;
	my ($root, $path) = split_dep($spec);
	# Build dependents are terminal
	return if $root =~ /\A\$\{B\}(?:\/|\z)/;
	my $name = subs_deps($D, $path);
	# The part after a symbolic root must stay relative and must not climb.
	# Expand it fully ahead of time, since it may be concatenated from
	# seemingly innocent components.  For example, ${A}${A} may expand
	# to ".." when ${A} is ".".
	return unless _relative_host_path($name);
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
				my $file_fs = to_fs($file, { prog => _getprog($kwds, 'walk_deps') });
				$G->{$spec} = -f $file_fs
					? { read_deps($file, forgive_missing => 1,
					prog => _getprog($kwds, 'read_deps')) }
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

1;
