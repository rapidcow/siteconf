package RdKw::WwW::GenLib;

use 5.008;
use strict;
use warnings;

use version 0.9913;
our $VERSION = '0.03_00';
$VERSION = version->parse( $VERSION );

use Exporter ();
our @ISA = qw( Exporter );

=head1 NAME

WwW::GenLib - static web site generation library

=head1 SYNOPSIS

    use RdKw::WwW::GenGenLib 0.01_00 qw( load_opts );
    use RdKw::WwW::GenLib 0.03_00 qw(
        parse_base locate file2uri uri2file );

    my %O = load_opts($Bdir, pick => [ 'www/site_url', 'www/base_url' ],
        optional => 1, nullable => 1);
    # Usually this is checked at `./configure' time,
    # but it doesn't hurt to check again...
    parse_base($O{'www/site_url'}, $O{'www/base_url'});

    # In file ${a}/html/blog/r\x{e9}sum\x{e9}.html...
    my $path = file2uri("blog/r\x{e9}sum\x{e9}.html");
    locate($O{'www/site_url'}, $O{'www/base_url'}, $path, 'index.html');
        # ../index.html
    locate($O{'www/site_url'}, $O{'www/base_url'}, $path, '//');
        # https://example.org/~me/
    uri2file($path);
        # blog/r\x{e9}sum\x{e9}.html

=head1 DESCRIPTION

This module now holds the web-specific stuff only.
See L<RdKw::WwW::GenGenLib> for the subroutines
that have moved.

=cut

use File::Basename qw( dirname basename );
use File::Compare ();
use File::Spec ();
use URI ();
use URI::file ();
use URI::Escape qw( uri_unescape );

# Import locale and set up gettext.
use RdKw::I18N::CodeSets ();
use RdKw::I18N::CodeSets::Functions qw( diag tagmsg );
use RdKw::L10N::TextDomain ':module' => 'RdKw::WwW::SiteConf::L10N';

sub _status { $! = 0; $? = shift; @_; }

our @EXPORT_OK = qw(
	locate
	relapath joinpath
	file2uri uri2file
	parse_base
);

=head1 ROUTINES

Subroutines are not exported unless imported
on demand.

=over

=item B<locate> I<site_url>, I<base_url>, I<base>, I<spec>...

A link from the page at I<base> to I<spec>.  This is the C<locate>
function of the web preset's renderer (see
L<RdKw::WwW::SiteConf::Render/WEB PRESET>), which passes the options
C<www.site_url> and C<www.base_url>, and the page's path as I<base>.
I<site_url> and I<base_url> are as L</parse_base> leaves them.  Each
may be undef if no I<spec> needs it.  A I<spec> that begins with C</>
needs I<base_url>, and one that begins with C<//> needs I<site_url> as
well.  Without them, C<locate> dies with C<undefined site_url> or
C<undefined base_url>, in that order.  The message has no prefix.

I<base> may be undef too, if I<spec> begins with C</> or C<//> and does
not go on with a C<.> or C<..> segment.  Any other I<spec> is relative
to I<base>, and C<locate> dies with C<undefined base> without it.

I<base> and I<spec> are URI paths, so a character that is not ASCII
must be escaped (L</file2uri> does this).  I<base> is from the root of
the site, such as C<blog/post.html>.  What I<spec> is from depends on
how it begins:

=over

=item C<x> (none of the below)

From the root of the site.  The result is relative to I<base>:
C<locate($site, $base, 'blog/post.html', 'index.html')> is
C<../index.html>.

=item C<./x> or C<../x>

From I<base>, and the result is relative to I<base>: from
C<blog/post.html>, C<./pic.png> is C<pic.png>.

=item C</x>

From C<base_url>, as an absolute path: with C<base_url> C</~me/>,
C</x> is C</~me/x>.

=item C<//x>

From C<site_url> and C<base_url>, as a full URL: with C<site_url>
C<https://example.org> as well, C<//x> is C<https://example.org/~me/x>,
and C<//> is C<https://example.org/~me/>.

=back

A trailing slash names a directory, and none names a file, as in a web
browser.  From C<blog/post.html>, C<blog/> is C<.>, the directory the
page is in, while C<blog> is C<../blog>, a file with the name C<blog> in the root of
the site.  Link to a directory with its slash.  The empty I<spec>
is the root of the site: C<..> from C<blog/post.html>, and C<.> from
C<index.html>.

When I<spec> is I<base> itself, the result is the empty string.  That
is a link to the same page, and it stays one when a query or a
fragment follows it: C<locate($site, $base, $here, $here) . '?page=2'> is
C<?page=2>, which asks this page again with another query, wherever
the page is.  A page with a form, or one made by a CGI script, can link
to itself this way.

More than one I<spec> are joined in order: each is resolved against
the one before it, as a relative link would be.  So C<a/>, C<b> is
C<a/b>, while C<a>, C<b> is C<b>, and C<locate($site, $base, $here,
'//', 'blog/')> is the URL of F<blog/>.

Relative specifications are preserved since 0.0202.  Variadic
specifications, an optional options hash (defaulting C<site_url>
to the empty string and C<base_url> to C</>), and relative components following an absolute
or site-relative specification are supported since 0.0203.

Since 0.03_00, I<site_url> and I<base_url> are the first two arguments,
in place of the options hash.  An undef I<site_url> or I<base_url> is
an error where a I<spec> needs it: it is no longer the empty string or
C</>.  Likewise, an undef I<base> is no longer the empty string.

=cut

sub locate
{
	my ($site_url, $base_url, $base, $spec, @spec) = @_;
	defined $spec or $spec = '';

	unless ($spec =~ s!\A/(/?)!!) {
		# render's path inference may fail (or set to
		# undef intentionally for non-WWW documents).
		# It is an error to relative links then; so do
		# not let relapath see it.
		defined $base or die _status 0, tagmsg(undef,
			diag(__("undefined %s"), 'base'));
		my $path = ($spec =~ /\A\.\.?(?:\/|\z)/)
			? joinpath($base, $spec, @spec)
			: joinpath("", $spec, @spec);
		return relapath($path => $base);
	}

	my $slash = !!$1;
	!$slash || defined $site_url
		or die _status 0, tagmsg(undef,
		diag(__("undefined %s"), 'site_url'));
	defined $base_url
		or die _status 0, tagmsg(undef,
		diag(__("undefined %s"), 'base_url'));
	(my $burl = $base_url) =~ s/\A\///;
	my $path = '/' . joinpath($burl, '.')
		. joinpath( do {
			if ($spec =~ /\A\.\.?(?:\/|\z)/) {
				# Reject undef $base here too.
				defined $base or die _status 0, tagmsg(undef,
					diag(__("undefined %s"), 'base'));
				($base, $spec, @spec);
			}
			else {
				($spec, @spec);
			}
		} );
	if ($slash) {
		return $site_url . $path;
	}
	return $path;
}

=item B<relapath> I<path>, I<base>

Write a path to I<path> relative to I<base>.  It's as
simple as that.  Of course, like web browsers, there is
the notion of the "current directory".  That is, the
trailing slash (all of them!) will be honored, and the
lack of one will be taken to indicate a directory
(formally a path with an empty trailing segment).

Since 0.0203, leading C<./> has no special treatment and trailing
slashes are no longer collapsed.

Since 0.03_00, if I<path> is the directory that I<base> is in, the
result is C<.> rather than the empty string (which, like in a web
browser, means I<base> itself).  So I<base> joined with the result
is always I<path>.  For the same reason, the result never begins with a
slash: C<a//> from C<a/b> is C<./>, and C<a//x> is C<.//x>.

=cut

sub relapath
{
	my ($path, $base) = @_;
	# Splitting an empty string gives () normally.
	# However, we want (''), since the empty path
	# represents the root directory and has to be
	# level with other top-level files.
	my @path = length $path ? split('/', $path, -1) : ('');
	my @base = length $base ? split('/', $base, -1) : ('');

	my $comm = 0;
COMM:	while () {
		# (Adapted from Claude's patch.)
		# When the operands are related by being
		# strict sub-paths, only the last index we
		# visited was actually common, not where
		# $comm is at presently.  The one exception
		# being if we never checked any path at all
		# (i.e. $comm == 0, and one operand is root).
		unless ($comm < @path) {
			--($comm) if $comm && $comm < @base;
			last COMM;
		}
		unless ($comm < @base) {
			--($comm) if $comm && $comm < @path;
			last COMM;
		}
		my $pathpart = uri_unescape ($path[$comm]);
		my $basepart = uri_unescape ($base[$comm]);
		last COMM if $pathpart ne $basepart;
	}
	continue {
		++($comm);
	}

	# This accounts for the trailing slash in @base, where
	# we're "leaving" a directory with a single file whose
	# name is the empty string, e.g. ('dir', 'path', '').
	#
	# And of course Perl is forgiving when it comes to
	# @list x $NEGATIVE, but in the case where all paths
	# line up, make $upupup at least 0.
	my $upupup = (@base - $comm || 1) - 1;

	# The next bit is self-explanatory.  We just append the
	# non-common parts after the common part is over...
	# (again, trailing slash will be dealt with, if it ever
	# shows up in $path -- that will just be an empty
	# component concatenated with a bunch of "/"'s.)
	my @rest = @path[$comm..$#path];

	# (Contributed by Anthropic Claude.)
	# Only `..'s and empty segments: the first empty segment
	# is the trailing slash that `..' does not need.
	pop @rest if $upupup && @rest && !grep { length } @rest;

	# join('/', '') is indistinguisable from join('/', ()),
	# even if the latter stores a difference by one segment:
	# between @path as a directory and @base as a file in
	# that directory.  In that case, replace @rest with ('.').
	#
	# More empty segments would make the result begin with a
	# slash, which a web browser takes for the root of the host.
	# `.' stands for the first of them if there is nothing else,
	# as `..' does above; it has to precede them if a name follows.
	if (!$upupup && @rest && $rest[0] eq '') {
		shift @rest unless grep { length } @rest;
		unshift @rest, '.';
	}
	join '/', ('..') x $upupup, @rest;
}

=item B<joinpath> I<base>, I<spec>...

Reverse operation of L</relapath>.  This is
typically called something like "resolve" in
URL libraries, but I call things my way. >:)

Added in 0.0203.

=cut

sub joinpath
{
	my $base = shift;
	my @base = split('/', $base, -1);
	foreach my $spec (@_) {
		my @path = split('/', $spec, -1);
		@path or next;
		# All segments in the base path
		# are semantically significant.
		# We won't question that...
		pop @base if @base;
		my $dot = 0;
COMP:		while (@path) {
			my $comp = $path[0];
			if ($comp eq '..') {
				pop @base;
				shift @path;
				$dot = 1;
				next;
			}
			if ($comp eq '.') {
				shift @path;
				$dot = 1;
				next;
			}
			while (@path
				&& $path[0] ne '..'
				&& $path[0] ne '.')
			{
				# Keep $dot set only while the last non-
				# empty segment was `.' or `..'.  Empty
				# segments preserve it, but must not set
				# it again.  Any intervening non-empty
				# segment resets this permanently.
				$dot = $dot && $path[0] eq '';
				push @base, shift @path;
			}
		}
		# Path under directory
		push @base, ('') if $dot && @base;
	}
	join '/', @base;
}

=item B<file2uri> I<file>[, B<os> => 'Unix', B<prog> => 'file2uri' ]

Write the relative file path I<file> as a URI.  I<file> is
a Unicode string (not the octets the file system uses), and
its characters are written as UTF-8 escapes: C<r\x{e9}> gives
C<r%C3%A9>.  It dies if I<file> cannot be encoded as UTF-8
(e.g. a lone surrogate) or if it is an absolute path.
An undef I<file> gives undef.

B<os> is the system whose file names I<file> follows, as
in L<URI::file>; it defaults to C<'Unix'>; pass C<$^O>
or C<undef> if you explicitly want it in your operating system's
representation (though this may break various parts of GenGenLib).
For example, C<a\b> on C<MSWin32> gives C<a/b>.

Added in 0.03_00.

=cut

# file2uri and uri2file use UTF-8 regardless of the file system encoding.
# Initialize this encoding context on first use.
my $cs_utf8;
sub _cs_utf8 { $cs_utf8 ||= RdKw::I18N::CodeSets->new(filesys => 'UTF-8'); }

sub file2uri
{
	my ($file, %kwds) = @_;
	return undef unless defined $file;
	my $os = !exists $kwds{os} ? 'Unix' :
		defined $kwds{os} ? $kwds{os} : $^O;
	my $prog = exists $kwds{prog} ? $kwds{prog} : 'file2uri';
	File::Spec->file_name_is_absolute($file)
		and die _status 0, tagmsg($prog => __("absolute path"));
	# URI::file->new alone escapes Latin-1 characters
	# as one Latin-1 octet or as UTF-8, depending on the
	# internal utf8 flag (see URI::Escape::escape_char).
	# We have control over what we accept.  Encode it to
	# UTF-8 so it is safe for URI::file->new to consume.
	# (Notably, this does not obey the filesys codeset,
	# since this is a URI and URIs are always UTF-8. ;)
	my $octets = _cs_utf8()->to_fs($file, { prog => $prog });
	URI::file->new($octets, $os)->as_string;
}

=item B<uri2file> I<uri>[, B<os> => 'Unix', B<prog> => 'uri2file' ]

Reverse operation of L</file2uri>: the file name, as a Unicode
string, that I<uri> names on B<os> (default C<'Unix'> like
L</file2uri>.  Pass C<$^O> or C<undef> if you explicitly want it
in your operating system's representation.)
Escapes are decoded as UTF-8, in either case of hex digits.
Die if I<uri> names no file on B<os> (e.g. C<a%2Fb>, a name
with a slash in it), if the escapes are not UTF-8 (e.g. C<r%E9>),
or if the file path is absolute.  An undef I<uri> gives undef.

Added in 0.03_00.

=cut

sub uri2file
{
	my ($uri, %kwds) = @_;
	return undef unless defined $uri;
	my $os = !exists $kwds{os} ? 'Unix' :
		defined $kwds{os} ? $kwds{os} : $^O;
	my $prog = exists $kwds{prog} ? $kwds{prog} : 'uri2file';
	my $octets = URI->new($uri, 'file')->file($os);
	defined $octets or die _status 0, tagmsg($prog => diag(__(
		# HEY! %#q is the operating system.
		"%q: URI not representable in %#q"),
		$uri, $os));
	my $file = _cs_utf8()->un_fs($octets, { prog => $prog });
	File::Spec->file_name_is_absolute($file)
		and die _status 0, tagmsg($prog => __("absolute path"));
	$file;
}

=item B<parse_base> I<site_url>, I<base_url>[, B<prog> => 'parse_base' ]

Sanitize, normalize, and whine about user-supplied
I<site_url> and I<base_url>, such as the options
C<www.site_url> and C<www.base_url>.
Both arguments are replaced with their normal forms:

    parse_base($O{'www/site_url'}, $O{'www/base_url'});

I<site_url> is a URL with a scheme (C<https://example.org/~me/>), or the
empty string, for links that are relative to the origin, whatever it is.
It may not be a path without a scheme: for that, give the empty
I<site_url> and the path as I<base_url>.  Its normal form has no path,
query or fragment.  It may be undef if I<base_url> is neither undef nor
empty, and stays undef then: L</locate> then makes paths from
I<base_url>, but no URLs.

I<base_url> is a path that begins and ends with a slash.  If the path of
I<site_url> is not empty, I<base_url> must be that path.  An empty or
undef I<base_url> is the path of I<site_url>, which then must not be
empty.

Optionally B<prog> supplies a prefix for error messages,
which was previously hard-coded to the string C<'parse_base'>.
The B<prog> option was added in 0.0300.

Since 0.03_00, I<site_url> and I<base_url> are the first two arguments,
in place of the options hash.  I<site_url> may be empty, or undef with
a I<base_url>, and a I<base_url> of C</> is a path like any other: it is
no longer taken from I<site_url>.

=cut

sub parse_base
{
	my (undef, undef, %kwds) = @_;
	my $prog = exists $kwds{prog} ? $kwds{prog} : 'parse_base';
	my ($site_in, $base_in) = @_[0, 1];

	my ($site_url, $site_path) = ('', '');
	if (!defined $site_in) {
		defined $base_in && $base_in ne ''
			or die _status 0, tagmsg($prog => __("missing site_url"));
		$site_url = undef;
	} elsif ($site_in ne '') {
		my $uri = URI->new($site_in);
		# Any scheme will do (http, file, gemini, ...),
		# but there must be one.
		defined $uri->scheme
			or die _status 0, tagmsg($prog => diag(__(
			"site_url has no URI scheme: %q"),
			$site_in));
		$site_path = $uri->path;
		$uri->fragment(undef);
		$uri->query(undef);
		$uri->path('');
		$site_url = $uri->as_string;
	}

	my $base_url;
	if (defined $base_in && $base_in ne '') {
		$base_url = $base_in;
		$base_url =~ m!\A/!
			or die _status 0, tagmsg($prog => __("base_url must begin with a slash"));
		$site_path eq '' or $site_path eq $base_url
			or die _status 0, tagmsg($prog => diag(__(
				# HEY!  the first %q is the path of site_url, and the
				# second is base_url
				"site_url has a nonempty path (%q), and\n"
				. "is inconsistent with base_url (%q)"),
				$site_path, $base_url));
	} else {
		$base_url = $site_path;
		$base_url ne '' or die _status 0, tagmsg($prog => __(
			"base_url cannot be inferred from site_url,\n"
			. "as the latter has an empty path"));
	}

	# A base_url without the slash breaks relative paths.
	$base_url =~ /\/\z/ or die _status 0, tagmsg($prog => __(
		"base_url lacks a trailing slash"));

	# The caller's variables get the normal forms.
	$_[0] = $site_url;
	$_[1] = $base_url;
	# All is well
	1;
}

=back

=cut

1;
