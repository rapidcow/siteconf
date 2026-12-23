package RdKw::WwW::SiteConf::App;

use 5.008;
use strict;
use warnings;

# Same as SiteConf.pm.
use version 0.9913;
our $VERSION = '0.03_00';
$VERSION = version->parse( $VERSION );

=head1 NAME

RdKw::WwW::SiteConf::App - the siteconf command

=head1 SYNOPSIS

    use RdKw::I18N::CodeSets ();
    use RdKw::WwW::SiteConf::App;

    my $cs = RdKw::I18N::CodeSets->locale;
    my @args = $cs->un_argv(@ARGV);
    exit RdKw::WwW::SiteConf::App->run(\@args,
        codesets => $cs, prog => 'siteconf');

=head1 DESCRIPTION

This module implements L<siteconf(1)>.  The script F<siteconf> sets up
the encodings (C<SITECONF_CODESETS> and C<-C>; see
L<RdKw::I18N::CodeSets>), decodes its arguments, and calls L</run>.

=head1 METHODS

=over

=item B<run> I<args> [, I<options>... ]

Runs siteconf with the arguments in the array reference I<args>, which
are decoded text, without C<-C>.  Returns the exit status.  An error
dies with its message, and with C<$!> and C<$?> set for the exit status
that perl gives a C<die> at the top level.  Getopt::Long is configured
only while the options are read.  The valid I<options> include:

=over

=item B<codesets>

The L<RdKw::I18N::CodeSets> that encodes file names and messages.  The
default is C<< RdKw::I18N::CodeSets->locale >>.

=item B<prog>

The name of the program in messages.  The default is C<"siteconf">.

=back

=back

=cut

use Cwd ();
use Data::Dumper ();
use Encode ();
use File::Basename qw( basename dirname );
use File::ShareDir ();
use File::Spec;
use Getopt::Long ();
use IO::Handle ();  # for $fh->flush() prior to 5.014

use RdKw::I18N::CodeSets ();
use RdKw::L10N::TextDomain ':module' => 'RdKw::WwW::SiteConf::L10N';
use RdKw::WwW::GenGenLib 0.01 qw( escape_deps format_opts parse_opts read_manifest split_opts );
use RdKw::WwW::SiteConf;
use RdKw::WwW::SiteConf::Builder ();
use RdKw::WwW::SiteConf::Makefile ();

# GenGenLib that is locale-aware (and has norm_deps, subs_deps and
# uproot): what configure and render are written for, and no older
our $GENGENLIB_MIN = '0.01_00';
# The perl that configure and render are written for, unless -M5.010 or
# -Mv5.36 asks for a later one
our $PERL_MIN = '5.008';
# Our preferred provider, if (and only if) the user requests it via -M
our $PROVIDER = 'RdKw::WwW::GenGenLib::Template::Provider';

# The state of the current run: set by run, and read by the subs below.
my ($cs, $prog, $usage, %opt, $seq);

sub _status { $! = 0; $? = shift; @_; }

# Good-enough display width: only recognizes
# well-known wide-width character like CJK.
sub _width
{
	my ($s) = @_;
	my $wide = eval { scalar(() = $s =~ /[\p{Ea=W}\p{Ea=F}]/g) } || 0;
	length($s) + $wide;
}


# -S, -D and -O for -i, in order: _do_init gives them to parse_opts.
sub _def_recorder
{
	my ($kind) = @_;
	sub {
		# The empty name is the root of all names: it may be reset,
		# but may not have a value.
		$_[1] =~ /\A[\@!~]?(?:\{[^}]*\})?=/ and die _status 0,
			$cs->tagmsg($prog => $cs->diag(__(
			"%s: empty name."), "-$kind"));
		push @{ $opt{defs} }, [ $kind, $_[1], $seq++ ];
		$opt{$kind}->{$_[1]} = 1 unless $kind eq 'S';
	};
}


# The name and the value of `arg', an argument of -S, which may have
# no modifier or alias in any mode.
sub _split_S
{
	my ($arg) = @_;
	my ($key, $car, $aka, $val) = split_opts($arg, prog => $prog, flag => '-S');
	defined $car || defined $aka and die _status 0,
		$cs->tagmsg($prog => $cs->tagmsg("-S$arg" => __(
		"modifiers are not allowed in -S.")));
	($key, $val);
}

# The settings of -S for -g and -e, as parse_opts reads them in order:
# a name without `=' resets the name and the names under it, and the
# empty name resets every name.  The names in `known' are reserved, with
# their defaults, so that a value may not go above or below one, as in
# -Scmd= or -Smkpath.kid=1.  Returns the values, with the defaults, and
# the names as the arguments set them, without; both with the parts
# joined by `.' again.
sub _settings
{
	my (%known) = @_;
	my %Sd = map { (my $name = $_) =~ tr|.|/|; ($name => $known{$_}); } keys %known;
	my %S = %Sd;
	my %spec;
	foreach my $def (grep { $_->[0] eq 'S' } @{ $opt{defs} }) {
		my $arg = $def->[1];
		_split_S($arg);
		parse_opts(\%S, {}, $arg, 'S', \%Sd, undef, spec => \%spec, prog => $prog);
	}
	my $dots = sub { map { (my $name = $_) =~ tr|/|.|; ($name => $_[0]->{$_}); } keys %{ $_[0] }; };
	# A reset of the root has no record: nothing before it is left.
	+{ $dots->(\%S) },
	+{ $dots->({ map { ($_ => $spec{$_}->[2]) } grep { length } keys %spec }) };
}


# This is the same string bsdtar uses (modulo casing)
# $ tar -taf /dev/null
# tar: Option -a is not permitted in mode -t
sub _not_for_us {
	die _status 0, $cs->tagmsg($prog => $cs->diag(__(
		"option %s is not permitted in mode %s"), @_));
}


sub run
{
	my ($class, $args, %arg) = @_;
	$cs = $arg{codesets} || RdKw::I18N::CodeSets->locale;
	$prog = defined $arg{prog} ? $arg{prog} : 'siteconf';
	local @ARGV = @$args;

	# How to invoke us: `usage: ' (or a translated
	# string under the current locale).  Each sub-
	# sequent line is indented to match its width.
	$usage = do {
		my ($before, $after) = split /\0/, $cs->diag(__("usage: %s"), "\0"), 2;
		defined $after or $after = '';
		my $pad = ' ' x _width($before);
		"$before$prog [-C codeset ...] [-q] [-i|-g|-l|-V] [<args>]$after\n"
		. join '', map { "$pad$prog $_\n" }
			"-i [-fn] [-P preset] [-o [name:]path ...] [-M[-]module[=version] ...]\n"
			. "$pad         [-Sopt=val ...] [-Dvar[=val] ...] [-Ovar[=val] ...]",
			"-g [-An] [-B builddir] [-G generator] [-F manifest] [-R makefile]\n"
			. "$pad         [-o file] [-t [NEED:|WANT:]goal ...] [-Sopt[=val] ...]",
			"-l [-B builddir] [-F manifest] [-s] [-0[octal]]\n"
			. "$pad         [-t [goal][:NEED|:WANT] ...]",
			"-e expr [-e expr ...] [-B builddir] [-Suse[=D=,O]]",
			"-V [-V [-V]]";
	};


	%opt = (D => {}, O => {}, M => [], outputs => [], t => [], defs => [], said => {});
	# Count -P, -M, -S, -D and -O as they come, for the header of configure.
	# (The other options do not alter its text.)  $opt{said} keeps the
	# last -P, and the last -M of each module, as [count, words...].
	$seq = 0;

	my $help;
	my $config = Getopt::Long::Configure(qw( bundling no_ignore_case ));
	my $ok = Getopt::Long::GetOptions(
		'i|init'   => sub { $opt{mode} = 'init' },
		'g|make'   => sub { $opt{mode} = 'make' },
		'l|list'   => sub { $opt{mode} = 'list' },
		'e=s'      => sub { $opt{mode} = 'expand'; push @{ $opt{e} }, $_[1]; },
		'P=s'      => sub {
			$opt{P} = $_[1];
			$opt{said}->{P} = [ $seq++, '-P', $_[1] ];
		},
		'o=s'      => sub { push @{ $opt{outputs} }, $_[1] },
		'M=s'      => sub {
			push @{ $opt{M} }, $_[1];
			my ($module) = ($_[1] =~ /\A-?([^=]*)/);
			# Every perl version shares one key: the last one wins.
			my $key = ($module =~ /\Av?[0-9]/) ? 'perl' : "M$module";
			$opt{said}->{$key} = [ $seq++, "-M$_[1]" ];
		},
		'B=s'      => \$opt{B},
		'G=s'      => \$opt{G},
		# -i, -g and -e each give -S to parse_opts; see _settings for the last two.
		'S:s'      => _def_recorder('S'),
		'D:s'      => _def_recorder('D'),
		'O:s'      => _def_recorder('O'),
		'F=s'      => \$opt{F},
		'R=s'      => \$opt{R},
		't=s'      => $opt{t},
		# (-0 alone is a NUL, -072 a colon: an octal number, as perl's -0 takes)
		'0:s'      => \$opt{0},
		's|sort'   => \$opt{s},
		# (-h prints the usage at once, as if the arguments ended here)
		'h|help'   => sub { $help = 1; die "!FINISH"; },
		'V|version+' => \( my $vee ),
		'q|quiet'  => \$opt{q},
		'A'        => \$opt{A},
		'f|force'  => \$opt{f},
		'n|nono'   => \$opt{n},
		# Reject misplaced -C arguments
		'C:s'      => sub { die _status 0, $cs->tagmsg($prog => __("too late to -C now.")); },
	);
	Getopt::Long::Configure($config);
	if ($help) {
		print $usage;
		return 0;
	}
	$ok or die _status 0, $usage;

	if ($vee) {
		# -V: ours alone; -VV: what we run on, what we found, and how we
		# encode text; -VVV: also where we found modules, generators, our
		# catalogs and share.  None of it goes through $cs->diag, which
		# may not work.  At -VV and above, the list below includes this
		# information.
		if ($vee == 1) {
			print "$prog $RdKw::WwW::SiteConf::VERSION\n";
			return 0;
		}

		print "perl $], @{[ $cs->un_fs($^X) ]}\n";

		# Sorted by module path (with RdKw:: not counted) by hand, not by sort;
		# keep it so.  The version of siteconf is that of SiteConf.pm.
		foreach my $fren (qw(
			version
			Encode::Locale
			File::ShareDir
			RdKw::I18N::CodeSets
			RdKw::L10N::TextDomain
			Template
			URI
			URI::Escape
			RdKw::WwW::GenGenLib
			RdKw::WwW::GenGenLib::Template::Provider
			RdKw::WwW::GenLib
			RdKw::WwW::SiteConf
			RdKw::WwW::SiteConf::L10N
		)) {
			(my $path = "$fren.pm") =~ s!::!/!g;
			eval { require $path; 1; } or next;
			my $name = $fren eq 'RdKw::WwW::SiteConf' ?
				$cs->diag("%#Q", $prog) : $fren;
			$name =~ s/^RdKw:://;
			my $where = $vee > 2 ? " " . _pq($INC{$path}) : "";
			# Obtain version without using symbolic ref :x
			my $ver = $fren->VERSION();
			print "$name$where " . (defined $ver ? $ver : '(none)') . "\n";
		}

		# The generators (-G) that are installed: found, not loaded, so a
		# broken one is listed too
		my @gen = RdKw::WwW::SiteConf::Builder::generators();
		if ($vee > 2) {
			foreach (@gen) {
				my ($G, $file) = @$_;
				print "generator $G " . _pq($file) . "\n";
			}
		} else {
			my @G = map { $_->[0] } @gen;
			print "generator @G\n";
		}

		# (stdin, stdout, stderr are in the order of their file numbers)
		# What each category is set to (empty if it is not), and what it
		# uses for each category: `argv:(=utf-8-strict)' for one that
		# follows the locale, `argv:utf-8-strict' for one that was set
		my @cats = map {
			my $set = $cs->$_();
			defined $set or $set = '';
			my $enc = $cs->encoding($_);
			"$_:" . ($set eq $enc ? $set : "$set(=$enc)");
		} qw( argv env filesys stdin stdout stderr );
		print "@cats\n";
		return 0 unless $vee > 2;

		# Perl-ish quotes, as _pq() makes them; these are bytes, in the system encoding
		my $l10n = $INC{'RdKw/WwW/SiteConf/L10N.pm'};
		if ($l10n) {
			no warnings 'once';
			print "L10N domain " . _pq($RdKw::WwW::SiteConf::L10N::DOMAIN) . "\n";
			print "L10N locale directory " . _pq($RdKw::WwW::SiteConf::L10N::LOCALEDIR) . "\n";
		}
		my $dist = eval { File::ShareDir::dist_dir('WwW-SiteConf') };
		print "share directory " . (defined $dist ? _pq($dist) : '(none)') . "\n";
		return 0;
	}


	# `siteconf init', `siteconf make', `siteconf list'
	if (@ARGV and $ARGV[0] =~ /\A(?:init|make|list)\z/) {
		my $word = shift @ARGV;
		defined $opt{mode} and $opt{mode} ne $word
			and die _status 0, $cs->tagmsg($prog => $cs->diag(__(
				"conflicting modes: %s and %s"), $opt{mode}, $word));
		$opt{mode} = $word;
	}
	defined $opt{mode} or die _status 0, $usage;
	@ARGV and die _status 0, $cs->tagmsg($prog => __("too many arguments"));

	# Keep output routing separate from the defaults written into configure.
	for my $output (@{ $opt{outputs} }) {
		my ($name, $path) = ('configure', $output);
		# Only init maps names to paths; other modes take the whole argument.
		if ($opt{mode} eq 'init' and $output =~ m!\A([^/:]+):(.*)\z!s) {
			($name, $path) = ($1, $2);
			$name eq 'configure' || $name eq 'render'
				or die _status 0, $cs->tagmsg($prog => $cs->diag(__("unknown output name: %q"), $name));
		}
		length $path or die _status 0, $cs->tagmsg($prog => __("empty output path"));
		$opt{mode} eq 'init' ? ($opt{output}->{$name} = $path) : ($opt{o} = $path);
	}


	if ($opt{mode} eq 'init') {
		foreach (qw( 0 A B F G R s )) {
			defined $opt{$_} and _not_for_us("-$_", '-i (init)');
		}
		foreach (qw( t )) {
			@{ $opt{$_} } and _not_for_us("-$_", '-i (init)');
		}
		return _do_init(\%opt);
	} elsif ($opt{mode} eq 'list') {
		foreach (qw( A P f G R n o )) {
			defined $opt{$_} and _not_for_us("-$_", '-l (list)');
		}
		foreach (qw( M )) {
			@{ $opt{$_} } and _not_for_us("-$_", '-l (list)');
		}
		foreach (qw( D O )) {
			%{ $opt{$_} } and _not_for_us("-$_", '-l (list)');
		}
		grep { $_->[0] eq 'S' } @{ $opt{defs} } and _not_for_us('-S', '-l (list)');
		return _do_list(\%opt);
	} elsif ($opt{mode} eq 'expand') {
		foreach (qw( 0 A P f G R F n o s )) {
			defined $opt{$_} and _not_for_us("-$_", '-e');
		}
		foreach (qw( M t )) {
			@{ $opt{$_} } and _not_for_us("-$_", '-e');
		}
		foreach (qw( D O )) {
			%{ $opt{$_} } and _not_for_us("-$_", '-e');
		}
		# -Suse alone is -Suse=D=.
		my $args;
		($opt{S}, $args) = _settings(use => 'D=');
		foreach (sort keys %$args) {
			$_ eq 'use' or _not_for_us("-S$_", '-e');
		}
		return _do_expand(\%opt);
	} else {
		# Just as a side remark, I don't think `siteconf make'
		# makes a lot of sense sense.  it stands for generate, but
		# i wrote make so that it'd be four letters like init.
		foreach (qw( 0 P f s )) {
			defined $opt{$_} and _not_for_us("-$_", '-g (make)');
		}
		foreach (qw( M )) {
			@{ $opt{$_} } and _not_for_us("-$_", '-g (make)');
		}
		foreach (qw( D O )) {
			%{ $opt{$_} } and _not_for_us("-$_", '-g (make)');
		}
		# The generator's own options are reserved names for -S.
		my (undef, $S) = _settings(map { ($_ => undef) } RdKw::WwW::SiteConf::Builder->new(
			defined $opt{G} && length $opt{G} ? $opt{G} : 'make')->options);
		my %Doverrides;
		foreach my $Dk (qw( F R )) {
			if (defined $opt{$Dk}) {
				$Doverrides{$Dk} = $opt{$Dk};
			}
		}
		my $sc = RdKw::WwW::SiteConf->new(
			%Doverrides ? ( D => \%Doverrides ) : (),
			B => $opt{B},
			quiet => $opt{q},
			strict => $opt{A},
			dry => $opt{n},
			prog => $prog,
			goals => $opt{t},
			S => $S,
		);
		$sc->generate($opt{G}, $opt{o});

		if ($sc->failed()) {
			# Keep the quotes: xgettext reads {q} as the start of a
			# q}...} string, and misses the message below.
			$opt{'q'} and return 1;
			die _status 1 << 8, $cs->tagmsg(E => $cs->diag(__(
				"missing soft dependencies and -A was requested."
			)));
		}

		return 0;
	}
}


# ---

# Each name (the first of each pair), with the separator after it
sub _put
{
	my $sep = shift;
	for (@_) {
		print STDOUT $_->[0], $sep or die $cs->tagmsg($prog => $cs->diag(__(
			"cannot write to stdout: %m")));
	}
}

# -s: fewer segments first; then the first segment that differs, by
# Unicode code point.  Never by locale (LC_COLLATE): the order must be
# the same everywhere.
sub _by_segments
{
	no locale;
	my ($x, $y) = @_;
	@$x <=> @$y and return @$x <=> @$y;
	for my $i (0 .. $#$x) {
		my $c = $x->[$i] cmp $y->[$i];
		return $c if $c;
	}
	0;
}

# `siteconf -l': the names, for other programs (tar -T, xargs -0), so
# they are encoded with the file system encoding -- and not as a message is,
# with \x{...} for what cannot be: an unencodable name is an error.
sub _do_list
{
	# aw, Why not leave it to PerlIO? :(
	binmode STDOUT, ':raw';

	my ($opt) = @_;
	my $sep = "\n";
	if (defined $opt->{0}) {
		$opt->{0} =~ /\A[0-7]{0,3}\z/
			&& (my $ord = oct($opt->{0} || 0)) <= 0377
			or die _status 0, $cs->tagmsg($prog => $cs->diag(__(
				"%#q: not a valid ASCII octal rune"),
				"-0$opt->{0}"));
		$sep = chr $ord;
	}
	eval {
		# -F and an INCLUDE are read from ${A}, with what is configured
		# in -B.  Without -B, an unconfigured current directory is
		# tolerated with the defaults B=. A=. F=MANIFEST.  -B /dev/null
		# reads nothing, and leaves them relative to the current directory.
		my %D;
		my $B = defined $opt->{B} ? $opt->{B} : '.';
		if ($B eq '/dev/null' || $B eq File::Spec->devnull) {
			# Read nothing.
		} elsif (eval { %D = RdKw::WwW::GenGenLib::load_vars($B, prog => undef); 1; }) {
			# A is from B, and F from A.  We do not come back.
			my $root = File::Spec->rel2abs($D{A}, File::Spec->rel2abs($B,
				$cs->un_fs(Cwd::getcwd())));
			chdir $cs->to_fs($root, { prog => $prog }) or die $cs->diag(__(
				"cannot find the project root %q: %m"), $D{A}) . "\n";
			$D{A} = '.';
		} elsif (defined $opt->{B}) {
			die $@;
		} else {
			%D = ();
		}
		my $file = defined $opt->{F} ? $opt->{F}
			: defined $D{F} ? $D{F} : 'MANIFEST';
		my $mf = read_manifest(\%D, $file, { prog => undef });
		my (%seen, @name);
		for my $t (@{ $opt->{t} } ? @{ $opt->{t} } : ':') {
			my ($goal, $type) = split /:/, $t, 2;
			length $goal or undef $goal;
			my @kind = !defined $type || $type eq '' ? qw( needed wanted )
				: $type eq 'NEED' ? 'needed'
				: $type eq 'WANT' ? 'wanted'
				: die _status 0, $cs->tagmsg($prog => $cs->diag(__(
					"%q: expected NEED or WANT, not %q"),
					"-t $t", $type));
			push @name, grep { !$seen{$_}++ } map { $mf->$_($goal) } @kind;
		}
		# With -s, keep each name as the file system encodes it, and its
		# segments as characters, to sort by.
		my @fs;
		for my $name (@name) {
			my $fs = $cs->to_fs($name, { prog => $mf->file });
			index($fs, $sep) < 0 or die _status 0, $cs->diag(__(
				# HEY!  the %s is the separator, as the option that
				# specifies it: -0 for a NUL, -012 for a newline
				"%q: %q conflicts with record separator %s"),
				$file, $name, sprintf('-0%o', ord $sep)) . "\n";
			# A name is written as it comes, unless it is to be sorted.
			if ($opt->{s}) {
				push @fs, [ $fs, [ split m!/!, $name, -1 ] ];
			} else {
				_put($sep, [ $fs ]);
			}
		}
		_put($sep, sort { _by_segments($a->[1], $b->[1]) } @fs) if $opt->{s};
		1;
	} or die $cs->tagmsg($prog => "$@");
	STDOUT->flush() or die $cs->tagmsg($prog =>
		$cs->diag(__("cannot write to stdout: %m")));
	0;
}

# `siteconf -e': the values of the expressions, with the maps that
# -Suse selects, from MY/config.mk and MY/option.mk.
sub _do_expand
{
	my ($opt) = @_;
	my $use = $opt->{S}->{use};
	my $B = defined $opt->{B} ? $opt->{B} : '.';
	my $name = qr/\w+(?:[.\/]\w+)*/;
	my %var;
	# The commas of a {...} list are not those of the items.
	foreach my $item (length $use ? split(/,(?![^{]*\})/, $use, -1) : ()) {
		my ($map, $eq, $prefix, $names) = ($item =~ /\A([DO])(?:(=)($name)?)?(?:\{([^{}]*)\})?\z/)
			or die _status 0, $cs->tagmsg($prog => $cs->diag(__(
			# HEY!  %Q is the value of -Suse, such as D=,O, and %q
			# is the first faulty import statement of this list.
			"-Suse=%Q: bad import statement %q"),
			$use, $item));
		$prefix = $eq ? '' : $map unless defined $prefix;
		$prefix =~ tr|.|/|;
		my @pick;
		if (defined $names) {
			length $names or next;
			foreach my $n (split /,/, $names, -1) {
				$n =~ /\A$name\z/ or die _status 0,
					$cs->tagmsg($prog => $cs->diag(__(
					# HEY!  %Q is the value of -Suse, %q one name in it, and
					# the last %s a name that it could be.
					"-Suse=%Q: %q should be a name, such as %s"),
					$use, $n, 'www.site_url'));
				(my $k = $n) =~ tr|.|/|;
				push @pick, $k;
			}
		}
		my @how = (@pick ? (pick => \@pick, optional => 1, nullable => 1) : (),
			prog => $prog);
		my %map = $map eq 'D'
			? RdKw::WwW::GenGenLib::load_vars($B, @how)
			: RdKw::WwW::GenGenLib::load_opts($B, @how);
		# ${O.www.title} is the name O/www/title.
		foreach (@pick ? @pick : keys %map) {
			$var{ length $prefix ? "$prefix/$_" : $_ } = $map{$_};
		}
	}
	my $mk = RdKw::WwW::SiteConf::Makefile->new(D => \%var);
	my $enc = $cs->encoding('stdout');
	my @out;
	foreach my $expr (@{ $opt->{e} }) {
		my $where = $cs->diag('-e %q', $expr);
		my $val;
		eval { $val = $mk->expand($expr, where => $where); 1; } or do {
			my $e = $@;
			ref $e && $e->isa('RdKw::WwW::SiteConf::Undefined')
				or die _status 0, $e;
			# An undefined variable is no syntax error: the status is
			# 1, and -q leaves out the message.
			$opt->{q} and return 1;
			die _status 1 << 8, "$e";
		};
		defined $val or next;
		my $bytes = eval {
			Encode::encode($enc, "$val\n", Encode::FB_CROAK() | Encode::LEAVE_SRC());
		};
		defined $bytes or die _status 0, $cs->tagmsg($prog => $cs->diag(__(
			# HEY!  The first %s is where, as -e `${x}', and the
			# second the encoding of the standard output.
			"%s: the value should be representable in %s (stdout)"),
			$where, $enc));
		push @out, $bytes;
	}
	binmode STDOUT, ':raw';
	print STDOUT @out and STDOUT->flush() or die $cs->tagmsg($prog =>
		$cs->diag(__("cannot write to stdout: %m")));
	0;
}

# `share' lives where File::ShareDir finds it: alongside the modules
# we were loaded from (so under blib/ in a built checkout), and nowhere
# else.  No environment variable, no path relative to us.
sub _share_file
{
	my ($file) = @_;
	my $path = eval { File::ShareDir::dist_file('WwW-SiteConf', $file) };
	defined $path or die _status 0,
		$cs->tagmsg($prog => $cs->diag(__(
		"cannot find %q (is WwW-SiteConf installed?)"),
		"share/$file"));
	$cs->un_fs($path, { prog => $prog });
}

sub _slurp
{
	my ($file) = @_;
	open my $fh, '<:encoding(UTF-8)', $cs->to_fs($file, { prog => $prog })
		or die $cs->tagmsg($prog => $cs->diag(__(
			"cannot open file %q: %m"), $file));
	my $text = do { local $/; readline $fh; };
	close $fh or die $cs->tagmsg($prog => $cs->diag(__(
		"cannot read file %q: %m"), $file));
	$text;
}

# A Perl string literal
sub _pq
{
	my ($s) = @_;
	Data::Dumper->new([$s])->Terse(1)->Indent(0)->Useqq(1)->Dump();
}

# Perl key preceding a fat comma
sub _pK
{
	my ($K) = @_;
	# Perl reads an identifier or a run of digits as a bare key; the
	# empty name and a name like `1x' are syntax errors unless quoted.
	($K =~ /\A(?:[A-Z_a-z][0-9A-Z_a-z]*|[0-9]+)\z/) ? $K : _pq($K);
}

sub _hash_lines
{
	no locale;
	my ($H, $Hauto) = @_;
	# NOTE: this may have been Hbody but the b
	# ran to the front and the d is gone and
	# there is a second o and... well.  it's just
	# how i feel now.
	my $Hoboy = join "\n", map {
		(my $entry = _pK($_->[0]) . ' => ' . $_->[1] . ',') =~ s/^(?=.)/\t/mg;
		$entry;
	} sort {
		$a->[0] cmp $b->[0];
	} (
		map ([ $_, _pq($H->{$_}) ], keys %$H),
		map ([ $_, $Hauto->{$_} ], keys %$Hauto),
	);
	length $Hoboy ? "\n" . $Hoboy . "\n" : $Hoboy;
}

# What `-i' was told, as comment lines (none, if it was told nothing)
sub _args_comment
{
	my ($args) = @_;
	return '' unless @$args;
	my $line = join ' ', map { RdKw::WwW::SiteConf::Builder::shell_quote($_) } @$args;
	$line =~ s/\n/\n# /g;
	"# options: $line\n#\n";
}

# After parse_opts reads `arg', record its count `at' in the entry of
# `spec' for its name, after the flag, the alias, and the value that
# parse_opts records.  parse_opts writes undef both for a reset and for
# no change, so [4] is true after a bare `name' resets the value, and
# [5] is true after `name~' resets the sidecar.  [6] is the count of
# the last bare `name'.
sub _spec_mark
{
	my ($spec, $arg, $at) = @_;
	my ($key, $car, $aka, $val) = split_opts($arg, prog => $prog);
	my $e = $spec->{$key};
	$e->[3] = $at;
	if (defined $val) {
		$e->[4] = 0;
	} elsif (!defined $car && !defined $aka) {
		$e->[4] = 1;
		$e->[6] = $at;
	}
	$e->[5] = $car == -1 ? 1 : 0 if defined $car;
	return;
}

# The arguments for the option -`kind' that do what `spec' records, each
# as [count, words...].  The value of a name and its sidecar do not
# depend on each other, so one argument can set both.
sub _spec_args
{
	my ($kind, $spec) = @_;
	map {
		my $e = $spec->{$_};
		my $car = defined $e->[0] ? $e->[0] : $e->[5] ? -1 : undef;
		my @words;
		if (defined $e->[2]) {
			@words = ("-$kind" . format_opts($_, $car, $e->[1], $e->[2]));
		} else {
			push @words, "-$kind" . format_opts($_) if $e->[4];
			push @words, "-$kind" . format_opts($_, $car, $e->[1])
				if defined $car || length $e->[1];
		}
		@words ? [ $e->[3], @words ] : ();
	} keys %$spec;
}

sub _do_init
{
	my ($opt) = @_;
	# The definitions that every configure has.  Each must have a
	# value that is not empty; -S sets them, and -D sets the rest.
	my %Dd = (
		A => '.',
		B => '.',
		a => 'html',
		b => 'site',
		c => 'temp',
		R => 'Makefile.in',
		F => 'MANIFEST',
		e => '.ok',
	);
	# Definitions that configure finds itself, when it runs: the perl
	# that runs it, the configured perl path, and the shell of that perl.
	# None is there unless -Svar.perl=NAME, -Svar.perlpath=NAME, or
	# -Svar.sh=NAME names it; -Svar.perl alone, and -Svar.perl= too, is
	# the default again, which is none.
	my %Svd = ( 'var/perl' => '', 'var/perlpath' => '', 'var/sh' => '' );
	my %Svx = %Svd;
	my (%De, %Dm);
	for (
		[ 'var/perl',     '$^X',                     N__('Perl interpreter') ],
		[ 'var/perlpath', '$Config::Config{perlpath}', N__('Configured Perl interpreter') ],
	) {
		my ($k, $expr, $msg) = @$_;
		chomp ($De{$k} = <<"EOF");
do {
	require Config;
	my \$perl = $expr;
	unless (\$^O eq 'VMS') {
		my \$exe = \$Config::Config{_exe};
		\$perl .= \$exe
			if defined \$exe && length \$exe
			&& \$perl !~ /\\Q\$exe\\E\\z/i;
	}
	un_fs(\$perl);
}
EOF
		$Dm{$k} = $msg;
	}
	for ('var/sh') {
		$De{$_} = 'do { require Config; un_fs($Config::Config{sh}); }';
		$Dm{$_} = N__('Bourne shell');
	}
	# The options that the web preset reads as its site URL and base
	# URL.  -Sopt.site_url=NAME and -Sopt.base_url=NAME name others;
	# -Sopt.site_url alone is the default again.
	my %Sod = ( 'opt/site_url' => 'www.site_url', 'opt/base_url' => 'www.base_url' );
	my %Sox = %Sod;
	my %Om = (
		'opt/site_url' => N__('Absolute base URL'),
		'opt/base_url' => N__('Host-relative base URL'),
	);
	# The defaults that configure gets (%Dex, %Dx, %Ox) and their
	# sidecars (%DK, %OK), as -S, -D and -O set them, in order.
	my (%D, %Dx, %DK, %Ss, %Ds);
	my (%O, %Ox, %OK, %Os);
	my %spec = (S => \%Ss, D => \%Ds, O => \%Os);
	%Dx = %Dd;
	foreach my $def (@{ $opt->{defs} }) {
		my ($kind, $arg, $at) = @$def;
		if ($kind eq 'S') {
			# A setting is a value or its default, and -D selects its
			# file.  The empty name resets every setting by hand:
			# parse_opts would reset what -D set too.
			my ($k) = _split_S($arg);
			(my $opt_k = $k) =~ tr|/|.|;
			# A name of a map, or the parent of one: -Svar resets
			# -Svar.perl, -Svar.perlpath and -Svar.sh.
			my $in = sub { exists $_[0]->{$k} || grep { index($_, "$k/") == 0 } keys %{ $_[0] } };
			if (!length $k) {
				foreach my $map ([ \%Dx, \%Dd ], [ \%Svx, \%Svd ], [ \%Sox, \%Sod ]) {
					my ($H, $Hd) = @$map;
					$H->{$_} = $Hd->{$_} foreach keys %$Hd;
				}
				# Nothing that -S set before it is left to record.
				%Ss = ( '' => [ undef, '', undef ] );
			} elsif (!exists $Dd{$k} && !$in->(\%Svd) && !$in->(\%Sod)) {
				die _status 0, $cs->tagmsg($prog => $cs->diag(__(
				# HEY!  The first %s is the name of the option, such as
				# x, and the second %s the names that it may be.
				"-S%s: no such setting (valid: %s)"),
				$opt_k, 'ABabcRFe, var.perl, var.perlpath, var.sh, opt.site_url, opt.base_url'));
			} elsif ($in->(\%Svd)) {
				parse_opts(\%Svx, {}, $arg, 'S', \%Svd, undef,
					closed => 1, spec => \%Ss, prog => $prog);
			} elsif ($in->(\%Sod)) {
				parse_opts(\%Sox, {}, $arg, 'S', \%Sod, undef,
					closed => 1, spec => \%Ss, prog => $prog);
			} else {
				parse_opts(\%Dx, \%DK, $arg, 'S', \%Dd, undef,
					closed => 1, spec => \%Ss, prog => $prog);
			}
		} else {
			my ($H, $Hk, $Hd) = $kind eq 'O'
				? (\%Ox, \%OK, {}) : (\%Dx, \%DK, \%Dd);
			my ($k, $car, $aka, $val) = parse_opts($H, $Hk, $arg, $kind, $Hd,
				undef, spec => $spec{$kind}, prog => $prog);
			# Bare -Dname or -Oname reserves an undef slot for configure
			# when it has no default, rather than deleting the key.
			if (length $k && !defined $car && !defined $aka && !defined $val) {
				my $p = $k;
				while ($p =~ s{/[^/]+\z}{}) {
					defined $H->{$p} and die _status 0,
						$cs->tagmsg($prog => $cs->tagmsg("-$kind" => $cs->diag(__(
						"%q conflicts with defined name %q"),
						$k, $p)));
					delete $H->{$p};
					exists $Hd->{$p} and die _status 0,
						$cs->tagmsg($prog => $cs->tagmsg("-$kind" => $cs->diag(__(
						"%q conflicts with reserved name %q"),
						$k, $p)));
				}
				exists $H->{$k} or $H->{$k} = undef;
			}
		}
		_spec_mark($spec{$kind}, $arg, $at);
	}
	# -Sa=src -Da@ is fine: -D only selects the file of a setting.
	# -Sa, -Da, -S and -D only restore defaults, so -Sa=src -Da and
	# -Sa -Da=html are fine too: the later one wins.
	foreach my $k (sort keys %Ds) {
		$Ss{$k} && defined $Ss{$k}->[2] && defined $Ds{$k}->[2] and die _status 0,
			$cs->tagmsg($prog => $cs->diag(__(
			"conflicting options: %s and %s"),
			"-S$k", "-D$k"));
	}
	foreach my $k (sort keys %Dd) {
		defined $Dx{$k} && length $Dx{$k} or die _status 0,
			$cs->tagmsg($prog => $cs->diag(__(
			# HEY!  %s is the name of an option, such as a.
			# The next message is the same.
			"-S%s may not be empty."), $k));
	}
	foreach my $k (qw( b c )) {
		File::Spec->file_name_is_absolute($Dx{$k})
			and die _status 0, $cs->tagmsg($prog => $cs->diag(__(
				"-S%s must be a relative path."), $k));
		grep { $_ eq File::Spec->updir } File::Spec->splitdir($Dx{$k})
			and die _status 0, $cs->tagmsg($prog => $cs->diag(__(
				"-S%s may not climb out of the build directory."), $k));
	}
	# The names of -Svar.perl and -Svar.sh, as read_make reads them.
	my (%said);
	foreach my $k (sort keys %Svd) {
		my $v = $Svx{$k};
		defined $v && length $v or next;
		(my $opt_k = $k) =~ tr|/|.|;
		my ($name, $car, $aka, $val) = eval { split_opts($v, prog => $prog) };
		defined $name && length $name && !defined $car && !defined $aka
			&& !defined $val or die _status 0,
			$cs->tagmsg($prog => $cs->diag(__(
			# HEY!  %s is the name of the option, such as var.perl,
			# %Q and %q its value, and the last %s a name that it
			# could be.
			"-S%s=%Q: %q should be a name, such as %s"),
			$opt_k, $v, $v, 'bin.perl'));
		my $opt = "-S" . format_opts($k, undef, "", format_opts($name));
		my $other = exists $Dd{$name} ? "-S$name" : $said{$name};
		defined $other and die _status 0,
			$cs->tagmsg($prog => $cs->diag(__(
			"conflicting options: %s and %s"), $opt, $other));
		$said{$name} = $opt;
		$D{$name} = $k;
		# Given -Svar.perl, configure finds the value of bin.perl, and
		# -D may not give it one; -Dbin.perl@ is fine, as -Sa=src -Da@ is.
		# -Dbin.perl reserves the name with no value, which a later
		# -Svar.perl=bin.perl fills, but which may not follow it.
		my $e = $Ds{$name};
		$e && (defined $e->[2] || $e->[4] && $e->[6] > $Ss{$k}->[3]) and die _status 0,
			$cs->tagmsg($prog => $cs->diag(__(
			"conflicting options: %s and %s"),
			$opt, '-D' . format_opts($name)));
	}

	# -SA is project root, which scripts like render should resolve against.
	# (Claude calls this ``tools'' which I don't like, but if you hear that
	# floating around... it's the same idea yeah.)
	my $A = $Dx{A};

	my $preset = '';
	my $render;
	if (defined $opt->{P} and $opt->{P} ne 'none') {
		$opt->{P} =~ /\A\w+\z/
			or die _status 0, $cs->tagmsg($prog => $cs->diag(__(
			"bad preset name: %q"), $opt->{P}));
		my $file = eval { _share_file("presets/$opt->{P}.config") }
			or die _status 0, $cs->tagmsg($prog => $cs->diag(__(
			"no such preset: %q"), $opt->{P}));
		$preset = _slurp($file);
		$preset =~ s/\n*\z/\n/;
		$render = eval { _share_file("presets/$opt->{P}.render") };
	}
	# -Sopt.site_url and -Sopt.base_url: the web preset reads the options
	# that they name, which @URL_OPTS@ lists in its configure part and
	# its render.
	if (defined $opt->{P} && $opt->{P} eq 'web') {
		foreach my $k (sort keys %Sod) {
			my $v = $Sox{$k};
			(my $opt_k = $k) =~ tr|/|.|;
			my ($name, $car, $aka, $val) = eval { split_opts($v, prog => $prog) };
			defined $name && length $name && !defined $car && !defined $aka
				&& !defined $val or die _status 0,
				$cs->tagmsg($prog => $cs->diag(__(
				"-S%s=%Q: %q should be a name, such as %s"),
				$opt_k, $v, $v, $Sod{$k}));
			my $opt = "-S" . format_opts($k, undef, "", format_opts($name));
			exists $O{$name} and die _status 0,
				$cs->tagmsg($prog => $cs->diag(__(
				"conflicting options: %s and %s"), $opt,
				"-S" . format_opts($O{$name}, undef, "", format_opts($name))));
			$O{$name} = $k;
		}
		my %url = reverse %O;
		$opt->{url_opts} = join ' ', @url{qw( opt/site_url opt/base_url )};
		$preset =~ s/\@URL_OPTS\@/$opt->{url_opts}/g;
	} else {
		foreach my $k (sort keys %Sod) {
			exists $Ss{$k} or next;
			(my $opt_k = $k) =~ tr|/|.|;
			die _status 0, $cs->tagmsg($prog => $cs->diag(__(
				# HEY!  %s is the name of the option, such as
				# opt.site_url.
				"-S%s needs the web preset (-P web)."), $opt_k));
		}
	}
	# The render reads the variables A, B, a, b and c.  Each that has a
	# file of its own in ${B}/MY/var is a JUST-NEED of the render.  The
	# web preset's URL options are optional: a page that uses them
	# JUST-NEEDs them itself.  When both have files, the render needs
	# nothing of MY/option.mk.
	{
		my @var = grep { defined } map { _sidecar_path(\%DK, $_) }
			qw( A B a b c );
		my @opt;
		if (defined $opt->{url_opts}) {
			@opt = map { scalar _sidecar_path(\%OK, $_) }
				split ' ', $opt->{url_opts};
		}
		my $all_opt = @opt && !grep { !defined } @opt;
		$opt->{car_needs} = [
			($all_opt ? (map { "\${B}/MY/opt/"
				. escape_deps($_, { unicode => 1 })
			} @opt) : '${B}/MY/option.mk'),
			(map { "\${B}/MY/var/$_" } @var),
		];
	}
	# configure must find these: requirements declared by the preset (in `# USE:
	# module[=version]' lines), then -Mmodule or -Mmodule=version.  Keyed
	# by module, so that a later one replaces the earlier.  -M-module
	# (or -Mmodule=, with nothing after the =) drops it.
	my (%mods, $mods);
	my @spec = ($preset =~ /^# USE: (\S+)$/mg, @{ $opt->{M} });
	my %user;
	my $minperl = $PERL_MIN;
	for my $m (@spec) {
		my ($drop, $module, $min) = $m =~ /\A(-?)([^=]*)(?:=(.*))?\z/s;
		# A module name cannot start with a digit, so -M5.010 and
		# -Mv5.36 name the perl version in `use VERSION' instead.
		if ($module =~ /\Av?[0-9]/) {
			$drop and die _status 0, $cs->tagmsg($prog => $cs->diag(__(
				"%s: cannot drop core dependencies"), "-M$m"));
			defined $min || $module !~ /\Av?[0-9][0-9._]*\z/
			|| !eval { version->parse($module); 1; }
				and die _status 0, $cs->tagmsg($prog => $cs->diag(__(
				"%s: bad version"), "-M$m"));
			_version_ge($module, $PERL_MIN)
				or die _status 0, $cs->tagmsg($prog => $cs->diag(__(
				"%s: version %s or later is required"),
				"-M$m", $PERL_MIN));
			$minperl = $module;
			next;
		}
		$module =~ /\A\w+(?:::\w+)*\z/
			or die _status 0, $cs->tagmsg($prog => $cs->diag(__(
			# HEY!  %s is the option, as -MModule=version (here and
			# in the next four)
			"%s: bad module name"), "-M$m"));
		$drop && defined $min
			and die _status 0, $cs->tagmsg($prog => $cs->diag(__(
			"%s: no version for what is dropped"), "-M$m"));
		my $version_given = defined $min;
		$min = $drop ? '' : 0 unless $version_given;
		$min =~ /\A(?:v?[0-9][0-9._]*|0|)\z/
			or die _status 0, $cs->tagmsg($prog => $cs->diag(__(
				"%s: bad version"), "-M$m"));
		if ($min eq '') {
			$module eq 'RdKw::WwW::GenGenLib'
			|| $module eq 'RdKw::I18N::CodeSets'
			|| $module eq 'RdKw::L10N::TextDomain'
			and die _status 0, $cs->tagmsg($prog => $cs->diag(__(
				"%s: cannot drop core dependencies"),
				"-M$m"));
			delete $mods{$module};
		} elsif ($module eq 'RdKw::WwW::GenGenLib'
			&& !_version_ge($min, $GENGENLIB_MIN))
		{
			# Without an explicit version, use the required version.
			$version_given and die _status 0,
				$cs->tagmsg($prog => $cs->diag(__(
				"%s: version %s or later is required"),
				"-M$m", $GENGENLIB_MIN));
			$mods{$module} = $GENGENLIB_MIN;
		} else {
			$mods{$module} = $min;
		}
		$user{$module} = 1;
	}
	$opt->{minperl} = $minperl;
	if (defined $render) {
		# provider is true only when -M asks for it: no preset does.
		$opt->{provider} = $user{$PROVIDER} && exists $mods{$PROVIDER};
	}
	$mods = join "\n", map { "\t\t[ " . _pq($_) .  ", " . _pq($mods{$_}) . " ],"; } sort keys %mods;
	exists $opt->{output}->{render} && !defined $render
		and die _status 0, $cs->tagmsg($prog => __(
			"preset does not supply a render output"));
	# The help of configure, as rows of its tables (see there): -D beyond
	# A B a b R F e (which configure already describes), and -O, with
	# what we know of them (translated with __ there, so marked with N__ here)
	# Names are written with `.' on the command line.
	# The definitions of -Svar.perl and -Svar.sh come first, with what
	# configure computes for them.
	my @Duser = grep { !exists $Dd{$_} && !exists $D{$_} } sort keys %Dx;
	my %Dauto = map { $_ => $De{ $D{$_} } } keys %D;
	my $Dhelp = join "\n", (map {
		my $Dm = 'N__(' . _pq($Dm{ $D{$_} }) . ')';
		my $Dv = '$Dd{' . _pK($_) . '}';
		(my $name = $_) =~ tr|/|.|;
		"\t[ " . _pq("-D$name") . qq(, $Dm, $Dv ],);
	} sort keys %D), map {
		my $Dv = '$Dd{' . _pK($_) . '}';
		(my $name = $_) =~ tr|/|.|;
		"\t[ " . _pq("-D$name") . qq(, "", $Dv ],);
	} @Duser;
	# The options of the web preset are there even without a default.
	my %Oseen;
	my $Ohelp = join "\n", map {
		(my $name = $_) =~ tr|/|.|;
		my $Om = exists $O{$_} ? 'N__(' . _pq($Om{ $O{$_} }) . ')' : qq("");
		my $Ov = '$Od{' . _pK($_) . '}';
		"\t[ " . _pq("-O$name") . qq(, $Om, $Ov ],);
	} grep { !$Oseen{$_}++ } sort keys %Ox, keys %O;
	my $text = _slurp(_share_file('configure.in'));
	my %subs = (
		PROG => $prog,
		VERSION => $RdKw::WwW::SiteConf::VERSION,
		MINPERL => $opt->{minperl},
		ARGS => _args_comment([ map { @$_[1 .. $#$_] }
			sort { $a->[0] <=> $b->[0] }
			values(%{ $opt->{said} }),
			map { _spec_args($_, $spec{$_}) } qw( S D O ) ]),
		DDEF => _hash_lines(\%Dx, \%Dauto),
		ODEF => _hash_lines(\%Ox),
		DKAR => _hash_lines(\%DK),
		OKAR => _hash_lines(\%OK),
		MODS => length($mods) ? "\n$mods\n\t" : "",
		PRESET => $preset,
		VARHELP => length($Dhelp) ? "$Dhelp\n" : "",
		OPTHELP => length($Ohelp) ? "\n$Ohelp\n" : "",
	);
	$text =~ s/@(\w+)@/
		exists $subs{$1} ? $subs{$1} : die _status 0,
			$cs->tagmsg($prog => $cs->diag(__(
			"%s template: unknown placeholder %q"),
			'configure', "\@$1\@"));
		/ge;

	my $out = exists $opt->{output}->{configure}
		? $opt->{output}->{configure} : 'configure';
	my %out = ( configure => $out );
	if (defined $render) {
		my $name = defined $opt->{output}->{render}
			? $opt->{output}->{render} : 'render';
		my $dest = $name eq '/dev/null'
			? $name : File::Spec->catfile($A, $name);
		$out{render} = $dest;
	}

	my %written;
out:	while (my ($name, $dest) = each %out) {
		next if $dest eq '/dev/null';
		my $dest_fs = $cs->to_fs($dest, { prog => $prog });
		my $exists = (-e $dest_fs || -l $dest_fs);
		if (!$opt->{f} && $exists) {
			print STDERR
				$cs->diag(__("Not changing %#q"), $dest),
				"\n" unless $opt->{q};
			next out;
		}
		my $contents;
		if ($name eq 'configure') {
			$contents = $text;
		} elsif ($name eq 'render') {
			$contents = _render_text($opt, $render);
		} else {
			die "Unreachable";
		}
		if ($opt->{n}) {
			# Fail as open would if the parent directory is missing.
			-e $cs->to_fs(dirname($dest), { prog => $prog })
				or die $cs->tagmsg($prog => $cs->diag(__(
					"cannot create file %q: %m"), $dest));
			$written{$name} = 1;
			print STDERR $cs->diag(
				# HEY!  These are "Overwrote" and "Wrote" (see
				# below) with -n, which writes nothing.
				$exists ? __("Would overwrite %#q") : __("Would write %#q"), $dest),
				"\n" unless $opt->{q};
			next out;
		}
		if ($exists && !(-l $dest_fs || unlink $dest_fs)) {
			print STDERR $cs->tagmsg($prog => $cs->diag(__(
				"cannot remove %q: %m"), $dest))
				unless $opt->{q};
		}
		open my $fh, '>:encoding(UTF-8)', $dest_fs
			or die $cs->tagmsg($prog => $cs->diag(__(
				"cannot create file %q: %m"), $dest));
		print $fh $contents and close $fh
			or die $cs->tagmsg($prog => $cs->diag(__(
				"cannot write file %q: %m"), $dest));
		unless (chmod 0777 & ~umask, $dest_fs) {
			print STDERR $cs->tagmsg($prog => $cs->diag(__(
				"cannot chmod file %q: %m"), $dest))
				unless $opt->{q};
		}
		$written{$name} = 1;
		print STDERR $cs->diag(
			# HEY!  "Overwrote" clobbers a file the user
			# explicitly lets us with -f, and "wrote" means
			# the file is simply created.  I don't know why
			# Claude felt the need to clarify this; this
			# seems pretty clear to me. :/
			$exists ? __("Overwrote %#q") : __("Wrote %#q"), $dest),
			"\n" unless $opt->{q};
	}
	unless ($written{configure} || $out{configure} eq '/dev/null') {
		my $msg = ($out{configure} eq 'configure'
			? __("You already have configure.")
			: $cs->diag(__("You already have configure at %q."), $out{configure}))
			. "\n" . __(
			"Pass -o /dev/null if you did mean to not generate configure,\n"
			. "or -f to overwrite the existing one.");
		print STDERR $cs->tagmsg(E => $msg) unless $opt->{q};
		return 1;
	}
	return 0;
}

# The path of `name' under MY/var or MY/opt, if the sidecar map `K'
# gives it a file of its own; else undef.  This follows load_mdir: the
# nearest flag of the name or of a parent turns the file on or off,
# and the alias of the name itself is the path.
sub _sidecar_path
{
	my ($K, $name) = @_;
	my @up = ($name);
	my $parent = $name;
	push @up, $parent while $parent =~ s{/[^/]*\z}{};
	push @up, '';
	my $car = 0;
	foreach my $key (@up) {
		defined $K->{$key} or next;
		my ($flag) = ($K->{$key} =~ /\A([01]?)/);
		length $flag or next;
		$car = $flag;
		last;
	}
	$car or return;
	my ($aka) = defined $K->{$name} ? ($K->{$name} =~ /,(.+)\z/s) : ();
	defined $aka or return $name;
	$aka =~ tr|.|/|;
	$aka;
}

sub _version_ge
{
	my ($have, $want) = @_;
	my $ok = eval { version->parse($have) >= version->parse($want) };
	$ok ? 1 : 0;
}

# Generates <preset>.render.
sub _render_text
{
	my ($opt, $render) = @_;
	my ($path, $name, $path_q);
	if (defined $opt->{output}->{render}) {
		$path = $opt->{output}->{render};
		$name = basename($path) eq 'render'
			? 'render' : "$path (render)";
	} else {
		$path = 'render';
		$name = 'render';
	}
	$path_q = RdKw::WwW::SiteConf::Builder::shell_quote($path);
	my $text = _slurp($render);
	my $provider = $opt->{provider};
	my %sub = (
		# PATH is a spec, in its HAVE and in Makefile.in: a $ is a $.
		PATH => escape_deps($path, { unicode => 1 }),
		PATH_Q => $path_q,
		NAME => $name,
		MINPERL => $opt->{minperl},
		# The options of -Sopt.site_url and -Sopt.base_url
		URL_OPTS => defined $opt->{url_opts} ? $opt->{url_opts} : '',
		# Header lines, each with its line feed
		CAR_NEEDS => join('', map { "# JUST-NEED: $_\n" }
			@{$opt->{car_needs}}),
		# Template opens the files itself: by the names
		# the file system knows them by.
		# (the provider names files itself)
		APATH_FS => $provider ? '$apath' : "\$cs->to_fs(\$apath, { prog => 'E' })",
		USE_PROVIDER => $provider ? "use $PROVIDER;\n" : '',
		TT_NEW => $provider
			? <<"NEW"
# This provider encodes file paths to the system locale,
# and additionally grants access to declared dependencies
# that are declared in the same headers siteconf reads.
# Namely, the NEEDs and WANTs are followed recursively
# starting at the SOURCE and added to a whitelist that
# bypasses the regular RELATIVE / ABSOLUTE restrictions.
# This whitelist can be disabled with ALLOW_DEPS => 0.
# With CHECK_DEPS => 1, all file access must be declared
# with such a dependency header.
#
# By default, any symbolic prefix is permitted, although
# only the standard `\${a} \${B}/\${b} \${B}/\${c}' are tried
# for constructing a plausible symbolic name.  To define
# an explicit whitelist of symbolic prefixes, specify
# ALLOW_PREFIXES.  To have additional prefixes considered
# for symbolic names, specify PREFIXES.  In both cases
# the list is comprehensive, so it is possible to remove
# a standard prefix by omitting it from the list.
#
# Options are documented in the perldoc of
# $PROVIDER.
#
my \$provider = $PROVIDER->new({
	SOURCE => \$apath,
	DEFINITION => \\%D,
	ENCODING => 'UTF-8',
	INCLUDE_PATH => [ '.', \$D{a} ],
	CHECK_DEPS => 1,
})
	or die status 0, "[TT] ", $PROVIDER->error(), "\\n";
my \$tt = Template->new({
	LOAD_TEMPLATES => [ \$provider ],
})
	or die status 0, "[TT] ", \$Template::ERROR, "\\n";
NEW
			: <<\OLD,
my $tt = Template->new({
	ENCODING => 'UTF-8',
	INCLUDE_PATH => [ '.', $cs->to_fs($D{a}, { prog => 'E' }) ],
})
	or die status 0, "[TT] ", $Template::ERROR, "\n";
OLD
	);
	$text =~ s/@(\w+)@/exists $sub{$1} ? $sub{$1} :
		die _status 0, $cs->tagmsg($prog => $cs->diag(__("%s template: unknown placeholder %q"),
			"$opt->{P}.render", "\@$1\@"))/ge;
	$text;
}

=head1 SEE ALSO

L<RdKw::WwW::SiteConf>, L<RdKw::WwW::SiteConf::Builder>,
L<RdKw::WwW::SiteConf::Configure>.

=cut

1;
