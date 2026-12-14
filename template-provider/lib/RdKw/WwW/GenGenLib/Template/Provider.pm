package RdKw::WwW::GenGenLib::Template::Provider;

use 5.008;
use strict;
use warnings;

use version 0.9913;
our $VERSION = '0.00_00';
$VERSION = version->parse( $VERSION );

use Template::Provider ();
our @ISA = qw( Template::Provider );

=head1 NAME

WwW::GenGenLib::Template::Provider - Template Toolkit provider for declared dependencies

=head1 SYNOPSIS

    use Template;
    use RdKw::WwW::GenGenLib::Template::Provider;

    my $provider = RdKw::WwW::GenGenLib::Template::Provider->new({
        SOURCE => $apath,               # what is to be processed
        DEFINITION => $D,               # MY/config.mk
        INCLUDE_PATH => [ '.', $D->{a} ],
        ENCODING => 'UTF-8',            # (Template's does not get here)
    }) or die RdKw::WwW::GenGenLib::Template::Provider->error, "\n";
    my $tt = Template->new({ LOAD_TEMPLATES => [ $provider ] });
    $tt->process($apath, \%vars, ...) or die $tt->error, "\n";

=head1 DESCRIPTION

A L<Template::Provider> that encodes file names according to
L<RdKw::I18N::CodeSets> (L<RdKw::I18N::CodeSets/filesys>
of C<< RdKw::I18N::CodeSets->locale >>): template names are character
strings, and one that cannot be encoded there is an error, not a guess.

And it knows what the source declares.  The header of B<SOURCE> (see
L<RdKw::WwW::GenGenLib/read_deps>) names what it C<NEED>s and C<WANT>s (and
what it C<JUST-NEED>s and C<JUST-WANT>s, which are declared too, but not
read), and those name theirs, and so on (see
L<RdKw::WwW::GenGenLib/walk_deps>): those are its I<declared dependencies>,
as the build file has them. (Which is which does not matter: a C<NEED> is a
declaration, and it is not for us to check that it is there.)  A declared
dependency may be loaded through any equivalent path (L</ALLOW_DEPS>), and
what is not declared need not be loaded at all (L</CHECK_DEPS>).

What C<INCLUDE>, C<PROCESS>, C<WRAPPER> and C<INSERT> are given is
taken as it is, and naively: a name that is absolute, or begins with
C<./> or C<../>, is that file, and any other is the first file of that
name in B<INCLUDE_PATH> (an undeclared file earlier in the path is not
skipped to find a declared one after it).  That file, as
normalized by L<File::Spec/canonpath>, is compared with the declared
dependencies, normalized the same way after their variables are
substituted.  Local C<BLOCK>s are not files.

=head1 OPTIONS

Besides those of L<Template::Provider>, whose B<ABSOLUTE> and
B<RELATIVE> are for what is not declared (or, without L</ALLOW_DEPS>,
for everything):

=over

=item B<PROG>

The program name used in diagnostics. Defaults to C<E>.

=item B<SOURCE>

The name of the template that is processed, as it is given to
C<process>.  Required.  It may always be loaded.

=item B<DEFINITION>

The definitions (F<MY/config.mk>), for the variables in the headers.
C<${A}> is the project root, C<.>, as it is to siteconf.  A variable
that is not defined is an error.

=item B<PREFIXES>

The symbolic prefixes used to abbreviate paths in diagnostics
(as a header would name it, and as it is also known): by default
C<${a}>, C<${B}/${b}> and C<${B}/${c}>; a list given is the whole
list, and a trailing slash or not makes no difference.  A file is
called by the prefix whose expansion it is under, the longest (so
C<${tem}/x> rather than C<${a}/t/x>, if C<${tem}> is C<site/t>); of
those that are as long, by the first in the list (list C<${B}/${c}>
before C<${B}/${b}> to call a file by that where the two are the
same).  A prefix that expands to C<.> has every relative name under
it, but is the shortest of all; one with a variable not in
B<DEFINITION> is none at all.

=item B<ALLOW_PREFIXES>

The symbolic roots (see L<RdKw::WwW::GenGenLib/split_dep>) that a
declaration may have, such as C<${a}> or C<${B}/${b}>; by default,
any.  A list given is the whole list, and a root is in it only as a
whole (C<${a}> is not C<${a}/${x}>); the empty string is no root at
all, for C<x>, C<../x> and C</x>.  A declaration with another root
is not declared, nor are its own declarations followed.

=item B<ALLOW_DEPS>

True (the default) to load a declared dependency even if B<ABSOLUTE>
or B<RELATIVE> would refuse its name: this is how a build that is
out of the tree may load what it has made, by the name it has.

=item B<CHECK_DEPS>

True (the default) to load only what is declared.  False to load what
is not declared, too, as L<Template::Provider> would.

=item B<RELATIVE_DEPS>, B<ABSOLUTE_DEPS>

Whether a declaration may leave the project root (or the directory
its variables make), and so be declared: with a C<..> in it
(C<../x>, C<${A}/../x>, C<${a}/../../x>), or as an absolute path
(C</x>, C<${A}//x>).  False by default.  What follows a variable is
never absolute: C<${a}//x> is C<${a}/x>, whatever C<${a}> is.  The
root, the variables that are whole segments at the start (C<${B}/${b}>,
see L<RdKw::WwW::GenGenLib/split_dep>), is as it is configured, and is
not checked; what follows is, once its variables are substituted.  This
is about the header only; what a template is given is taken as it is.

=item B<CHECK_HAVE>

True (the default) to require a C<HAVE> declaration in the header of
B<SOURCE> that resolves to B<SOURCE>.  False to leave that to siteconf,
which checks it when it writes the build file.

=item B<GRAPH>, B<FOLLOW>

For L<RdKw::WwW::GenGenLib/walk_deps>: the graph to cache headers in,
and which dependencies to follow (by default C<follow_ok>, which does
not follow what is built, nor what leaves the project root).

=back

No header is read unless L</ALLOW_DEPS>, L</CHECK_DEPS> or
L</CHECK_HAVE> asks for it.  B<COMPILE_DIR> and B<COMPILE_EXT> are not
supported: those write files by paths whose encoding this provider does not control.

=cut

use Cwd ();
use File::Spec ();
use Template::Constants qw(
	STATUS_ERROR STATUS_DECLINED );
use RdKw::WwW::GenGenLib 0.0100 qw(
	read_deps walk_deps follow_ok
	norm_deps subs_deps split_dep
	escape_deps decomp );

use RdKw::I18N::CodeSets::Functions qw( diag tagmsg to_fs un_fs );
# Use the same gettext domain as our (distant) parent GenGenLib.pm.
use RdKw::L10N::TextDomain ':module' => 'RdKw::WwW::SiteConf::L10N';

sub _status { $! = 0; $? = shift; @_; }

# Convert file names between characters and file system bytes; or an error from us
sub _to_fs { to_fs($_[1], { prog => $_[0]->{PROG} }); }
sub _un_fs { un_fs($_[1], { prog => $_[0]->{PROG} }); }

my %default = (
	ALLOW_DEPS => 1,
	CHECK_DEPS => 1,
	CHECK_HAVE => 1,
	RELATIVE_DEPS => 0,
	ABSOLUTE_DEPS => 0,
);

=head1 METHODS

=over

=item B<new> I<\%options>

See L</OPTIONS>.  Dies if B<SOURCE> cannot be found, or its header
(or what it declares, and so on) names a variable not in B<DEFINITION>, or
(with L</CHECK_HAVE>) its C<HAVE> is not B<SOURCE>.

=cut

sub new
{
	my ($class, $args) = @_;
	$args = { %{ $args || {} } };
	my $prog = defined $args->{PROG} ? $args->{PROG} : 'E';
	for my $k (qw( COMPILE_DIR COMPILE_EXT )) {
		defined $args->{$k}
			and die _status 0, tagmsg($prog, diag(__("%s is not supported"), $k));
	}
	defined $args->{SOURCE}
		or die _status 0, tagmsg($prog, __("SOURCE (the template to process) is required"));
	# After access checks, pass full paths to Template::Provider.
	# Its ABSOLUTE and RELATIVE options must allow those paths.
	my $self = $class->SUPER::new({ %$args, ABSOLUTE => 1, RELATIVE => 1 }) or return;
	$self->{PROG} = $prog;
	$self->{TT_ABSOLUTE} = $args->{ABSOLUTE};
	$self->{TT_RELATIVE} = $args->{RELATIVE};
	$self->{SOURCE} = $args->{SOURCE};
	$self->{ACTIVE} = {};
	$self->{DEFINITION} = { %{ $args->{DEFINITION} || {} }, A => '.' };
	$self->{PREFIXES} = [ @{ $args->{PREFIXES} || [ '${a}', '${B}/${b}', '${B}/${c}' ] } ];
	if ($args->{ALLOW_PREFIXES}) {
		$self->{ALLOW_PREFIXES} = {};
		for (@{ $args->{ALLOW_PREFIXES} }) {
			my ($root, $rest) = split_dep($_);
			$rest =~ m{\A/*\z}
				or die _status 0, tagmsg($prog, diag(__(
				"ALLOW_PREFIXES: %q is not a symbolic root"), $_));
			$self->{ALLOW_PREFIXES}->{$root} = 1;
		}
	}
	$self->{$_} = exists $args->{$_} ? $args->{$_} : $default{$_} for keys %default;
	$self->{DECLARED} = {};
	$self->{REFUSED} = {};
	$self->{ALLOW_DEPS} || $self->{CHECK_DEPS} || $self->{CHECK_HAVE}
		or return $self;

	my $source = $self->_entry;
	defined $source
		or die _status 0, tagmsg($prog, diag(__(
		"source %q not found"), $args->{SOURCE}));
	my %I = read_deps($source, prog => $prog);
	if ($self->{CHECK_HAVE}) {
		defined $I{HAVE}
			or die _status 0, tagmsg($prog, diag(__(
			"%#q: missing HAVE"), $source));
		$self->_norm($I{HAVE}) eq File::Spec->canonpath($source)
			or die _status 0, tagmsg($prog, diag(__(
			"%#q: You HAVE %q, but I got %s"),
			$source, $I{HAVE}, $self->_named($source)));
	}
	$self->{ALLOW_DEPS} || $self->{CHECK_DEPS} or return $self;

	# Everything it declares, and what those declare, and so on; but no
	# variable that we do not have, which would lead somewhere else.
	my $follow = $args->{FOLLOW} || \&follow_ok;
	my @all = walk_deps($self->{DEFINITION},
		@{ $I{NEED} || [] }, @{ $I{WANT} || [] },
		{
			prog => $prog,
			graph => $args->{GRAPH} || {},
			follow => sub {
				$self->_norm($_[1]);
				$self->_allowed_root($_[1]) && $follow->(@_);
			},
		});
	# A JUST-NEED or JUST-WANT is declared as well, but is not read.
	push @all, norm_deps(@{ $I{'JUST-NEED'} || [] }, @{ $I{'JUST-WANT'} || [] });
	$self->{SOURCE_PATH} = File::Spec->canonpath($source);
	$self->{DECLARED}->{ $self->{SOURCE_PATH} } = 1;
	for my $spec (@all) {
		my $path = $self->_norm($spec);
		if (defined(my $why = $self->_unreasonable($spec))) {
			$self->{REFUSED}->{$path} = $why;
		} else {
			$self->{DECLARED}->{$path} = 1;
		}
	}
	$self;
}

# A declaration, as the path that it names
sub _norm
{
	my ($self, $spec) = @_;
	File::Spec->canonpath(subs_deps($self->{DEFINITION}, $spec, {
		on_missing => sub {
			die _status 0, tagmsg($self->{PROG}, diag(__(
				"%q: no such variable %s"), $spec, "\${$_[0]}"));
		},
	}));
}

# Whether `spec' has a symbolic root that ALLOW_PREFIXES allows
sub _allowed_root
{
	my ($self, $spec) = @_;
	my $allow = $self->{ALLOW_PREFIXES} or return 1;
	my ($root) = split_dep($spec);
	$allow->{$root};
}

# The option that would let `spec' be declared, if it may not be: its
# symbolic root must be allowed, and the part after it (which is ours,
# as configured) may not climb out of it, nor be absolute where there
# is no root
sub _unreasonable
{
	my ($self, $spec) = @_;
	$self->_allowed_root($spec) or return 'ALLOW_PREFIXES';
	my ($root, $rest) = split_dep($spec);
	my $name = subs_deps($self->{DEFINITION}, $rest);
	if (length $root) {
		$name =~ s!\A/+!!;
	} elsif (File::Spec->file_name_is_absolute($name) && !$self->{ABSOLUTE_DEPS}) {
		return 'ABSOLUTE_DEPS';
	}
	$name =~ m{(?:\A|/)\.\.(?:/|\z)} && !$self->{RELATIVE_DEPS}
		and return 'RELATIVE_DEPS';
	return;
}

# Abbreviate `path' with header syntax if one of the PREFIXES
# leads to it
sub _named
{
	my ($self, $path) = @_;
	$path = File::Spec->canonpath($path);
	my $alias = $self->_alias($path);
	# HEY!  The first %q is a path, and the second is how a
	# header would write it (${a}/x).
	defined $alias ? diag(__("%q (aka %q)"), $path, $alias) : diag('%q', $path);
}

# `path' as a header writes it under one of the PREFIXES (see
# decomp), or undef if none of them leads to it.
sub _alias
{
	my ($self, $path) = @_;
	my ($root, $rest) = decomp($self->{DEFINITION}, $path, @{ $self->{PREFIXES} });
	length $root or return;
	length $rest ? "$root/" . escape_deps($rest, { unicode => 1 }) : $root;
}

# The first file matching this path in INCLUDE_PATH, which is the one we would load
sub _resolve
{
	my ($self, $name) = @_;
	my $paths = $self->paths or return;
	for my $dir (@$paths) {
		my $path = "$dir/$name";
		return $path if -f $self->_to_fs($path);
	}
	return;
}

# Absolute, or relative (`./x', `../x'), as classified by Template::Provider
sub _kind
{
	my ($name) = @_;
	File::Spec->file_name_is_absolute($name) ? 'ABSOLUTE'
		: $name =~ m{\A\.+/} ? 'RELATIVE' : '';
}

# The file `name' is, if there is one
sub _find
{
	my ($self, $name) = @_;
	_kind($name) or return $self->_resolve($name);
	-f $self->_to_fs($name) ? $name : undef;
}

sub _entry
{
	my ($self) = @_;
	$self->_find($self->{SOURCE});
}

=item B<access> I<name>

The file that L</fetch> and L</load> would load for I<name> (by the
rules in L</DESCRIPTION>: absolute, C<./> or C<../> as it is, and any
other the first in B<INCLUDE_PATH>), and whether they may: in list
context, the path (absolute, resolved by L<Cwd/abs_path>) and
C<undef>, or C<undef> and what is wrong.  Both are C<undef> if there
is no such file.

    my ($path, $error) = $provider->access("./$file");
    defined $error and die "$file: $error\n";
    defined $path or die "$file: not found\n";

=cut

sub access
{
	my ($self, $name, $info) = @_;
	my $path;
	if ($name eq $self->{SOURCE}) {
		$path = $self->_entry;
		defined $path or return;
	} else {
		my $kind = _kind($name);
		$path = $kind ? $name : $self->_resolve($name);
		defined $path or return;
		my $dep = File::Spec->canonpath($path);
		my $declared = $self->{DECLARED}->{$dep};
		if ($self->{CHECK_DEPS} && !$declared) {
			my $why = $self->{REFUSED}->{$dep};
			$info->{named} = 1 if defined $info;
			return (undef, !defined $why
				# HEY!  the first (or only) %s is a name, as "%q (aka %q)"
				# represents it; the second is an option name, unchanged
				? diag(__("undeclared dependency: %s"), $self->_named($dep))
				: $why eq 'ALLOW_PREFIXES'
				? diag(__("%s is declared, but forbidden because %s does not permit its root"),
					$self->_named($dep), $why)
				: diag(__("%s is declared, but forbidden because %s is unset"),
					$self->_named($dep), $why));
		}
		if ($kind && !($self->{ALLOW_DEPS} && $declared) && !$self->{"TT_$kind"}) {
			return (undef, $kind eq 'ABSOLUTE'
				? __("absolute paths are not allowed (ABSOLUTE is unset)")
				: __("relative paths are not allowed (RELATIVE is unset)"));
		}
		-f $self->_to_fs($path) or return;
	}
	$info->{path} = File::Spec->canonpath($path) if defined $info;
	my $abs = Cwd::abs_path($self->_to_fs($path));
	defined $abs or return (undef, diag('%q: %m', $path));
	($self->_un_fs($abs), undef);
}

=item B<fetch> I<name>

=item B<load> I<name>

As in L<Template::Provider>, according to the options (C<INSERT> goes
through B<load>, the rest through B<fetch>).  A name we do not find
is declined, for the next provider.

When a template requests a file that the provider refuses, the error
names the template that made the request.  For a named C<BLOCK>, this
is the file that defines the block.

=cut

# TT passes only the requested name to fetch and load.  Keep the defining
# file active for the duration of each block, even on a cache hit.  Share
# just the active frame so cached blocks do not keep the provider alive.
sub _compile
{
	my ($self, @args) = @_;
	my @result = $self->SUPER::_compile(@args);
	my $source = $self->{COMPILING};
	return @result if $result[1] || !defined $source;

	my $active = $self->{ACTIVE};
	my $doc = $result[0]->{data};
	for my $slot ($doc->{_BLOCK}, values %{ $doc->{_DEFBLOCKS} }) {
		my $block = $slot;
		$slot = sub {
			local $active->{source} = $source;
			$block->(@_);
		};
	}
	@result;
}

sub _check_access
{
	my ($self, $name) = @_;
	my %info;
	my ($path, $error) = $self->access($name, \%info);
	if (defined $error) {
		my $source = $self->{ACTIVE}->{source};
		$source = $self->{SOURCE_PATH} unless defined $source;
		# Dependency diagnostics already name the resolved file.
		$error = tagmsg($name => $error) unless $info{named};
		$error = tagmsg($source => $error) if defined $source;
		chomp(my $msg = $error);
		return (undef, $msg, STATUS_ERROR);
	}
	defined $path or return (undef, undef, STATUS_DECLINED);
	($path, undef, undef, $info{path});
}

sub fetch
{
	my ($self, $name, @rest) = @_;
	local $self->{COMPILING};
	ref $name and return $self->SUPER::fetch($name, @rest);
	my ($path, $msg, $status, $source) = $self->_check_access($name);
	defined $path or return ($msg, $status);
	$self->{COMPILING} = $source;
	$self->SUPER::fetch($path, @rest);
}

sub load
{
	my ($self, $name, @rest) = @_;
	ref $name and return $self->SUPER::load($name, @rest);
	my ($path, $msg, $status) = $self->_check_access($name);
	defined $path or return ($msg, $status);
	$self->SUPER::load($path, @rest);
}

=back

=cut

# What Template::Provider does to files, by names the file system knows
sub _template_modified
{
	my ($self, $path) = @_;
	defined $path && length $path or return;
	(stat($self->_to_fs($path)))[9];
}

sub _template_content
{
	my ($self, $path) = @_;
	defined $path && length $path
		or return (undef, "No path specified to fetch content from ");
	my $fs = $self->_to_fs($path);
	my ($data, $error, $mod_date);
	if (-d $fs) {
		$error = diag(__("%#q: not a file"), $path);
	} elsif (open my $fh, '<', $fs) {
		local $/;
		binmode $fh;
		$data = <$fh>;
		$mod_date = (stat $fh)[9];
		close $fh;
	} else {
		$error = diag('%q: %m', $path);
	}
	wantarray ? ($data, $error, $mod_date) : $data;
}

1;
