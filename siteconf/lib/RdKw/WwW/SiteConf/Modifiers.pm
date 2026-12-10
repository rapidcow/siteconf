package RdKw::WwW::SiteConf::Modifiers;

use 5.008;
use strict;
use warnings;

use version 0.9913;
our $VERSION = '0.03_00';
$VERSION = version->parse( $VERSION );

=head1 NAME

WwW::SiteConf::Modifiers - Makefile.in variable modifiers

=head1 SYNOPSIS

    use RdKw::WwW::SiteConf::Modifiers;

    my $end = RdKw::WwW::SiteConf::Modifiers::_expr_end($text, $i);

    my $new = RdKw::WwW::SiteConf::Modifiers::_apply(
        'blog/a.md.html', 'R:S/blog/post/',
        expand => sub { ... },      # for $... inside :S
        quote  => sub { ... },      # for :Q
    );                              # post/a.md

=head1 DESCRIPTION

Modifiers are applied from left to right, each to what the one before
it made.  A value is one name, whatever blanks it has (see
L<RdKw::WwW::SiteConf>), so every modifier works on all of it:
C<${@:T}> of F<blog x/my page.html> is F<my page.html>.

Despite of the BSD make lineage, all modifiers operate in scalar mode.
(That is, treated as one whole word, possibly with spaces between.)

=over

=item C<:E>, C<:H>, C<:R>, C<:T>

The suffix of the value (without the dot; empty if there is none), its
directory (C<.> if there is none), everything but its suffix, and its
last component.  Like L<bmake(1)>, except that only the last component
may have a suffix: C<:R> of F<a.b/c> is F<a.b/c>, not F<a>.

=item C<:F>, C<:B>

The first component of the value, and everything after it.  They
split the value at its first slash, as C<:H> and C<:T> split it at its
last: C<:F> of F<static/fonts/x.ttf> is F<static>, and C<:B> is
F<fonts/x.ttf>.  A value of one component has an C<:F> of C<.> and is
its own C<:B>, so C<${x:F}/${x:B}> is C<x>.  An absolute value has an
C<:F> of C</>.  C<:B> omits every slash after the first component:
C<:B> of F<a//b> is F<b>.  This is an extension to bmake.

=item C<:S/old/new/[1gWw]>

Replaces the first C<old> in the value with C<new>.  C<^old> only
matches at the start of the value, and C<old$> only at its end.  C<&> in
C<new> is C<old>.  The delimiter may be any character; it, C<^>, C<$>,
C<&>, C<%> and C<\> are literal after a backslash.  A backslash also begins
an escape of a string literal: C<\a \b \t \n \v \f \r \e>, C<\s> (a space)
and C<\x{>I<hex>C<}> (a code point).  Any other letter or digit after
it is an error; any other character keeps its backslash.  Both parts
may have C<${...}> in them.  This is I<not> a regular expression.

Dollar signs are read as everywhere else in F<Makefile.in>: C<$$> is a
C<$>, and C<${x}> or C<$x> is a variable.  The only C<$> that is not
expanded is the last one, if it comes right before the delimiter, in
C<old>: that one anchors.  (In C<new> it is just a C<$>.)  So C<a$$/>
is the text C<a$>, C<a$$$/> is that text at the end of a word (as is
C<a\$$/>), and C<a$$$$/> is C<a$$>.  A C<$> that is left over with
nothing after it is an error.

Unlike BSD make, any run of C<$> before the delimiter
only anchors, and a literal C<$> must be C<\$>.  That works here too,
but C<$$> is a C<$> as well.

The flag C<g> replaces every occurrence.  C<1> and C<W>, which are
bmake's (stop after the first word that matched; the value is a single
word), are accepted and mean nothing, since variables are always
processed as one word.

The flag C<w> (wildcard) is the substitution of System V make, as in
C<${x:%.o=%.c}>.  C<old> must then match all of the value, as if it
were C<^old$>.  The first C<%> in C<old> matches any text, which may
be empty, and the first C<%> in C<new> is replaced with that text.
Any other C<%> is literal, and so is C<\%>.  Without C<w>, every
C<%> is literal, so C<:S/%20/ /g> replaces each C<%20> of a URI path.
C<&> in C<new> is the whole value.  So
C<${@:S/title_fr%.png/EN_FR%.png/w}> of F<title_fr12.png> is
F<EN_FR12.png>.  If C<old> has no C<%>, it must be equal to the value,
and a C<%> in C<new> is literal.  These are the rules of
C<$(patsubst)> in GNU make.  bmake has no such flag.

=item C<:U>I<value>, C<:D>I<value>, C<:->I<value>, C<:+>I<value>

Replace the value, or not, by whether it is defined and empty:

    modifier   undefined     empty         other
    :U         value         (the same)    (the same)
    :D         (undefined)   value         value
    :-         value         value         (the same)
    :+         (undefined)   (the same)    value

A variable that is not defined is an error, unless its first modifier
is one of these four: then it is undefined.  So C<${x:U}> is the
value of C<x>, or empty if C<x> is undefined.  Any other modifier of an undefined value is an error.
C<:U> and C<:D> are those of bmake; C<:-> and C<:+> are an extension,
after the C<${x:-value}> and C<${x:+value}> of the shell.

C<${.UNDEF}> is always undefined, so C<${.UNDEF}> alone is an undefined
value, and C<${.UNDEF:S/x/y/}> is an error.

I<value> goes up to the next C<:> or the closing brace.  A backslash
makes C<:>, C<}>, C<$> or C<\> after it literal, and is itself literal
before any other character.  A C<${...}> or C<$x> in it is expanded only
if the value is taken, so C<${x:U${y}}> does not need C<y> when C<x> is
defined.  A C<$> before the C<:> that ends I<value>, or at its end, is
a C<$>.  A I<value> that is one C<${...}> and nothing else may be
undefined too; with any text joined to it, it is defined.

=item C<:A>I<message>, C<:?>I<message>

Fail if the value is undefined (C<:A>), or undefined or empty (C<:?>),
with I<message> after the name of the variable:

    E: Makefile.in line 3: ${gunicorn}: Please install gunicorn.

Otherwise the value is unchanged.  An empty I<message> is the usual
C<undefined variable> (or C<empty variable>) error.  I<message> is read
as the I<value> of C<:U> is, and is expanded only if it is needed.
They are after the C<${x?message}> and C<${x:?message}> of the shell.
As with the four above, a variable that is not defined is no error
before them.

=item C<:Q>

Marks the value as a word for the shell of a recipe.  It must be the
last modifier, and is invalid anywhere except in a recipe (e.g., not
in a prerequisite, a variable assignment, nor an argument of another
modifier).  This is done at the level of decoded bytes, specifically
to address peculiar encodings which re-use ASCII such as Shift-JIS
and GBK.

=back

=cut


use RdKw::I18N::CodeSets::Functions qw( diag );
use RdKw::WwW::SiteConf::Misc ();
# Use the same gettext domain as SiteConf.pm.
use RdKw::L10N::TextDomain ':module' => 'RdKw::WwW::SiteConf::L10N';

sub _status { $! = 0; $? = shift; @_; }

# Each takes a name and returns a name.
my %WORD = (
	E => sub { $_[0] =~ m!\.([^./]*)\z! ? $1 : '' },
	H => sub {
		$_[0] =~ m!\A(.*)/!s ? (length $1 ? $1 : '/') : '.';
	},
	R => sub { $_[0] =~ m!\A(.*?)\.[^./]*\z!s ? $1 : $_[0] },
	T => sub { $_[0] =~ m!([^/]*)\z! ? $1 : $_[0] },
	F => sub {
		$_[0] =~ m!\A([^/]*)/! ? (length $1 ? $1 : '/') : '.';
	},
	B => sub { $_[0] =~ m!\A[^/]*/+(.*)\z!s ? $1 : $_[0] },
);

# The end (one past the last character) of the expression that begins
# at the `$' at `pos' of `str': ${...} with its braces balanced
# (a backslash protects the next character), or `$' and one character.
# A `$' with nothing to follow is no expression, and the end is undef.
sub _expr_end
{
	my ($str, $pos) = @_;
	my $len = length $str;
	return undef if $pos + 1 >= $len;
	return $pos + 2 if substr($str, $pos + 1, 1) ne '{';
	my $depth = 0;
	for (my $i = $pos + 1; $i < $len; $i++) {
		my $c = substr($str, $i, 1);
		if ($c eq '\\') {
			$i++;
		} elsif ($c eq '{') {
			$depth++;
			# ${"...": a string literal.  It may contain braces, and
			# only its own closing quote ends it.
			if ($i == $pos + 1 && substr($str, $i + 1, 1) eq '"') {
				my $j = $i + 2;
				while ($j < $len) {
					my $d = substr($str, $j, 1);
					if ($d eq '\\') { $j += 2; next; }
					last if $d eq '"';
					$j++;
				}
				$j < $len or die _status 0, diag(__(
					"unterminated %q"), substr($str, $pos)) . "\n";
				$i = $j;
			}
		} elsif ($c eq '}') {
			return $i + 1 unless --$depth;
		}
	}
	die _status 0, diag(__("unterminated %q"), substr($str, $pos)) . "\n";
}

# One part of :S/old/new/, from `pos' of `str' up to its delimiter.
# Returns the new position (just past the delimiter) and the part:
# old comes as ($text, $anchor_start, $anchor_end, $percent), where
# $percent is the offset of its first `%' that is not escaped (or undef).
# New comes as a list of strings in which undef stands for `&', and \'%'
# for its first `%' that is not escaped.  Only :S///w makes that `%'
# special.
sub _part
{
	my ($str, $pos, $delim, $is_new, $expand) = @_;
	my $len = length $str;
	my ($lit, $bol, $eol, $pct) = ('');
	my @parts;
	my $first = $pos;
	while ($pos < $len) {
		my $c = substr($str, $pos, 1);
		if ($c eq $delim) {
			push @parts, $lit;
			return ($pos + 1, $is_new ? @parts : (join('', @parts), $bol, $eol, $pct));
		} elsif ($c eq '\\') {
			my $n = $pos + 1 < $len ? substr($str, $pos + 1, 1) : '';
			if ($n eq $delim or $n =~ /\A[\\^\$&}%]\z/ and length $n) {
				$lit .= $n;
				$pos += 2;
			} elsif (substr($str, $pos) =~
				/\A(\\(?:[abtnvfres]|x\{[0-9A-Fa-f]{1,8}\}))/)
			{
				# Decode the escapes of a string literal
				# (see L<RdKw::WwW::GenGenLib/scan_string>).
				my $esc = $1;
				my ($ch) = eval { RdKw::WwW::GenGenLib::scan_string(
					qq{"$esc"}, prog => undef) };
				defined $ch or die _status 0, diag(__(
					"bad escape %q in :S"), $esc) . "\n";
				$lit .= $ch;
				$pos += length $esc;
			} elsif ($n =~ /\A[A-Za-z0-9]\z/) {
				die _status 0, diag(__("bad escape %q in :S"), "\\$n") . "\n";
			} else {
				$lit .= $c;
				$pos++;
			}
		} elsif ($c eq '$') {
			my $n = $pos + 1 < $len ? substr($str, $pos + 1, 1) : '';
			if ($n eq $delim or $pos + 1 >= $len) {
				# A `$' before the delimiter or at the end anchors
				# old at the end of the word.  In new it is a `$'.
				if ($is_new) { $lit .= $c; } else { $eol = 1; }
				$pos++;
			} else {
				my $end = _expr_end($str, $pos);
				my $v = $expand->(substr($str, $pos, $end - $pos));
				$lit .= defined $v ? $v : '';
				$pos = $end;
			}
		} elsif ($c eq '^' && $pos == $first && !$is_new) {
			$bol = 1;
			$pos++;
		} elsif ($c eq '&' && $is_new) {
			push @parts, $lit, undef;
			$lit = '';
			$pos++;
		} elsif ($c eq '%' && !defined $pct) {
			# Only the first `%' is a wildcard of :S///w.  (Old has
			# nothing in @parts until its end, so $lit is all of it.)
			if ($is_new) { push @parts, $lit, \'%'; $lit = ''; $pct = 1; }
			else { $pct = length $lit; $lit .= $c; }
			$pos++;
		} else {
			$lit .= $c;
			$pos++;
		}
	}
	die _status 0, __("unterminated :S modifier") . "\n";
}

# :S///w on one word: the new word, or undef if `old' is not all of it.
# The `%' at `pct' of `old' (if any) matches any text, which is what the
# first `%' of `new' becomes.
sub _wild
{
	my ($word, $old, $pct, $new) = @_;
	my $stem;
	if (defined $pct) {
		my ($pre, $suf) = (substr($old, 0, $pct), substr($old, $pct + 1));
		my ($wlen, $plen, $slen) = map { length } $word, $pre, $suf;
		return undef if $plen + $slen > $wlen;
		return undef if substr($word, 0, $plen) ne $pre;
		return undef if substr($word, $wlen - $slen) ne $suf;
		$stem = substr($word, $plen, $wlen - $plen - $slen);
	} else {
		return undef if $word ne $old;
	}
	join '', map {
		!defined $_ ? $word : !ref $_ ? $_ : defined $stem ? $stem : $$_;
	} @$new;
}

# :S on one word: the new word, or undef if `old' is not in it.
sub _replace
{
	my ($word, $old, $new, $bol, $eol, $global) = @_;
	my $sub = join '', map { !defined $_ ? $old : ref $_ ? $$_ : $_ } @$new;
	my $olen = length $old;
	if ($bol || $eol) {
		my $wlen = length $word;
		return undef if $olen > $wlen;
		return undef if $bol && substr($word, 0, $olen) ne $old;
		return undef if $eol && substr($word, $wlen - $olen) ne $old;
		return undef if $bol && $eol && $olen != $wlen;
		return $bol ? $sub . substr($word, $olen) : substr($word, 0, $wlen - $olen) . $sub;
	}
	return undef unless $olen;   # there is nothing to find, so nothing found
	my $at = index($word, $old);
	return undef if $at < 0;
	my $out = '';
	my $from = 0;
	while ($at >= 0) {
		$out .= substr($word, $from, $at - $from) . $sub;
		$from = $at + $olen;
		last unless $global;
		$at = index($word, $old, $from);
	}
	$out . substr($word, $from);
}

=head1 FUNCTIONS

Private; for L<RdKw::WwW::SiteConf>.

=cut


# The value of :U, :D, :- or :+, from `pos' of `str' up to the next
# `:' or the end.  Returns the new position (at that `:' or the end)
# and the pieces: strings, and references to the text of each
# expression, which is not expanded yet.
sub _value
{
	my ($str, $pos) = @_;
	my $len = length $str;
	my $lit = '';
	my @piece;
	while ($pos < $len) {
		my $c = substr($str, $pos, 1);
		last if $c eq ':';
		my $n = $pos + 1 < $len ? substr($str, $pos + 1, 1) : '';
		if ($c eq '\\' && length $n && $n =~ /\A[:}\\\$]\z/) {
			$lit .= $n;
			$pos += 2;
		} elsif ($c eq '$' && length $n && $n ne ':') {
			my $end = _expr_end($str, $pos);
			push @piece, $lit, \substr($str, $pos, $end - $pos);
			$lit = '';
			$pos = $end;
		} else {
			$lit .= $c;
			$pos++;
		}
	}
	push @piece, $lit;
	($pos, grep { ref || length } @piece);
}

# The pieces of _value, expanded.  One expression alone may be undef;
# anything joined to it makes it defined.
sub _join
{
	my ($piece, $expand) = @_;
	return $expand->(${ $piece->[0] }) if @$piece == 1 && ref $piece->[0];
	join '', map {
		my $v = ref $_ ? $expand->($$_) : $_;
		defined $v ? $v : '';
	} @$piece;
}

# _apply VALUE, MODS, expand => CODE, quote => CODE, name => NAME
# MODS is what is after the first colon: `R:S/x/y/:Q'.  `expand' is
# given the text of an expression (`${x}') and returns its value,
# `quote' a string (and whether that is the last modifier) and returns
# it quoted.  VALUE may be undef, which :U, :D, :- and :+ take; any
# other modifier of it is an error that names NAME (`${x}').  Dies,
# without a location, on what it cannot understand.
sub _apply
{
	my ($val, $mods, %o) = @_;
	my $pos = 0;
	my $len = length $mods;
	$len or die _status 0, __("empty modifier") . "\n";
	while ($pos < $len) {
		my $start = $pos;
		my $c = substr($mods, $pos++, 1);
		if ($c =~ /\A[UD+-]\z/) {
			my @piece;
			($pos, @piece) = _value($mods, $pos);
			my $take = $c eq 'U' ? !defined $val
				: $c eq 'D' ? defined $val
				: $c eq '-' ? !defined $val || !length $val
				: defined $val && length $val;
			$val = _join(\@piece, $o{expand}) if $take;
		} elsif ($c eq 'A' || $c eq '?') {
			# :A fails on an undefined value, and :? on an empty one
			# too, with the message if there is one.
			my @piece;
			($pos, @piece) = _value($mods, $pos);
			if (!defined $val || ($c eq '?' && !length $val)) {
				my $msg = _join(\@piece, $o{expand});
				my $name = defined $o{name} ? $o{name} : '${}';
				defined $msg && length $msg
					and die _status 0, "$name: $msg\n";
				defined $val and die _status 0,
					diag(__("empty variable: %s"), $name) . "\n";
				die _status 0, RdKw::WwW::SiteConf::Undefined->new(
					diag(__("undefined variable: %s"), $name) . "\n");
			}
		} elsif (!defined $val) {
			die _status 0, RdKw::WwW::SiteConf::Undefined->new(
				diag(__("undefined variable: %s"),
				defined $o{name} ? $o{name} : '${}') . "\n");
		} elsif ($WORD{$c}) {
			$val = $WORD{$c}->($val) if length $val;
		} elsif ($c eq 'Q') {
			# quote also takes whether it is the last modifier,
			# which a recipe quotes later.
			$val = $o{quote}->($val, $pos >= $len);
		} elsif ($c eq 'S') {
			$pos < $len or die _status 0, __("unterminated :S modifier") . "\n";
			my $delim = substr($mods, $pos++, 1);
			$delim =~ /\A[\\\$:]\z/ and die _status 0, diag(__(
				"bad delimiter %q for :S"), $delim) . "\n";
			my ($old, $bol, $eol, $pct, @new);
			($pos, $old, $bol, $eol, $pct) = _part($mods, $pos, $delim, 0, $o{expand});
			($pos, @new) = _part($mods, $pos, $delim, 1, $o{expand});
			my %flag;
			while ($pos < $len && substr($mods, $pos, 1) ne ':') {
				my $f = substr($mods, $pos++, 1);
				$f =~ /\A[1gWw]\z/ or die _status 0, diag(__(
					"unknown flag %q for :S"), $f) . "\n";
				$flag{$f} = 1;
			}
			my $r = $flag{w} ? _wild($val, $old, $pct, \@new)
				: _replace($val, $old, \@new, $bol, $eol, $flag{g});
			$val = $r if defined $r;
		} else {
			(my $name = substr($mods, $start)) =~ s/:.*//s;
			die _status 0, diag(__("unknown modifier %q"), ":$name") . "\n";
		}
		if ($pos < $len) {
			if (substr($mods, $pos, 1) ne ':') {
				(my $name = substr($mods, $start)) =~ s/:.*//s;
				die _status 0, diag(__("unknown modifier %q"), ":$name") . "\n";
			}
			$pos++;
			$pos < $len or die _status 0, __("empty modifier") . "\n";
		}
	}
	$val;
}

1;

=head1 SEE ALSO

L<RdKw::WwW::SiteConf>, L<bmake(1)>.

=cut
