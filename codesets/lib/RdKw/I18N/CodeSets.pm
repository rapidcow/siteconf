package RdKw::I18N::CodeSets;

use 5.008;
use strict;
use warnings;

use version 0.9913;
our $VERSION = '0.00_00';
$VERSION = version->parse( $VERSION );

use Exporter ();
our @ISA = qw( Exporter );

=head1 NAME

I18N::CodeSets - character encoding context and parser

=head1 SYNOPSIS

    use RdKw::I18N::CodeSets;
    my $CS = 'RdKw::I18N::CodeSets';

    # export SITECONF_CODESETS='filesys:UTF-8,console:ascii'
    # -C diag:ascii -C console:locale -C argv:UTF-8 -C filesys
    my $cs = $CS->new;
    $cs->parse_from_env('SITECONF_CODESETS', prog => $0);
    my $offset = $cs->parse_from_argv(\@ARGV, prog => $0);
    $CS->locale($cs);

    # elsewhere
    my $cs = $CS->locale;
    $cs->initstd( stderr => Encode::FB_PERLQQ() );
    @ARGV = $cs->un_argv(@ARGV, { start => 1 + $offset });
    open my $fh, '<', $cs->to_fs($file)
        or die $cs->diag("cannot open file %q: %m", $file) . "\n";

=head1 DESCRIPTION

This module accepts and returns character strings.  It encodes output
and decodes input using a separate encoding for each category:

=over

=item B<stdin>, B<stdout>, B<stderr>

The standard files (L</initstd>).

=item B<argv>

The arguments (L</un_argv>, L</to_argv>).

=item B<env>

The environment (L</to_env>, L</un_env>, L</getenv>, L</setenv>,
L</unsetenv>).

=item B<filesys>

File names (L</to_fs>, L</un_fs>), as they are passed to and returned
by the system.

=back

An unset category uses the default from L<Encode::Locale>:
L</console_in> for L</stdin>, L</console_out> for L</stdout> and
L</stderr>, C<locale_fs> for B<filesys>, and C<locale> for the rest.
Setting a category to the pseudo-encoding C<locale> unsets it, so
C<locale> alone (B<all:locale>) resets everything to a plain L</new>.
The locale is looked up when the category is used, not when it is set.

When setting, there are also the pseudo-categories L</console> (all of
the standard files), L</console_in> (L</stdin>), L</console_out>
(L</stdout> and L</stderr>) and L</all> (every category, and L</diag>
follows L</stderr> again); and L</diag>, which is not a code set but a
mode, C<unicode> or C<ascii>, for diagnostics (L</diag_mode>).  An
L</stderr> set to ASCII (by any of its names) makes L</diag> follow it
again, and so C<ascii>, until it is told otherwise.  C<0> is short
for C<ascii>, and C<1> for C<UTF-8> (or, for L</diag>, C<unicode>).

Unrepresentable input causes an error.  Diagnostics escape characters
that their output encoding cannot represent; see L</diag>.

=cut

use Carp ();
use Encode ();
use Encode::Locale ();
use PerlIO::encoding ();

sub _status { $! = 0; $? = shift; @_; }

# category => Encode::Locale name
my %LOCALE = (
	stdin   => 'console_in',
	stdout  => 'console_out',
	stderr  => 'console_out',
	argv    => 'locale',
	env     => 'locale',
	filesys => 'locale_fs',
);
my @CATEGORIES = qw( stdin stdout stderr argv env filesys );

# pseudo-category => members
my %PSEUDO = (
	console     => [qw( stdin stdout stderr )],
	console_in  => [qw( stdin )],
	console_out => [qw( stdout stderr )],
);

my %STD = ( stdin => \*STDIN, stdout => \*STDOUT, stderr => \*STDERR );

# Numeric codeset options select ASCII or Unicode.
my %NUMBER = ( 0 => 'ascii', 1 => 'UTF-8' );
my %DIAG_NUMBER = ( 0 => 'ascii', 1 => 'unicode' );

my $CHECK = Encode::FB_CROAK() | Encode::LEAVE_SRC();

# The locale context is initialized on first use and can be localized.
our $LOCALE;
# Unicode code points end at U+10FFFF.
use constant MAX_RUNE => 0x10FFFF;

our @EXPORT_OK = qw( $LOCALE MAX_RUNE );

=head1 METHODS

=over

=item I<CLASS>->B<new>( I<category> => I<encoding>, ... )

=item I<cs>->B<new>( I<category> => I<encoding>, ... )

A new set of code sets: I<encoding> is anything L<Encode> knows by
name, or C<locale>; L</diag> is C<unicode> or C<ascii> instead.  They
are applied in order, so that a later one overrides what came before
(a pseudo-category, the categories it sets).  Dies if a category or
an encoding is unknown.  Of a I<cs>, they are applied to a copy of
it, which is returned; I<cs> itself is left as it was.

=cut

sub new
{
	my ($proto, @pairs) = @_;
	Carp::croak('new: odd number of arguments') if @pairs % 2;
	my $self = ref $proto ? bless({ %$proto }, ref $proto) : bless({}, $proto);
	while (my ($name, $enc) = splice @pairs, 0, 2) {
		$self->_set($name, $enc);
	}
	$self;
}

=item I<cs>->B<parse>( I<spec>, ...[, { B<prog> => I<prog> }] )

Sets I<cs> itself from what C<-C> was told, and returns it: each
I<spec> is a I<category>B<:>I<encoding>; a I<category> alone, which means
C<UTF-8> (and, for L</diag>, C<unicode>); or an I<encoding> alone,
which means B<all:>I<encoding>.  A I<spec> may also be several, split
by commas or POSIX white space (space, tab, newline, vertical tab, form
feed, carriage return); what is empty between them is nothing, so that
C<-C ''> and C<-C ,> make no changes.  They are applied in order, so that
a later one overrides what came before: C<-C console:locale -C stderr:ascii>,
or the same as C<console:locale,stderr:ascii>.  Dies (with a newline,
so that the message can be rethrown unchanged) if a I<spec> makes no
sense, and leaves I<cs> as it was; I<prog> prefixes the error
(C<prog: unknown category ...>), as it is for every method here that
takes one.

There is I<CLASS>->B<parse> since it mutates an existing instance;
use L</new> to create a fresh instance.

A I<spec> may also be another I<cs>, or the hash that L</all> returns,
which copies every category and L</diag> from that object or hash, so
that one I<cs> can be updated from another:

    $cs->parse($other);
    $cs->parse($other->all);    # same

Note that you must pass the hash by reference; as a flat list
(C<%{ $other-E<gt>all }>) its keys and values would each be
read as a I<spec> of their own, which is almost always wrong.

=cut

sub parse
{
	my ($self, @spec) = @_;
	Carp::croak('parse: not of an object') unless ref $self;
	# Another of us is what its all() returns.
	@spec = map { ref $_ && eval { $_->isa(__PACKAGE__) } ? $_->all : $_ } @spec;
	# A trailing hash is the options, unless it is what all() returns.
	my @last = @spec && _is_all($spec[-1]) ? pop @spec : ();
	my $prog = _who(_opt(parse => \@spec, 'prog'));
	push @spec, @last;
	my @pairs;
	foreach my $spec (map {
		defined $_ && !ref $_
		? grep { length } split(/[,\t\n\cK\f\r ]+/, $_)
		: $_ } @spec)
	{
		defined $spec or die _status 0, "${prog}undefined codeset\n";
		if (ref $spec) {
			ref $spec eq 'HASH' or die _status 0, "${prog}not a codeset: $spec\n";
			my %all = %$spec;
			# Set diag last; setting stderr to ASCII would reset it
			foreach my $name (@CATEGORIES, 'diag') {
				push @pairs, $name, delete $all{$name} if exists $all{$name};
			}
			foreach (sort keys %all) {
				die _status 0, "${prog}unknown category @{[ qq_ascii($_) ]}\n";
			}
			next;
		}
		my ($name, $enc) = $spec =~ /\A([^:]*)(?::(.*))?\z/s;
		length $name or die _status 0, "${prog}no category in codeset @{[ qq_ascii($spec) ]}\n";
		if (!defined $enc && !_is_category($name)) {
			_is_encoding($name)
				or die _status 0, "${prog}unknown category or encoding @{[ qq_ascii($name) ]}\n";
			($name, $enc) = (all => $name);
		}
		$enc = $name eq 'diag' ? 'unicode' : 'UTF-8' unless defined $enc;
		push @pairs, $name, $enc;
	}
	# Pass new args!  But do it on a copy first,
	# so changes are atomic.
	my $new = eval { $self->new(@pairs) } or die "$prog$@";
	%$self = %$new;
	$self;
}

=item I<cs>->B<parse_from_env>( I<name>[, B<prog> => I<prog> ] )

As L</parse>, from the value of environment variable I<name>, if it
is set; I<cs> is returned.  Dies (and leaves I<cs> as it was) if it
makes no sense, prefixing the error with I<prog> and I<name>:

    $cs->parse_from_env('SITECONF_CODESETS', prog => 'E');
    # E: SITECONF_CODESETS: unknown category or encoding "nope"

=item I<cs>->B<parse_from_argv>( I<array>[, B<prog> => I<prog> ] )

As L</parse>, from the C<-C> I<spec>s (or C<-C>I<spec>, glued) that
I<array> (C<\@ARGV>) starts with.  They
are taken off I<array>; the rest is left as it was, from the first
argument that is not one on (C<--> too, and C<-iC0>: a C<-C> after
anything else is no longer ours).  Returns how many arguments were
taken off, so that the rest can be counted from where they were:

    my $cs = $CS->new;
    $cs->parse_from_env('SITECONF_CODESETS', prog => 'E');
    my $offset = $cs->parse_from_argv(\@ARGV, prog => 'E');
    @ARGV = $cs->un_argv(@ARGV, { start => 1 + $offset });

The arguments remain byte strings because their contents specify how
to read them.  (Being options, they are ASCII.)  Dies (and leaves
I<cs> and I<array> as they were) if one makes no sense, or C<-C> is
the last argument, prefixing errors with I<prog> and the argument index, counting
from 1 (C<$0> being 0):

    # E: -C (argv 2): unknown category or encoding "nope"

=cut

sub parse_from_env
{
	my ($self, $name, @opt) = @_;
	my $prog = _prog_opt(parse_from_env => $self, \@opt);
	Carp::croak('parse_from_env: undefined environment variable name') unless defined $name;
	return $self unless exists $ENV{$name};
	eval { $self->parse($ENV{$name}) } or die "$prog$name: $@";
	$self;
}

sub parse_from_argv
{
	my ($self, $argv, @opt) = @_;
	my $prog = _prog_opt(parse_from_argv => $self, \@opt);
	Carp::croak('parse_from_argv: not an array reference') unless ref $argv eq 'ARRAY';
	# atomicity here likewise.
	my ($new, $n) = ($self->new, 0);
	while ($n < @$argv && defined $argv->[$n] && $argv->[$n] =~ /\A-C(.*)\z/s) {
		my $spec = $1;
		unless (length $spec) {
			++$n < @$argv or die _status 0, "$prog-C (argv $n): no codeset after it\n";
			$spec = $argv->[$n];
		}
		eval { $new->parse($spec) } or die "$prog-C (argv @{[ $n + 1 ]}): $@";
		$n++;
	}
	splice @$argv, 0, $n;
	%$self = %$new;
	$n;
}

# prog => ..., the one option of parse_from_*: "prog: ", or ''
sub _prog_opt
{
	my ($who, $self, $opt) = @_;
	Carp::croak("$who: not of an object") unless ref $self;
	Carp::croak("$who: odd number of options") if @$opt % 2;
	my %opt = @$opt;
	foreach (sort keys %opt) {
		Carp::croak("$who: unknown option $_") unless $_ eq 'prog';
	}
	defined $opt{prog} ? "$opt{prog}: " : '';
}

sub _is_category
{
	my ($name) = @_;
	$name eq 'diag' || $name eq 'all' || $PSEUDO{$name} || $LOCALE{$name};
}

# Whether it is a hash as all() returns one (and not parse's options)
sub _is_all
{
	my ($spec) = @_;
	ref $spec eq 'HASH' && grep { $LOCALE{$_} || $_ eq 'diag' } keys %$spec;
}

sub _is_encoding
{
	my ($enc) = @_;
	exists $NUMBER{$enc} || $enc eq 'locale' || Encode::find_encoding($enc);
}

sub _set
{
	my ($self, $name, $enc) = @_;
	defined $name or die _status 0, "undefined category\n";
	if ($name eq 'diag') {
		$enc = $DIAG_NUMBER{$enc} if defined $enc && exists $DIAG_NUMBER{$enc};
		$self->diag_mode($enc);
	}
	elsif ($name eq 'all') {
		$self->diag_mode(undef);
		$self->_set($_, $enc) for @CATEGORIES;
	}
	elsif ($PSEUDO{$name}) {
		$self->_set($_, $enc) for @{$PSEUDO{$name}};
	}
	elsif ($LOCALE{$name}) {
		$enc = $NUMBER{$enc} if defined $enc && exists $NUMBER{$enc};
		$self->$name($enc);
		# ASCII stderr also resets the diagnostic mode.
		$self->diag_mode(undef) if $name eq 'stderr' && _is_ascii($self->{stderr});
	}
	else {
		die _status 0, "unknown category @{[ qq_ascii($name) ]}\n";
	}
}

sub _is_ascii
{
	my ($enc) = @_;
	# Names like US-ASCII, ANSI_X3.4-1968, 646, ... should
	# normalize to this single value by Encode::find_encoding.
	defined $enc && $enc eq 'ascii';
}

=item I<CLASS>->B<locale>([ I<codesets> ])

The process's code sets, which are those of a plain L</new> until
they are set.  Returns them (the new ones, if set).
They are C<$RdKw::I18N::CodeSets::LOCALE>, which may be set for a
while, and no longer:

    local $RdKw::I18N::CodeSets::LOCALE = $CS->new(diag => 'ascii');

=cut

sub locale
{
	# Preserve error status for diagnostics that include the system error.
	local ($!, $^E, $@, $?, $.);
	local $_ = $_;
	local $/ = $/;
	my $class = shift;
	if (@_) {
		my ($cs) = @_;
		Carp::croak('locale: not a ' . __PACKAGE__)
			unless ref $cs && eval { $cs->isa(__PACKAGE__) };
		$LOCALE = $cs;
	}
	$LOCALE = $class->new unless defined $LOCALE;
	$LOCALE;
}

=item I<cs>->B<stdin>([ I<encoding> ])

=item I<cs>->B<stdout>([ I<encoding> ])

=item I<cs>->B<stderr>([ I<encoding> ])

=item I<cs>->B<argv>([ I<encoding> ])

=item I<cs>->B<env>([ I<encoding> ])

=item I<cs>->B<filesys>([ I<encoding> ])

Returns the code set of a category, by its canonical name in
L<Encode> (C<UTF-8> is C<utf-8-strict>), or undef if it is not set.
Given an I<encoding>, sets it first; undef or C<"locale"> unsets it.

A category that is not set follows the locale I<of that category>,
so copying an unset one does not copy its encoding:

    $cs->stdout( $cs->argv );   # argv not set: stdout is unset too,
                                # and follows console_out, not locale

=item I<cs>->B<console>([ I<encoding> ])

=item I<cs>->B<console_in>([ I<encoding> ])

=item I<cs>->B<console_out>([ I<encoding> ])

Sets the categories of the pseudo-category; or gets their code set,
if they all have the same one (otherwise undef).

=cut

foreach my $name (@CATEGORIES) {
	no strict 'refs';
	*$name = sub {
		my $self = shift;
		if (@_) {
			my ($enc) = @_;
			if (defined $enc && $enc ne 'locale') {
				my $obj = Encode::find_encoding($enc)
					or die _status 0, "unknown encoding @{[ qq_ascii($enc) ]}"
						. " for $name\n";
				$self->{$name} = $obj->name;
			}
			else {
				delete $self->{$name};
			}
		}
		$self->{$name};
	};
}

foreach my $name (keys %PSEUDO) {
	no strict 'refs';
	*$name = sub {
		my $self = shift;
		my @of = @{$PSEUDO{$name}};
		$self->$_(@_) for @_ ? @of : ();
		my ($enc, @rest) = map { $self->$_ } @of;
		foreach (@rest) {
			return undef unless defined $enc && defined $_ && $enc eq $_;
		}
		$enc;
	};
}

=item I<cs>->B<all>([ I<encoding> ])

Given an I<encoding>, sets every category to it and makes L</diag>
follow L</stderr> again, as the pseudo-category B<all> does; I<cs> is
left as it was if the I<encoding> is unknown.  Returns a new hash
(by reference) of every category and L</diag>, with undef for what is
not set.  L</diag> is undef there unless a mode was set explicitly.

The hash is a copy, and can be given to L</parse> to make another
I<cs> the same.  L</new> cannot take it as a list: a hash has no order,
and L</stderr> set after L</diag> may reset it.

    $other->parse($cs->all);
    my $same = $CS->new->parse($cs->all);

=cut

sub all
{
	my $self = shift;
	if (@_) {
		my ($enc) = @_;
		my $new = $self->new(all => $enc);
		%$self = %$new;
	}
	+{ map { $_ => $self->{$_} } @CATEGORIES, 'diag' };
}

=item I<cs>->B<encoding>( I<category> )

Returns the canonical name of the encoding for a category
in L<Encode>, whether it is set or not: for one that is not, what it
follows (see above) is looked up, as it is when the category is used.
Unlike the accessors, it is never undef.

=cut

sub encoding
{
	my ($self, $name) = @_;
	defined $self->{$name} ? $self->{$name}
		: Encode::find_encoding($LOCALE{$name})->name;
}

sub _say_encoding
{
	my ($self, $name) = @_;
	my $obj = Encode::find_encoding($self->encoding($name));
	$obj->mime_name || $obj->name;
}

# A $SIG{__DIE__} that takes off the ` at FILE line N.' that perl puts
# after a message with no newline (and `, <FH> line N' if there was a
# read): caller provides FILE and N, so a FILE with spaces is no
# guess.  Anything else (an object, or a message that ends otherwise)
# dies as it is.
sub _die_plain
{
	my ($mesg) = @_;
	ref $mesg and die $mesg;
	my (undef, $file, $line) = caller(0);
	my $where = " at $file line $line";
	my $at = rindex($mesg, $where);
	$at >= 0 && substr($mesg, $at + length $where)
		=~ /\A(?:, <.*> (?:line|chunk) \d+)?\.\n\z/s
		and die substr($mesg, 0, $at) . "\n";
	die $mesg;
}

=item I<cs>->B<diag_mode>([ I<mode> ])

The diagnostic display mode (L</diag_name>): C<unicode>, or C<ascii>; or,
given a I<mode>, set it (undef unsets it).  If it is not set, it is
C<unicode>, or C<ascii> when L</stderr> uses ASCII.  This default can be
overridden for diagnostics regardless of their output destination.

=cut

sub diag_mode
{
	my $self = shift;
	if (@_) {
		my ($mode) = @_;
		if (defined $mode) {
			$mode eq 'unicode' || $mode eq 'ascii'
				or die _status 0, "unknown diag mode "
				. "@{[ qq_ascii($mode) ]};"
				. " use `unicode' or `ascii'\n";
			$self->{diag} = $mode;
		}
		else {
			delete $self->{diag};
		}
	}
	return $self->{diag} if defined $self->{diag};
	_is_ascii($self->encoding('stderr')) ? 'ascii' : 'unicode';
}

=item I<cs>->B<initstd>([ I<file> => I<fallback>, ... ][, { B<prog> => I<prog> }])

Configures the standard files (L</stdin>, L</stdout> and L</stderr>) to
use the current code sets, in place of whatever layers they had.  A
I<fallback> is what L<PerlIO::encoding> does with what cannot be encoded
(C<$PerlIO::encoding::fallback>, which is left as it is for the rest).
Dies if one cannot be.

C<Encode::LEAVE_SRC> is taken out of a I<fallback>, and
C<Encode::STOP_AT_PARTIAL> is put in, as L<PerlIO::encoding> 0.30 does;
so C<Encode::FB_PERLQQ> is the same as C<Encode::PERLQQ>.

=item I<cs>->B<reinitstd>([ I<file> => I<fallback>, ... ][, { B<prog> => I<prog> }])

The same as L</initstd> except that streams without an explicit
encoding setting are left unchanged.

=cut

sub initstd
{
	my ($self, @pairs) = @_;
	my $prog = _who(_opt(initstd => \@pairs, 'prog'));
	Carp::croak('initstd: odd number of arguments') if @pairs % 2;
	my %dfl = map { $_ => undef } qw( stdin stdout stderr );
	$self->_initstd($prog, %dfl, @pairs);
}

sub reinitstd
{
	my ($self, @pairs) = @_;
	my $prog = _who(_opt(reinitstd => \@pairs, 'prog'));
	Carp::croak('reinitstd: odd number of arguments') if @pairs % 2;
	$self->_initstd($prog, @pairs);
}

sub _initstd
{
	my ($self, $prog, %fallback) = @_;
	foreach (sort keys %fallback) {
		Carp::croak("${prog}not a standard file: $_") unless $STD{$_};
	}
	foreach my $name (qw( stdin stdout stderr )) {
		next unless exists $fallback{$name};
		my $enc = $self->encoding($name);
		# PerlIO::encoding before 0.30 (perl 5.34) passes the fallback
		# to Encode as it is.  With LEAVE_SRC, Encode does not consume
		# the buffer, so the layer writes or reads the same data again
		# on every flush, without end once it exceeds the buffer.
		# Decoding needs STOP_AT_PARTIAL for characters that span two
		# reads.  0.30 makes both changes itself.
		local $PerlIO::encoding::fallback = ($fallback{$name}
			& ~Encode::LEAVE_SRC()) | Encode::STOP_AT_PARTIAL()
			if defined $fallback{$name};
		binmode $STD{$name}, ":raw:encoding($enc)"
			or die $prog . $self->diag(
			"cannot configure %s to use the %s "
			. "encoding: %m", $name, $enc) . "\n";
	}
	return;
}

=item I<cs>->B<to_fs>( I<name>, ...[, { I<option> => I<value>, ... }] )

=item I<cs>->B<un_fs>( I<bytes>, ...[, { I<option> => I<value>, ... }] )

The I<name>s, character strings, encoded with the file system encoding
(L</filesys>), or the other way around; the first one, in scalar
context.  Dies if one cannot be: we do not make up names for files,
unless told to.  The options are:

=over

=item B<prog> => I<prog>

The program name prefixed to the error (C<prog: cannot encode file
name ...>): the method's name (B<to_fs> or B<un_fs>) unless given;
undef or empty omits the prefix.  The L<Encode> error follows, with
its Perl source location removed.

=item B<check> => I<check>

Optional L<Encode> fallback (defaults to L<Encode/FB_CROAK>).
L<Encode/LEAVE_SRC> is always implied.

=back

    open my $fh, '<', $cs->to_fs($file, { prog => $prog }) or die ...;
    my @names = $cs->un_fs(readdir $dh);

=cut

sub to_fs
{
	my $self = shift;
	$self->_fs(\&Encode::encode, encode => to_fs => @_);
}

sub un_fs
{
	my $self = shift;
	$self->_fs(\&Encode::decode, decode => un_fs => @_);
}

sub _fs
{
	my ($self, $code, $what, $sub, @names) = @_;
	my $opt = _opt($sub => \@names, qw( prog check ));
	my $who = _who($opt, $sub);
	my $enc = $self->encoding('filesys');
	my @new;
	foreach my $name (@names) {
		my ($new, $err) = _code($code, $enc, $name, $opt->{check});
		defined $new or die _status 0, $who
			. "cannot $what file name "
			. (defined $name ? qq_ascii($name) : '<undef>')
			. " in @{[ $self->_say_encoding('filesys') ]}: $err\n";
		push @new, $new;
	}
	wantarray ? @new : $new[0];
}

=item I<cs>->B<un_argv>( I<bytes>, ...[, { I<option> => I<value>, ... }] )

=item I<cs>->B<to_argv>( I<arg>, ...[, { I<option> => I<value>, ... }] )

The arguments, decoded (as L</argv>) or encoded; the first one, in
scalar context.  Dies with the argument index if an argument cannot
be: L</argv> I<n> is the first (C<0> unless given, as for C<$0>),
and so on.  The options are:

=over

=item B<start> => I<n>

What the first argument is called (default: C<0>).

=item B<prog> => I<prog>

The program name prefixed to the error (C<prog: cannot decode argv 1:
...>): the method's name (B<un_argv> or B<to_argv>) unless given;
undef or empty omits the caller.

=item B<check> => I<check>

Optional L<Encode> fallback (defaults to L<Encode/FB_CROAK>).

=back

    my $prog = $cs->un_argv($0);
    my @args = $cs->un_argv(@ARGV, { start => 1, prog => $prog });

=cut

sub un_argv
{
	my $self = shift;
	$self->_code_argv(\&Encode::decode, decode => un_argv => @_);
}

sub to_argv
{
	my $self = shift;
	$self->_code_argv(\&Encode::encode, encode => to_argv => @_);
}

sub _code_argv
{
	my ($self, $code, $what, $sub, @args) = @_;
	my $opt = _opt($sub => \@args, qw( start prog check ));
	my $start = exists $opt->{start} ? $opt->{start} : 0;
	Carp::croak("$sub: start is not a number")
		unless defined $start && $start =~ /\A[0-9]+\z/;
	my $enc = $self->encoding('argv');
	my @new;
	for my $i (0 .. $#args) {
		my ($new, $err) = _code($code, $enc, $args[$i], $opt->{check});
		defined $new or die _status 0, _who($opt, $sub)
			. "cannot $what argv @{[ $start + $i ]}: $err\n";
		push @new, $new;
	}
	wantarray ? @new : $new[0];
}

=item I<cs>->B<decode_argv>([ I<check> ])

=item I<cs>->B<decode_argv>({ I<option> => I<value>, ... })

=item I<cs>->B<encode_argv>([ I<check> ])

=item I<cs>->B<encode_argv>({ I<option> => I<value>, ... })

Decodes or encodes C<@ARGV> using the L</argv> encoding.
The former effectively replaces L<Encode::Locale/decode_argv>.
Options are passed to L</un_argv> and L</to_argv>, with
the difference that B<prog> defaults to the method name
and B<start> defaults to 1.

=cut

sub decode_argv
{
	my ($self, @arg) = @_;
	@ARGV = $self->un_argv(@ARGV, { _argv_opt(decode_argv => @arg), start => 1 });
	return;
}

sub encode_argv
{
	my ($self, @arg) = @_;
	@ARGV = $self->to_argv(@ARGV, { _argv_opt(encode_argv => @arg), start => 1 });
	return;
}

# A check alone, or the options, of decode_argv and encode_argv
sub _argv_opt
{
	my ($who, @arg) = @_;
	return (check => $arg[0], prog => $who) unless ref $arg[0] eq 'HASH';
	my %opt = %{ _opt($who => \@arg, qw( prog check )) };
	exists $opt{prog} or $opt{prog} = $who;
	%opt;
}

=item I<cs>->B<to_env>( I<string>, ...[, { I<option> => I<value>, ... }] )

=item I<cs>->B<un_env>( I<bytes>, ...[, { I<option> => I<value>, ... }] )

B<to_env> encodes each I<string> (a character string) with the
environment encoding (L</env>) and returns the resulting byte strings.
B<un_env> decodes each of the I<bytes> with the same encoding and
returns the resulting character strings.  In scalar context, each
method returns only the result for the first argument.  Neither method
reads or changes C<%ENV>.  Use them for names and values that do not
go through L</getenv> or L</setenv>.

Each method dies if it cannot convert an argument.  The message
contains the argument and the L<Encode> error.  The options are:

=over

=item B<prog> => I<prog>

The program name that starts the error message (C<prog: cannot encode
environment value ...>).  It defaults to the method name (B<to_env> or
B<un_env>).  An undef or empty I<prog> omits the prefix.

=item B<check> => I<check>

The I<check> argument for L<Encode/encode> or L<Encode/decode>.  It
defaults to L<Encode/FB_CROAK>.  L<Encode/LEAVE_SRC> is always implied.

=back

    my $bytes = $cs->to_env($text, { prog => $prog });
    my @text = $cs->un_env(@bytes);

=item I<cs>->B<getenv>( I<name>, ...[, { I<option> => I<value>, ... }] )

Returns the value of each environment variable I<name>, in the same
order.  Each I<name> is a character string.  The method encodes it with
the environment encoding (L</env>) to find the variable, and decodes
the value with the same encoding.  A variable that is not set gives
undef.  In scalar context, the method returns only the first value.

The method dies if it cannot encode a I<name> or decode a value.  The
message contains the I<name> and the L<Encode> error.  It always
encodes a I<name> with L<Encode/FB_CROAK>.  The options are:

=over

=item B<prog> => I<prog>

The program name that starts the error message.  It defaults to
C<getenv>.  An undef or empty I<prog> omits the prefix.

=item B<check> => I<check>

The I<check> argument for L<Encode/decode>, which the method applies to
values only.  It defaults to L<Encode/FB_CROAK>.  L<Encode/LEAVE_SRC>
is always implied.

=back

=item I<cs>->B<setenv>( I<name> => I<value>, ...[, { I<option> => I<value>, ... }] )

Sets each environment variable I<name> to the I<value>.  Both are
character strings.  The method encodes them with the environment
encoding (L</env>).  An undef I<value> removes the variable.

The method dies if it cannot encode a I<name> or a I<value>, in which
case it changes no variable.  The message contains the I<name> and the
L<Encode> error.  The options are the same as for L</getenv>, except
that B<check> is the I<check> argument for L<Encode/encode> and applies
to values only.  The method always encodes a I<name> with
L<Encode/FB_CROAK>.  The default B<prog> is C<setenv>.

=item I<cs>->B<unsetenv>( I<name>, ...[, { B<prog> => I<prog> }] )

Removes each environment variable I<name>.  This is the same as
calling L</setenv> with an undef value for each I<name>.  The method
accepts only the B<prog> option, because it encodes no values.  The
default B<prog> is C<unsetenv>.

=cut

sub to_env
{
	my ($self, @args) = @_;
	$self->_code_env(\&Encode::encode, 'encode' => to_env => @args);
}

sub un_env
{
	my ($self, @args) = @_;
	$self->_code_env(\&Encode::decode, 'decode' => un_env => @args);
}

sub _code_env
{
	my ($self, $code, $verb, $subname, @args) = @_;
	my $kwds = _opt($subname => \@args, qw( prog check ));
	my $prog = _who($kwds, $subname);
	my $enc = $self->encoding('env');
	my @new;
	foreach my $name (@args) {
		my ($new, $err) = _code($code, $enc, $name, $kwds->{check});
		defined $new or die _status 0, $prog
			. "cannot $verb environment value "
			. (defined $name ? qq_ascii($name) : '<undef>')
			. " in @{[ $self->_say_encoding('env') ]}: $err\n";
		push @new, $new;
	}
	wantarray ? @new : $new[0];
}

sub getenv
{
	my ($self, @names) = @_;
	my $opt = _opt(getenv => \@names, qw( prog check ));
	my $who = _who($opt, 'getenv');
	my $enc = $self->encoding('env');
	my @values;
	foreach my $name (@names) {
		my $value = $ENV{ $self->_env_key($enc, $name, $who) };
		if (defined $value) {
			(my $new, my $err) = _code(\&Encode::decode, $enc, $value, $opt->{check});
			defined $new or die _status 0, $who
				. "cannot decode environment variable "
				. (defined $name ? qq_ascii($name) : '<undef>')
				. " in @{[ $self->_say_encoding('env') ]}: $err\n";
			$value = $new;
		}
		push @values, $value;
	}
	wantarray ? @values : $values[0];
}

sub setenv
{
	my ($self, @pairs) = @_;
	my $opt = _opt(setenv => \@pairs, qw( prog check ));
	Carp::croak('setenv: odd number of arguments') if @pairs % 2;
	my $who = _who($opt, 'setenv');
	my $enc = $self->encoding('env');
	my %set;
	while (my ($name, $value) = splice @pairs, 0, 2) {
		my $key = $self->_env_key($enc, $name, $who);
		if (defined $value) {
			my ($bytes, $err) = _code(\&Encode::encode, $enc, $value, $opt->{check});
			defined $bytes or die _status 0, $who
				. "cannot encode the value of environment variable "
				. (defined $name ? qq_ascii($name) : '<undef>')
				. " in @{[ $self->_say_encoding('env') ]}: $err\n";
			$value = $bytes;
		}
		$set{$key} = $value;
	}
	while (my ($key, $value) = each %set) {
		defined $value ? $ENV{$key} = $value : delete $ENV{$key};
	}
	return;
}

sub unsetenv
{
	my ($self, @names) = @_;
	my $opt = _opt(unsetenv => \@names, 'prog');
	$self->setenv((map { $_ => undef } @names),
		{ prog => exists $opt->{prog} ? $opt->{prog} : 'unsetenv' });
	return;
}

sub _env_key
{
	my ($self, $enc, $name, $who) = @_;
	Carp::croak('undefined environment variable name') unless defined $name;
	my ($key, $err) = _code(\&Encode::encode, $enc, $name);
	defined $key or die _status 0, $who
		. "cannot encode environment variable name "
		. (defined $name ? qq_ascii($name) : '<undef>')
		. " in @{[ $self->_say_encoding('env') ]}: $err\n";
	$key;
}

# The options at the end of a list, { name => value }, by these names
sub _opt
{
	my ($who, $args, @names) = @_;
	return {} unless @$args && ref $args->[-1] eq 'HASH';
	my $opt = pop @$args;
	my %ok = map { $_ => 1 } @names;
	foreach (sort keys %$opt) {
		Carp::croak("$who: unknown option $_") unless $ok{$_};
	}
	$opt;
}

# prog => ..., of those options: "prog: ", or ''; if there is no
# prog => at all, the $default (a method's own name), if given
sub _who
{
	my ($opt, $default) = @_;
	my $prog = exists $opt->{prog} ? $opt->{prog} : $default;
	defined $prog && length $prog ? "$prog: " : '';
}

# Preserve the source and return encoding errors to the caller.
sub _code
{
	my ($code, $enc, $src, $check) = @_;
	$check = $CHECK unless defined $check;
	my $copy = $src;
	my $res = eval {
		local $SIG{__DIE__} = \&_die_plain;
		$code->($enc, $copy, $check);
	};
	return ($res) if defined $res;
	if ($@ eq '') {
		(undef, 'undefined');
	} else {
		chomp (my $err = $@);
		(undef, $err);
	}
}

=item I<cs>->B<diag_name>( I<name>, B<soft> => 0, B<perl> => 0 )

I<name>, for diagnostics C<`name'> if it is all printable ASCII
but for C<`> and C<'> (which would confuse the quotes), and
quoted as Perl would otherwise, with escapes (C<\n>, C<\x{a0}>) for
what would not show.  Under L</diag_mode> C<ascii>, that is all but
printable ASCII; under C<unicode>, it is only controls, separators
and the like (C<\p{C}> and C<\p{Z}>, but for the ASCII space), and
characters L</stderr> cannot encode.

If B<soft> is true, whole words are interpolated verbatim without
quoting.  If B<perl> is true, a perl-ish qq string is returned as
a fallback.

=cut

sub diag_name
{
	local ($!, $^E, $@, $?, $.);
	local $_ = $_;
	local $/ = $/;
	my ($self, $name, %opt) = @_;
	return undef unless defined $name;
	# A surrogate fails both tests below, but before Perl 5.14 the
	# tests die on it.
	my $plain = CAN_REGEX_SURROGATE() || !_has_surrogate($name);
	if ($plain && $opt{soft}) {
		# colons are usually separators and are
		# therefore "too dangerous" to be included
		# here :c
		#
		# Backslashes are alright though... (also
		# because DOS uses them for file sep, so)
		# A more practical reason though: PERLQQ-
		# fallback ASCII strings are preserved.
		if ($self->diag_mode eq 'ascii'
			? $name =~ /\A[A-Za-z0-9_\.\-\\\/]+\z/
			: $name =~ /\A[\w\.\-\\\/]+\z/)
		{
			return $name;
		}
	}
	if ($plain && !$opt{perl} && $name =~ /\A(?:(?![`'])[\x20-\x7e])*\z/) {
		return "`$name'";
	}
	$self->diag_mode eq 'ascii' ? qq_ascii($name)
		: qq_unicode($name, $self->encoding('stderr'));
}

=item I<cs>->B<diag>( I<format>, I<arg>, ... )

Returns the I<format> with each conversion replaced by text for the
next I<arg>.  The format follows L<perlfunc/sprintf>, with these
conversions:

=over

=item C<%q>

The L</diag_name> of the I<arg>.  The result is a quoted string such as
C<`foo bar'>, or a Perl string with escapes if the I<arg> contains
characters that do not show.  Use C<%q> for names of files, programs,
and other values that an error message quotes.

=item C<%#q>

The same as C<%q>, except that an I<arg> made only of letters, digits,
and the characters C<_.-\/> is not quoted (the B<soft> option of
L</diag_name>).  With L</diag_mode> C<ascii>, only ASCII letters and
digits count.

=item C<%Q>, C<%#Q>

The same as C<%q> and C<%#q>, except that the result is a Perl string
in double quotes, and never C<`...'> (the B<perl> option of
L</diag_name>).  With C<#>, an I<arg> that needs no quoting is still
left as it is.

=item C<%s>

The I<arg> as it is, or an empty string if the I<arg> is undef.

=item C<%d>, C<%i>, C<%u>, C<%o>, C<%x>, C<%X>

The I<arg> formatted as L<perlfunc/sprintf> formats it.

=item C<%m>

The message for C<$!>, as it was when B<diag> was called.  This
conversion takes no I<arg>.

=item C<%%>

A C<%> character.

=back

A conversion may name its I<arg> by position, as in C<%2$s %1$q>, so
that a translation can reorder the arguments.  Conversions without a
position take the next I<arg> in order, as in sprintf.  Flags, widths,
and precisions work as in sprintf (C<%-10q>).  B<diag> dies on any
other conversion, and on a conversion that has no I<arg>.

C<$!> is formatted in the locale language, as Perl formats it in the
scope of C<use locale> (from 5.22; before, always), and is decoded
from the locale's code set (L<Encode::Locale>), if perl has not.

Characters that L</stderr> cannot encode in I<format>, a C<%s> argument,
or C<%m> are escaped (C<\x{7092}>), as C<FB_PERLQQ> would have
it; so that the message can be printed, whatever L</stderr> was opened
with, and the more so if it dies.

=cut

sub diag
{
	my $errno = 0 + $!;
	local ($!, $^E, $@, $?, $.);
	local $_ = $_;
	local $/ = $/;
	my ($self, $format, @args) = @_;
	my $enc = $self->encoding('stderr');
	# Expand %m and %% before sprintf, and number the remaining conversions.
	# Give each conversion its own argument because %1$q and %1$s format
	# the same value differently.
	my $out = '';
	my @out;
	my $next = 0;
	pos $format = 0;
	while ($format =~ /\G([^%]*)%(?:([1-9][0-9]*)\$)?([-+ 0#]*[0-9]*(?:\.[0-9]+)?)(.?)/gcs)
	{
		my ($text, $pos, $flags, $conv) = ($1, $2, $3, $4);
		$out .= _perlqq($enc, $text);
		my $spec = '%' . (defined $pos ? "$pos\$" : '') . $flags . $conv;
		if ($conv eq '%' || $conv eq 'm') {
			$spec eq "%$conv" or Carp::croak("diag: unknown conversion $spec");
			(my $formatted = ($conv eq '%') ? '%'
				: _perlqq($enc, _strerror($errno))) =~ s/%/%%/g;
			$out .= $formatted;
		}
		elsif ($conv =~ /\A[sqdiuoxQX]\z/) {
			my $i = defined $pos ? $pos - 1 : $next++;
			$i < @args or Carp::croak("diag: missing argument for $spec");
			my $arg = $args[$i];
			if ($conv eq 'q' || $conv eq 'Q') {
				my $name = $self->diag_name($arg,
					soft => 0 + ($flags =~ /#/),
					perl => $conv eq 'Q');
				($arg, $conv) = ($name, 's');
			}
			elsif ($conv eq 's') {
				$arg = defined $arg ? _perlqq($enc, $arg) : '';
			}
			push @out, $arg;
			$out .= '%' . @out . '$' . $flags . $conv;
		}
		else {
			Carp::croak("diag: unknown conversion $spec");
		}
	}
	sprintf $out . _perlqq($enc, substr($format, pos $format)), @out;
}

=item I<cs>->B<tagmsg>( I<prog>, I<mesg>[, B<fmt> => "%#q: "] )

Prepend each line of the message with C<< diag("%#q: ", I<prog>) >>,
and end it with a newline (just one: a newline already at the end of
I<mesg> is not another line).  This seems common enough to warrant a
special method.

If I<prog> is missing or empty, return the message itself
(terminated by a newline).  The format may be overridden
by supplying a custom B<fmt>.

Since I<mesg> is chomped, consecutive calls to B<tagmsg> can be
chained to prepend more messages.

=cut

sub tagmsg
{
	local ($!, $^E, $@, $?, $.);
	local $_ = $_;
	local $/ = "\n";
	my ($self, $prog, $mesg, %opt) = @_;
	my $fmt = defined $opt{fmt} ? $opt{fmt} : "%#q: ";
	chomp $mesg;
	return "$mesg$/" unless defined $prog && length $prog;
	my $tag = $self->diag($fmt, $prog);
	$mesg =~ s/^/$tag/gm;
	"$mesg$/";
}

# The message for errno, in the language of the locale.  Perl 5.22 and
# later localize it only under `use locale'; earlier Perls always do.
# Perl 5.22 and later return a character string only if the locale uses
# UTF-8.  In every other case the message is bytes in the locale's code
# set, so we decode it here.
sub _strerror
{
	local $!;
	my ($errno) = @_;
	$! = $errno;
	my $msg = do { use if $] >= 5.022, locale => ':messages'; "$!"; };
	return $msg if Encode::is_utf8($msg) || $msg !~ /[^\x00-\x7f]/;
	my ($s) = _code(\&Encode::decode, 'locale', $msg);
	defined $s ? $s : Encode::decode('locale', $msg, Encode::FB_PERLQQ());
}

# Whether the encoding can represent all of the string
sub _ok
{
	my ($enc, $s) = @_;
	defined((_code(\&Encode::encode, $enc, $s))[0]);
}

# Before Perl 5.14, a character class dies with "Malformed UTF-8
# character (fatal)" when it meets a surrogate.  split, ord and substr
# work on surrogates, so those Perls split the string at each surrogate
# and run the regex only on the text between them.
use constant CAN_REGEX_SURROGATE => $] >= 5.014;

# Join $run->(TEXT) for each run of text without a surrogate and
# $one->(CHAR) for each surrogate.
sub _by_surrogate
{
	my ($run, $one, $s) = @_;
	return $run->($s) unless _has_surrogate($s);
	my ($out, $text) = ('', '');
	foreach my $c (split //, $s) {
		my $o = ord $c;
		if ($o >= 0xD800 && $o <= 0xDFFF) {
			$out .= $run->($text) . $one->($c);
			$text = '';
		} else {
			$text .= $c;
		}
	}
	$out . $run->($text);
}

# Surrogates are \xED\xA0\x80 to \xED\xBF\xBF in UTF-8.  A regex on
# those bytes does not die.
sub _has_surrogate
{
	my ($s) = @_;
	return 0 unless Encode::is_utf8($s);
	utf8::encode($s);
	$s =~ /\xED[\xA0-\xBF]/;
}

sub _qq_surrogate { sprintf '\x{%x}', ord $_[0] }

# The string, with what the encoding cannot represent escaped as \x{...}
sub _perlqq
{
	my ($enc, $s) = @_;
	return _perlqq_run($enc, $s) if CAN_REGEX_SURROGATE();
	_by_surrogate(sub { _perlqq_run($enc, $_[0]) },
		sub { _ok($enc, $_[0]) ? $_[0] : _qq_surrogate($_[0]) }, $s);
}

sub _perlqq_run
{
	my ($enc, $s) = @_;
	return $s if $s =~ /\A[\x00-\x7f]*\z/ || _ok($enc, $s);
	$s =~ s/([^\x00-\x7f])/_ok($enc, $1) ? $1 : sprintf('\x{%x}', ord $1)/ge;
	$s;
}

# A character as qq_ascii escapes it: by name if it has one, else \x{...}
my %NAMED = ("\t" => '\t', "\n" => '\n', "\r" => '\r', "\f" => '\f',
	"\b" => '\b', "\a" => '\a', "\e" => '\e');

sub _qq_char
{
	my ($c) = @_;
	return "\\$c" if $c =~ /["\\\$\@]/;
	return $NAMED{$c} if exists $NAMED{$c};
	sprintf '\x{%x}', ord $c;
}

=back

=head1 FUNCTIONS

=over

=item B<qq_ascii>( I<string> )

Not a method.  I<string> in double quotes, as Perl would quote it,
with an escape (C<\n>, C<\x{a0}>, C<\">, C<\$>) for all but printable
ASCII and for what Perl would take for something else.  The result is
printable ASCII, and the same for the same characters, however perl
stores them (L<Data::Dumper> with C<Useqq> represents some characters in octal, and
only for some strings).  Return undef if I<string> is undef.

=cut

sub qq_ascii
{
	my ($s) = @_;
	return undef unless defined $s;
	my $q = CAN_REGEX_SURROGATE() ? _qq_ascii($s)
		: _by_surrogate(\&_qq_ascii, \&_qq_surrogate, $s);
	qq{"$q"};
}

sub _qq_ascii
{
	(my $q = $_[0]) =~ s/([^\x20-\x7e]|["\\\$\@])/_qq_char($1)/ge;
	$q;
}

=item B<qq_unicode>( I<string> [, I<encoding> ] )

Not a method.  Like L</qq_ascii>, but only what would not show is
escaped (controls, separators and the like: C<\p{C}> and C<\p{Z}>,
but for the ASCII space), and what I<encoding> (a name that
L<Encode> supports) cannot represent.  Without an I<encoding>, every other
character is preserved.  Return undef if I<string> is undef.

=cut

# (This is inspired by Python str.isprintable())
sub qq_unicode
{
	local ($!, $^E, $@, $?, $.);
	local $_ = $_;
	local $/ = $/;
	my ($s, $enc) = @_;
	return undef unless defined $s;
	my $q = CAN_REGEX_SURROGATE() ? _qq_unicode($s, $enc)
		: _by_surrogate(sub { _qq_unicode($_[0], $enc) }, \&_qq_surrogate, $s);
	qq{"$q"};
}

sub _qq_unicode
{
	my ($s, $enc) = @_;
	(my $q = $s) =~ s{((?! )[\p{C}\p{Z}]|["\\\$\@])|([^\x00-\x7f])}{
		defined $1
			? _qq_char($1)
			: !defined $enc || _ok($enc, $2)
			? $2
			: _qq_char($2)
	}ge;
	$q;
}

=back

=head1 SEE ALSO

L<Encode>, L<Encode::Locale>, L<PerlIO::encoding>

=cut

1;
