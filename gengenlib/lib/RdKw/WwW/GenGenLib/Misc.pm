package RdKw::WwW::GenGenLib::Misc;

use 5.008;
use strict;
use warnings;

use version 0.9913;
our $VERSION = '0.01_00';
$VERSION = version->parse( $VERSION );

# Core.pm and Deps.pm import from this module while GenGenLib.pm loads
# them.  The exports are set at compile time, so that the imports also
# work when this module is loaded first and loads GenGenLib.pm below.
use Exporter ();
our ( @ISA, @EXPORT_OK );
BEGIN {
	@ISA = qw( Exporter );
	@EXPORT_OK = qw( _status _getkwds _getprog _decode_string _words );
}

=head1 NAME

WwW::GenGenLib::Misc - private helpers of GenGenLib

=head1 DESCRIPTION

This module has no public functions.  It holds the helpers that
L<RdKw::WwW::GenGenLib::Core>, L<RdKw::WwW::GenGenLib::Deps>, and
L<RdKw::WwW::GenGenLib::Manifest> share.

=cut

# I18N
use RdKw::I18N::CodeSets qw( MAX_RUNE );
use RdKw::I18N::CodeSets::Functions qw( diag );
# Use the same gettext domain as GenGenLib.pm.
use RdKw::L10N::TextDomain ':module' => 'RdKw::WwW::SiteConf::L10N';

sub _status { $! = 0; $? = shift; @_; }

sub _getkwds
{
	my ($args) = @_;
	@$args && ref($args->[-1]) eq 'HASH' ? pop @$args : {};
}

sub _getprog
{
	my ($kwds, $default) = @_;
	exists $kwds->{prog} ? $kwds->{prog} : $default;
}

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
				? do { no warnings 'utf8'; chr $cp; }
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

1;
