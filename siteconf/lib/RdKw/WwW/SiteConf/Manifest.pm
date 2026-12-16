package RdKw::WwW::SiteConf::Manifest;

use 5.008;
use strict;
use warnings;

use version 0.9913;
our $VERSION = '0.03_00';
$VERSION = version->parse( $VERSION );

use Exporter ();
our @ISA = qw( Exporter );

=head1 NAME

WwW::SiteConf::Manifest - siteconf MANIFEST parser

=head1 SYNOPSIS

    use RdKw::WwW::SiteConf::Manifest ();

    # $sc is a RdKw::WwW::SiteConf; or {} to read without a project.
    my @goal = RdKw::WwW::SiteConf::Manifest::read_manifest($sc, 'MANIFEST');

=head1 DESCRIPTION

L<RdKw::WwW::GenGenLib::Manifest> parses a manifest.  This module checks
the goals against what siteconf permits, and replaces a goal named in
another goal with what it names.  L<RdKw::WwW::SiteConf/read_manifest>
calls it.  The format is in L<RdKw::WwW::SiteConf::Syntax>.

=head1 FUNCTIONS

=over

=item B<read_manifest> I<sc>, I<file>

The goals in I<file>, as L<RdKw::WwW::SiteConf/read_manifest> returns
them.  I<sc> supplies C<Rabs> (the project root, which an C<INCLUDE> is
relative to), C<D> (the definitions of F<MY/config.mk>) and C<S> (the
generator options, which may name cleaning rules).  Each may be absent.

=back

=cut

use Cwd qw( getcwd );
use File::Spec ();
use RdKw::WwW::GenGenLib 0.01_00 ();
use RdKw::WwW::SiteConf::Misc qw(
	_die _to_fs _un_fs _blame _check_file );

# I18N
use RdKw::I18N::CodeSets::Functions qw( diag tagmsg );
# Use the same gettext domain as SiteConf.pm.
use RdKw::L10N::TextDomain ':module' => 'RdKw::WwW::SiteConf::L10N';

our @EXPORT_OK = qw( %reserved_goal $RULE_NAME _clean_pattern _is_clean );

# Goals of the manifest cannot take these names; `Makefile' because
# we write it, and `MY' is a directory.  (`clean', or whatever -Sclean
# makes of it, is reserved too if there is such a rule: see _clean_pattern.)
our %reserved_goal = map { $_ => 1 } qw( Makefile MY );

# What a goal may be called (as in GenGenLib::Manifest), and so a rule
our $RULE_NAME = qr/\A(?!-)[^\s\p{Cc}\p{Cf}:#%\$\\,=]+\z/;

# What -Sclean (or -Spurge: `key') specifies as cleaning rule names:
# a comma-separated list of names, in each of which `&' is the name of a
# goal (and then there is a rule for each).  Empty if there is no such
# option, or it has no value (-Sclean and -Sclean= are the default, which
# is no rule); a lone `&' (a rule whose name would match the goal itself)
# indicates that there are none.  A name is one a goal may have.
sub _clean_pattern
{
	my ($self, $key) = @_;
	my $S = $self->{S};
	$S && defined $S->{$key} && length $S->{$key} or return ();
	my $c = $S->{$key};
	my @pat;
	foreach my $name (split /,/, $c, -1) {
		length $name
			or _die(__(
				# HEY!  %s is the name of the option, such as clean,
				# and %Q its value, such as a,,b.
				"-S%s=%Q: a name of a rule may not be empty"), $key, $c);
		$name =~ $RULE_NAME
			or _die(__(
				# HEY!  %s is the name of the option, such as clean,
				# %Q its value, such as a:b, and %q one name in the
				# value.
				"-S%s=%Q: %q cannot be the name of a rule"), $key, $c, $name);
		push @pat, $name unless $name eq '&';
	}
	@pat;
}

# Whether `name' is a cleaning rule that is not for a goal
sub _is_clean
{
	my ($self, $name) = @_;
	scalar grep { !/&/ && $_ eq $name } map { _clean_pattern($self, $_) } qw( clean purge );
}

sub read_manifest
{
	my ($self, $file) = @_;
	# GenGenLib reads an INCLUDE from the current directory, as ${A};
	# so we go there for it, and come back.  (With no project, as when
	# a test makes us of nothing, there is nowhere to go.)
	my $root = $self->{Rabs};
	my %D = $self->{D} ? (%{ $self->{D} }, A => '.') : ();
	my $here;
	if (defined $root) {
		$here = _un_fs(getcwd());
		ref $file or File::Spec->file_name_is_absolute($file)
			or $file = File::Spec->abs2rel(File::Spec->rel2abs($file, $here), $root);
		chdir _to_fs($root)
			or die tagmsg(E => diag(__("cannot find the source tree %q: %m"), $root));
	}
	my $mf = eval { RdKw::WwW::GenGenLib::read_manifest(\%D, $file) };
	my $why = $@;
	defined $here and (chdir _to_fs($here)
		or die tagmsg(E => diag(__("cannot find the build directory %q: %m"), $here)));
	$mf or do {
		$why =~ s/\Aread_manifest: //;
		die "E: $why";
	};

	# Take every goal the manifest lists,
	# and die at the first reserved goal name.
	my @goal = $mf->goals;
	my %goal;
	foreach my $goal (@goal) {
		my $name = $goal->{name};
		$reserved_goal{$name} || _is_clean($self, $name)
			and _die(__(
				"%s: %q is a reserved goal name"),
				_blame($goal->{input}, $goal->{line}), $name);
		$goal{$name} = $goal;
	}

	# A name that is the name of a goal is that goal: what it makes is
	# what the name stands for (a NEED has the NEEDs and WANTs of it as
	# they are, a WANT wants them all), and errors are reported at each reference,
	# in input order.  A goal that comes back to itself
	# is an error.
	my (%done, %busy);
	my $resolve; $resolve = sub {
		my ($goal, @path) = @_;
		return if $done{$goal->{name}};
		$busy{$goal->{name}} = 1;
		push @path, $goal->{name};
		my (@need, @want);
		foreach my $kind (qw( need want )) {
			foreach my $ent (@{ $goal->{$kind} }) {
				my $sub = $goal{$ent->{file}};
				unless ($sub) {
					push @{ $kind eq 'need' ? \@need : \@want }, $ent;
					next;
				}
				$busy{$sub->{name}} and _die(__(
					# HEY!  the second %s is a chain of
					# goals which ends in the beginning
					# node; e.g. `a -> b -> a'.
					"%s: cyclic goal: %s"),
					_blame($ent->{input}, $ent->{line}),
					join(' -> ', @path[ (grep { $path[$_] eq $sub->{name} } 0 .. $#path)[0] .. $#path ],
						$sub->{name}));
				$resolve->($sub, @path);
				# Included files inherit JUST from the goal reference.
				# `via' identifies the goal containing the reference.
				# `vmode' is WANT if any goal along the inclusion path is WANTed.
				my $j = $ent->{just};
				my $copy = sub { +{ %$_, just => $_->{just} || $j ? 1 : 0,
					via => defined $_->{via} ? $_->{via} : $sub->{name},
					vmode => $kind eq 'want' ? 'WANT' : $_->{vmode} || 'NEED' } };
				my @sneed = map { $copy->() } @{ $sub->{need} };
				my @swant = map { $copy->() } @{ $sub->{want} };
				if ($kind eq 'need') {
					push @need, @sneed;
					push @want, @swant;
				} else {
					push @want, @sneed, @swant;
				}
			}
		}
		($goal->{need}, $goal->{want}) = (\@need, \@want);
		delete $busy{$goal->{name}};
		$done{$goal->{name}} = 1;
	};
	$resolve->($_) foreach @goal;

	foreach my $goal (@goal) {
		_check_file($_->{file}, _blame($_->{input}, $_->{line}))
			foreach sort { $a->{order} <=> $b->{order} }
				@{ $goal->{need} }, @{ $goal->{want} };
	}
	@goal;
}

1;
