package RdKw::WwW::SiteConf::Misc;

use 5.008;
use strict;
use warnings;

use version 0.9913;
our $VERSION = '0.03_00';
$VERSION = version->parse( $VERSION );

use Exporter ();
our @ISA = qw( Exporter );

=head1 NAME

WwW::SiteConf::Misc - helpers shared by the siteconf modules

=head1 SYNOPSIS

    use RdKw::WwW::SiteConf::Misc qw( $SP _die _blame );

    $name =~ /\A[^$SP]+\z/
        or _die(__("%s: bad name %q"), _blame($file, $line), $name);

=head1 DESCRIPTION

These helpers are internal to siteconf and change with it.  Nothing is
exported by default.

C<_to_build> and C<_key> take an object first.  They read its C<D>
(the definitions of F<MY/config.mk>), and C<_to_build> also reads
C<Babs> and C<Rabs> (the build directory and the project root, as
absolute paths).  L<RdKw::WwW::SiteConf> and
L<RdKw::WwW::SiteConf::Makefile> import them and call them as methods.

=cut

use File::Spec ();
use RdKw::WwW::SiteConf::Builder ();

# I18N
use RdKw::I18N::CodeSets::Functions qw( diag tagmsg to_fs un_fs );
# Use the same gettext domain as SiteConf.pm.
use RdKw::L10N::TextDomain ':module' => 'RdKw::WwW::SiteConf::L10N';

our @EXPORT_OK = qw(
	$SP $STR
	_status _die _die_undef _to_fs _un_fs _blame _check_file
	_to_build _under _key _unkey _mine );

# POSIX white space.
our $SP = '\t\n\cK\f\r ';

# A string literal is ${"..."} in Makefile.in, a header, or MANIFEST.
our $STR = qr/"(?:[^"\\]|\\.)*"/s;

sub _status { $! = 0; $? = shift; @_; }

# Die with an `E:' error.  The arguments are those of diag.
sub _die { die _status 0, tagmsg(E => diag(@_)); }

# Likewise, for a variable that is undefined: the error is an
# RdKw::WwW::SiteConf::Undefined, which siteconf -e tells apart from
# the others.
sub _die_undef
{
	die _status 0, RdKw::WwW::SiteConf::Undefined->new(tagmsg(E => diag(@_)));
}

# Convert file names between characters and file system bytes;
# or an error prefixed `E:'.
sub _to_fs { to_fs($_[0], { prog => 'E' }); }
sub _un_fs { un_fs($_[0], { prog => 'E' }); }

# Where in a file: `file' line 3
# (Since our standard names (MANIFEST and Makefile.in)
# are usually well-behaved, the quotes are only used
# when the user overrides them with exotic file names.)
sub _blame
{
	my ($file, $line) = @_;
	# HEY!  %#q is the file name of the faulty
	# file and %d is its lineno.
	diag(__("%#q line %d"), $file, $line);
}

# Paths come in two frames: the project root (header paths, see
# B<_expand> in F<SiteConf.pm>), and the build directory (generated
# Makefile paths, and what we can open from here).  This is the way
# over.  Whatever is absolute stays that way, unless it is in the build
# directory (as ${B}/${b}/x is when B is absolute, whether written as
# configured or as it really is); then it is seen from there like the
# rest, or we would not know it for something we make.
sub _to_build
{
	my ($self, $path) = @_;
	if (File::Spec->file_name_is_absolute($path)) {
		$path = File::Spec->canonpath($path);
		my @root = ($self->{Babs});
		File::Spec->file_name_is_absolute($self->{D}->{B})
			and unshift @root, File::Spec->canonpath($self->{D}->{B});
		for my $root (@root) {
			$root eq File::Spec->rootdir and next;
			defined(my $rest = _under($root, $path)) or next;
			return $rest;
		}
		return $path;
	}
	File::Spec->abs2rel(File::Spec->rel2abs($path, $self->{Rabs}), $self->{Babs});
}

# What is left of the host path `path' under the directory `dir', which
# canonpath has made of both; or undef if `path' is not under `dir'.
sub _under
{
	my ($dir, $path) = @_;
	my $sep = $RdKw::WwW::SiteConf::Builder::BACKSLASH_DIRS ? '[\\\\/]' : '/';
	($path =~ /\A\Q$dir\E$sep(.*)\z/s) ? $1 : undef;
}

# What a file we make is called in the graph (its key): its name, if
# it is made in `b', or `${c}/name' if in `c' (which is `b' unless
# specified otherwise, and then it is all the same).  A `$' cannot be in a
# name, so the one is never mistaken for the other.
sub _key
{
	my ($self, $tree, $name) = @_;
	$tree eq 'c' && defined $self->{D}->{c}
		&& File::Spec->canonpath($self->{D}->{c})
			ne File::Spec->canonpath($self->{D}->{b})
		? "\${c}/$name" : $name;
}

# A key as (tree, name)
sub _unkey
{
	my ($key) = @_;
	$key =~ m!\A\$\{c\}/(.*)\z!s ? ('c', $1) : ('b', $key);
}

# Names that cannot escape from the source or the output tree.  Only an
# empty name and a NUL are refused for every backend: the selected
# backend must escape or reject any other character.  A name is also
# refused if the file system encoding represents a character with an ASCII
# byte that is special (fs_text).  Where `\' separates directories, as
# on MSWin32, it counts as a `/' here.  On MSWin32, a name that starts
# with a drive letter and a `:' is on that drive, and so it is not
# relative.  Any other `:' is refused there too: File::Basename takes a
# `:' for the end of a drive, and Windows takes one after the first for
# a stream.
sub _check_file
{
	my ($file, $where) = @_;
	length $file && $file !~ /\0/
		or _die(__(
			# HEY!  The first %s is always where (a file, or `file' line 3),
			# in this message and in those that follow it
			"%s: bad file name %q"), $where, $file);
	RdKw::WwW::SiteConf::Builder::fs_text($file, $where);
	my $sep = $RdKw::WwW::SiteConf::Builder::BACKSLASH_DIRS ? qr![\\/]! : qr!/!;
	($file =~ /\A$sep/ || $^O eq 'MSWin32' && $file =~ /\A[A-Za-z]:/)
		and _die(__(
			"%s: file name %q must be relative"), $where, $file);
	$^O eq 'MSWin32' && $file =~ /:/
		and _die(__(
			# HEY!  %s is the name of the system, as MSWin32.
			"%s: file name %q must not contain `:' on %s"), $where, $file, $^O);
	grep { $_ eq '..' } split $sep, $file
		and _die(__(
			"%s: file name %q is out of tree"), $where, $file);
	1;
}

# Whether `spec' names a file of ${B}/MY that configure or siteconf
# writes.  The caller normalizes it first with norm_dep, so that $B is
# ${B} and a leading ${A}/ is gone.  The match is by
# spelling: a path under ${B}/${b} is never one of these, even when
# ${b} is MY.
sub _mine
{
	my ($spec) = @_;
	$spec =~ m{\A\$\{B\}/MY/(?:(?:config|option)\.(?:mk|km)|MANIFEST|(?:var|opt)/.+)\z}s;
}

# The error of a variable that is undefined.  It is its message to
# anyone who prints it or matches it.
package RdKw::WwW::SiteConf::Undefined;

use overload '""' => sub { $_[0]->{msg} }, fallback => 1;

sub new
{
	my ($class, $msg) = @_;
	bless { msg => $msg }, $class;
}

# The same error, with `where' in front, as `E: where: message'.
sub at
{
	my ($self, $where) = @_;
	ref($self)->new("E: $where: $self->{msg}");
}

1;
