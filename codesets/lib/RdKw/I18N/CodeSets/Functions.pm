package RdKw::I18N::CodeSets::Functions;

use 5.008;
use strict;
use warnings;

use version 0.9913;
our $VERSION = '0.00_00';
$VERSION = version->parse( $VERSION );

use Exporter ();
our @ISA = qw( Exporter );

=head1 NAME

I18N::CodeSets::Functions - functional interface for CodeSets.pm

=head1 SYNOPSIS

    use RdKw::I18N::CodeSets::Functions qw( diag to_fs un_fs );

    open my $fh, '<', to_fs($file, { prog => $0 })
        or die diag("cannot open file %q: %m", $file) . "\n";
    my @names = un_fs(readdir $dh);

=head1 DESCRIPTION

A functional interface to the methods of L<RdKw::I18N::CodeSets> that
are used the most, each for the code sets of the process
(L<RdKw::I18N::CodeSets/locale>).  Nothing is exported by default.
Arguments, results, context and options are as the methods have them;
the code sets themselves, and the other methods that get or set them,
are not here.

=head1 FUNCTIONS

=over

=item B<diag>( I<format>, I<arg>, ... )

=item B<diag_name>( I<name>, B<soft> => 0, B<perl> => 0 )

=item B<tagmsg>( I<prog>, I<mesg>[, B<fmt> => "%#q: "] )

L<RdKw::I18N::CodeSets/diag>, L<RdKw::I18N::CodeSets/diag_name> and
L<RdKw::I18N::CodeSets/tagmsg>.

=item B<qq_ascii>( I<string> )

L<RdKw::I18N::CodeSets/qq_ascii>.

=item B<qq_unicode>( I<string> [, I<encoding> ] )

L<RdKw::I18N::CodeSets/qq_unicode>; without an I<encoding>, for the
L<RdKw::I18N::CodeSets/stderr> of the process, as L</diag_name> is.

=item B<to_fs>( I<name>, ...[, { I<option> => I<value>, ... }] )

=item B<un_fs>( I<bytes>, ...[, { I<option> => I<value>, ... }] )

L<RdKw::I18N::CodeSets/to_fs> and L<RdKw::I18N::CodeSets/un_fs>.

=item B<to_argv>( I<arg>, ...[, { I<option> => I<value>, ... }] )

=item B<un_argv>( I<bytes>, ...[, { I<option> => I<value>, ... }] )

=item B<encode_argv>([ I<check> ])

=item B<encode_argv>({ I<option> => I<value>, ... })

=item B<decode_argv>([ I<check> ])

=item B<decode_argv>({ I<option> => I<value>, ... })

L<RdKw::I18N::CodeSets/to_argv>, L<RdKw::I18N::CodeSets/un_argv>,
L<RdKw::I18N::CodeSets/encode_argv>, and
L<RdKw::I18N::CodeSets/decode_argv>.

=item B<to_env>( I<name>, ...[, { I<option> => I<value>, ... }] )

=item B<un_env>( I<name>, ...[, { I<option> => I<value>, ... }] )

=item B<getenv>( I<name>, ...[, { I<option> => I<value>, ... }] )

=item B<setenv>( I<name> => I<value>, ...[, { I<option> => I<value>, ... }] )

=item B<unsetenv>( I<name>, ...[, { B<prog> => I<prog> }] )

L<RdKw::I18N::CodeSets/to_env>, L<RdKw::I18N::CodeSets/un_env>,
L<RdKw::I18N::CodeSets/getenv>, L<RdKw::I18N::CodeSets/setenv>, and
L<RdKw::I18N::CodeSets/unsetenv>.

=item B<initstd>([ I<file> => I<fallback>, ... ][, { B<prog> => I<prog> }])

L<RdKw::I18N::CodeSets/initstd>.

=item B<reinitstd>([ I<file> => I<fallback>, ... ][, { B<prog> => I<prog> }])

L<RdKw::I18N::CodeSets/reinitstd>.

=back

=cut

use RdKw::I18N::CodeSets;

our @EXPORT_OK = qw(
	diag diag_name tagmsg
	qq_ascii qq_unicode
	to_fs un_fs
	to_argv un_argv encode_argv decode_argv
	to_env un_env getenv setenv unsetenv
	initstd reinitstd
);
our %EXPORT_TAGS = ( all => [@EXPORT_OK] );

# Carp blames our caller for what RdKw::I18N::CodeSets croaks.
our @CARP_NOT = ('RdKw::I18N::CodeSets');

# Each is a method of locale; the call is the last thing we do, so
# that it knows the context (and, for diag, $! is as we got it:
# locale saves it).
sub diag        { RdKw::I18N::CodeSets->locale->diag(@_); }
sub diag_name   { RdKw::I18N::CodeSets->locale->diag_name(@_); }
sub tagmsg      { RdKw::I18N::CodeSets->locale->tagmsg(@_); }
sub qq_ascii    { RdKw::I18N::CodeSets::qq_ascii(@_); }
sub qq_unicode  {
	local ($!, $^E, $@, $?, $.);
	local $_ = $_;
	local $/ = $/;
	@_ > 1 ? RdKw::I18N::CodeSets::qq_unicode(@_)
		: RdKw::I18N::CodeSets::qq_unicode($_[0], RdKw::I18N::CodeSets->locale->encoding('stderr'));
}
sub to_fs       { RdKw::I18N::CodeSets->locale->to_fs(@_); }
sub un_fs       { RdKw::I18N::CodeSets->locale->un_fs(@_); }
sub to_argv     { RdKw::I18N::CodeSets->locale->to_argv(@_); }
sub un_argv     { RdKw::I18N::CodeSets->locale->un_argv(@_); }
sub encode_argv { RdKw::I18N::CodeSets->locale->encode_argv(@_); }
sub decode_argv { RdKw::I18N::CodeSets->locale->decode_argv(@_); }
sub to_env      { RdKw::I18N::CodeSets->locale->to_env(@_); }
sub un_env      { RdKw::I18N::CodeSets->locale->un_env(@_); }
sub getenv      { RdKw::I18N::CodeSets->locale->getenv(@_); }
sub setenv      { RdKw::I18N::CodeSets->locale->setenv(@_); }
sub unsetenv    { RdKw::I18N::CodeSets->locale->unsetenv(@_); }
sub initstd     { RdKw::I18N::CodeSets->locale->initstd(@_); }
sub reinitstd   { RdKw::I18N::CodeSets->locale->reinitstd(@_); }

=head1 SEE ALSO

L<RdKw::I18N::CodeSets>

=cut

1;
