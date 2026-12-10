package RdKw::L10N::TextDomain;

use 5.008;
use strict;
use warnings;

use version 0.9913;
our $VERSION = '0.00_00';
$VERSION = version->parse( $VERSION );

=head1 NAME

L10N::TextDomain - UTF-8 gettext text domain

=head1 SYNOPSIS

    # Read $DOMAIN and $LOCALEDIR from this optional module:
    use RdKw::L10N::TextDomain ':module' => 'RdKw::WwW::SiteConf::L10N';

    # or as they are given:
    use RdKw::L10N::TextDomain 'siteconf', '/usr/local/share/locale';

    die diag(__("cannot open file %q: %m"), $file) . "\n";
    print __n("one file", "%d files", $n);
    print __p("menu", "Open");
    print __np("menu", "one file", "%d files", $n);
    our @HELP = ( N__("This help message"), ... );   # __ them later

=head1 DESCRIPTION

Imports L</__>, L</__n>, L</__p>, L</__np> and L</N__> into the caller's
package for one text domain.  When L<Locale::Messages> (libintl-perl)
1.17 or later and a matching
catalog are available, messages are translated into the locale language.
Otherwise, the original message IDs are returned.  Callers use the same
functions in either case; Perl alone is sufficient for the fallback.

Messages are character strings on input and output.  The domain is bound
to UTF-8 regardless of C<OUTPUT_CHARSET> or the locale encoding.  Message
IDs are encoded before calling gettext, and its results are decoded.
Both conversions are strict: invalid UTF-8 in a catalog is an error.
C<$!>, C<$^E>, C<$@>, C<$?>, C<$.>, C<$_> and C<$/> are preserved
across gettext calls.  A failed catalog lookup cannot replace the error
later formatted by C<%m> in L<RdKw::I18N::CodeSets/diag>.

=over

=item C<use RdKw::L10N::TextDomain ':module' =E<gt> I<module>;>

The domain is I<module>'s C<$DOMAIN>, and its catalogs are in its
C<$LOCALEDIR> (as encoded bytes).  If
I<module> cannot be loaded (it is not installed, or not built), or
does not define C<$DOMAIN>, no catalogs are used and the original
message IDs are returned.

=item C<use RdKw::L10N::TextDomain> I<domain>[, I<localedir>]C<;>

The domain is I<domain>, and its catalogs are in I<localedir>, or
wherever gettext looks for them, if that is not given (or undef).

=back

Dies on anything else.

=head1 FUNCTIONS

In all of the following, I<msgctxt> and I<msgid> are UTF-8 strings whose encoded
bytes will constitute the real msgid.  The distinction is subtle,
but will matter if non-ASCII characters are used.

=over

=item B<__>( I<msgid> )

The message, in the language of the locale.

=item B<__n>( I<msgid>, I<msgid_plural>, I<n> )

The message for I<n> of something, in the language of the locale: by
default, I<msgid> if I<n> is 1, and I<msgid_plural> if not.

=item B<__p>( I<msgctxt>, I<msgid> )

Like L</__>, but for I<msgid> in the context I<msgctxt>.

=item B<__np>( I<msgctxt>, I<msgid>, I<msgid_plural>, I<n> )

Like L</__n>, but for I<msgid> in the context I<msgctxt>.

=item B<N__>( I<msgid> )

I<msgid>, as it is, but marked for L<xgettext(1)> (C<-kN__>) to know of,
for a message that will be translated later by L</__>.

=back

The keywords for L<xgettext(1)> are
C<-k__ -k__n:1,2 -k__p:1c,2 -k__np:1c,2,3 -kN__>.

=cut

use Carp ();
use Encode ();

my $CHECK = Encode::FB_CROAK() | Encode::LEAVE_SRC();

sub import
{
	my $class = shift;
	my $pkg = caller;
	my $usage = "usage: use $class DOMAIN[, LOCALEDIR] | ':module' => MODULE";
	my ($domain, $dir);
	if (@_ && defined $_[0] && $_[0] =~ /\A:/) {
		my ($opt, $mod) = @_;
		$opt eq ':module' && @_ == 2 or Carp::croak($usage);
		defined $mod && $mod =~ /\A\w+(?:::\w+)*\z/
			or Carp::croak("$class: bad module name for :module");
		($domain, $dir) = _of_module($mod);
	}
	else {
		@_ == 1 || @_ == 2 or Carp::croak($usage);
		($domain, $dir) = @_;
		defined $domain && length $domain
			or Carp::croak("$class: no domain");
	}
	my %sub = _subs($domain, $dir);
	no strict 'refs';
	*{"${pkg}::$_"} = $sub{$_} for keys %sub;
}

# Catalog configuration is optional; an unavailable module disables translation.
sub _of_module
{
	my ($mod) = @_;
	(my $file = "$mod.pm") =~ s{::}{/}g;
	# Report module warnings only when loading succeeds.
	my @warn;
	my $ok = do {
		local $SIG{__WARN__} = sub { push @warn, @_; };
		eval { require $file; 1; };
	};
	$ok or return;
	warn @warn if @warn;
	no strict 'refs';
	my $domain = ${"${mod}::DOMAIN"};
	defined $domain && length $domain or return;
	($domain, ${"${mod}::LOCALEDIR"});
}

# Fall back to source messages when catalogs cannot be used.
sub _subs
{
	my ($domain, $dir) = @_;
	my %sub = ( N__ => sub { $_[0]; } );
	if (defined $domain && eval {
		require Locale::Messages;
		Locale::Messages->VERSION(1.17);
		Locale::Messages::bindtextdomain($domain, $dir) if defined $dir;
		Locale::Messages::bind_textdomain_codeset($domain, 'UTF-8');
		1;
	}) {
		$sub{__} = _gettext($domain, dgettext => 1);
		$sub{__n} = _gettext($domain, dngettext => 2);
		$sub{__p} = _gettext($domain, dpgettext => 2);
		$sub{__np} = _gettext($domain, dnpgettext => 3);
	}
	else {
		$sub{__} = sub { $_[0]; };
		$sub{__n} = sub { $_[2] == 1 ? $_[0] : $_[1]; };
		$sub{__p} = sub { $_[1]; };
		$sub{__np} = sub { $_[3] == 1 ? $_[1] : $_[2]; };
	}
	%sub;
}

# The first $nstr arguments are strings to encode; any rest is a count.
# The function is looked up at each call, so tests can replace it.
sub _gettext
{
	my ($domain, $name, $nstr) = @_;
	sub {
		local ($!, $^E, $@, $?, $.);
		local $_ = $_;
		local $/ = $/;
		my @arg = @_;
		$arg[$_] = Encode::encode('UTF-8', $arg[$_], $CHECK)
			foreach 0 .. $nstr - 1;
		Encode::decode('UTF-8',
			(\&{"Locale::Messages::$name"})->($domain, @arg), $CHECK);
	};
}

=head1 SEE ALSO

L<Locale::Messages>, L<Locale::TextDomain> (which this is not: it
returns messages in the locale's encoding, and has no fallbacks)

=cut

1;
