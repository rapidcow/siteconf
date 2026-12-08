package RdKw::WwW::SiteConf::Makefile;

use 5.008;
use strict;
use warnings;

use version;
our $VERSION = '0.03_00';
$VERSION = version->parse( $VERSION );

=head1 NAME

WwW::SiteConf::Makefile - Makefile.in reader

=head1 SYNOPSIS

    use RdKw::WwW::SiteConf::Makefile;

    my $mk = RdKw::WwW::SiteConf::Makefile->new(
        D => \%D, Babs => $builddir, Rabs => $root);
    my $rules = $mk->read_rules;    # reads the file $D{R}

=head1 DESCRIPTION

The format of F<Makefile.in> is in L<RdKw::WwW::SiteConf::Syntax>.
L<RdKw::WwW::SiteConf/plan> reads it with this module.

=head1 METHODS

=over

=item B<new> B<D> =E<gt> \%D, B<Babs> =E<gt> I<dir>, B<Rabs> =E<gt> I<dir>[, B<recipe_target> =E<gt> 1 ]

B<D> is the definitions of F<MY/config.mk>, with C<R>, the file to
read.  B<Babs> and B<Rabs> are the build directory and the project
root, as absolute paths in characters.  When B<recipe_target> is true,
C<${@}> and C<${@:Q}> in a recipe are runs of their own (see
L<RdKw::WwW::SiteConf::Builder/recipe_target>).

=item B<read_rules>

Returns the rules as C<< { KEY => { name, recipe, deps, want, src, line, at, ... } } >>,
a rule for each target.  KEY is the name of the target, or
C<${c}/>I<name> if it is made in the cache.

The first prerequisite of a rule, if it is in C<${a}>, is its source,
with or without C<NEED:>, C<JUST:> or C<JUST-NEED:> in front.
Then C<src> (relative to C<${a}>) takes the place of the source that
would otherwise be implied, C<${a}/${@}>.  If the first prerequisite
is in C<${B}/${b}> or C<${B}/${c}> instead, C<src> is empty (nothing in
C<${a}>), C<impsrc> is its name in that tree (which is C<${E<lt>}>), and it
stays a C<JUST:> prerequisite.
C<src_just> is true if a source in C<${a}> has C<JUST:> or C<JUST-NEED:>
in front; its header is then not read.

=item B<expand> I<text>[, B<where> =E<gt> I<where> ]

Returns I<text> with its expressions replaced, as the value of a
variable assignment is, with the variables of B<D>.  It is undef if
I<text> is one expression whose value is undefined (see
L<RdKw::WwW::SiteConf::Modifiers/":Uvalue, :Dvalue, :-value, :+value">).
An error starts with I<where>, or else with I<text>.
B<new> needs only B<D> for this.

=back

=cut

use Config;
use Cwd qw( abs_path );
use File::Spec ();
use RdKw::WwW::GenGenLib 0.01_00 qw( norm_dep uproot );
use RdKw::WwW::SiteConf::Misc qw(
	$SP $STR
	_status _die _die_undef _to_fs _un_fs _blame _check_file
	_to_build _key _mine );
use RdKw::WwW::SiteConf::Modifiers ();

# I18N
use RdKw::I18N::CodeSets qw( MAX_RUNE );
use RdKw::I18N::CodeSets::Functions qw( diag tagmsg );
# Use the same gettext domain as SiteConf.pm.
use RdKw::L10N::TextDomain ':module' => 'RdKw::WwW::SiteConf::L10N';

# NEED:, WANT: and the others: whether it is in `deps' or `want', and JUST
my %PREFIX = (
	NEED => [ deps => 0 ], WANT => [ want => 0 ],
	JUST => [ deps => 1 ], 'JUST-NEED' => [ deps => 1 ], 'JUST-WANT' => [ want => 1 ],
);

# A word of Makefile.in as it is written: a ${...} may hold spaces
# (in :S/ /_/), and it is all one word.
my $BRACED = qr/\$\{(?:$STR)?(?:[^{}\\]|\\.|\{[^{}]*\})*\}/s;
my $WORD = qr/(?:[^$SP\$]|\$(?!\{)|$BRACED)+/;

# The prerequisites of a rule: up to a `;', which begins its recipe,
# as in `a: b ; cp b a' -- but not one in a ${...} (:S/;/,/), nor $;
my $PREREQ = qr/(?:[^;\$]|$BRACED|\$[^{]|\$\z)*/;
# The targets of a rule: up to its first `:', but not one in a ${...}
# (${"File::Spec"}, ${x:Q}), nor that of MAKE: or BIND: at the start
# of a word
my $TARGETS = qr/(?:(?:\A|(?<=[$SP]))(?:MAKE|BIND):|[^:\$]|$BRACED|\$[^{]|\$\z)*/;

# A variable that Makefile.in can define: letters, digits and `_', in
# parts joined by `.' or `/', which are the same (`my.var' is `my/var')
my $VAR = qr/\w+(?:[.\/]\w+)*/;

# What BIND: can never change, though it is configured
my %BUILTIN = map { $_ => 1 } qw( A a B b c F R e );

# The words of `s' as written (see $WORD).  Whatever is not one (an
# unfinished ${, for example) is the last, so _subst can report the error.
sub _raw_words
{
	my ($s) = @_;
	my @word;
	push @word, $1 while $s =~ /\G[$SP]*($WORD)/gco;
	$s =~ /\G[$SP]*/gco;
	my $rest = substr($s, pos($s) || 0);
	push @word, $rest if length $rest;
	@word;
}

# The words of `s', split as split ' ' would, at $SP alone.  (It is
# matched, not split: split /[$SP]+/ splits an upgraded string at a Unicode
# space, in perl 5.34 and 5.44 at least, though the class alone never
# matches one -- as if it were /\s+/.)
sub _words
{
	my ($s) = @_;
	$s =~ /([^$SP]+)/go;
}

sub new
{
	my ($class, %arg) = @_;
	bless +{ map { $_ => $arg{$_} } qw( D Babs Rabs recipe_target ) }, $class;
}

sub expand
{
	my ($self, $text, %opt) = @_;
	local $self->{noquote} = __("an expression");
	$self->_subst($text, undef, defined $opt{where} ? $opt{where} : $text);
}

sub read_rules
{
	my ($self) = @_;
	# Assignments affect subsequent lines in this rulebook only.
	local $self->{D} = $self->{D};
	local $self->{assigned} = {};
	# What config.mk defines, which BIND: cannot change
	local $self->{configured} = { map { $_ => 1 } keys %{ $self->{D} } };
	# Accumulate declarations from each input file: the rules, the files that are
	# open (for an INCLUDE that comes back to one), the targets of the
	# rule above (`node', which a recipe line is for), the stanza that
	# is theirs (each rule line begins one), and what AUGMENT added to.
	local $self->{reading} = { rule => {}, open => {}, node => [],
		stanza => 0, stanzas => 0, augmented => [] };
	my $st = $self->{reading};
	$self->_read_rule_file(File::Spec->canonpath($self->{D}{R}));
	foreach my $entry (@{ $st->{augmented} }) {
		my ($rule, $where) = @$entry;
		$rule->{at} or _die(__(
			"%s: AUGMENT target %q has no rule"), $where, $rule->{name});
	}
	my $rules = $st->{rule};
	foreach my $rule (values %$rules) {
		my $src = _impsrc($rule);
		# The recipe is a list of logical lines, each a list of runs (see
		# _subst).  Text is in make's syntax: $$ is the shell's `$', and a
		# `$' from a variable is make's.  What a :Q made is the shell's, and
		# the backend quotes it by bytes.  _subst records whether the
		# backend supplies an output path for ${@}.
		local $self->{rule_now} = $rule;
		my $open;
		foreach (@{ $rule->{raw} }) {
			my ($line, $where, $D) = @$_;
			# Make drops the tab in front of a recipe line, and in
			# front of a continuation line too.
			$line =~ s/\A\t//;
			$line =~ s/\r?\n\z//;
			# An odd number of backslashes at the end continues the
			# line.  Cut the fold off before expansion, so that what a
			# variable expands to is never part of it.
			my $fold;
			$fold = "$1\\\n" if $line =~ /(?<!\\)(?:\\\\)*\\\z/
				and $line =~ s/([ \t]*)\\\z//;
			my $runs = $open || [];
			# The variables are as they were when the line was read.
			local $self->{D} = $D;
			$self->_subst($line, $rule->{name}, $where, $src, $runs);
			if (defined $fold) {
				push @$runs, [ fold => $fold, $where ];
				$open = $runs;
			} else {
				push @{ $rule->{recipe} }, $runs;
				undef $open;
			}
		}
		# A fold on the last line continues nothing.
		push @{ $rule->{recipe} }, $open if $open;
		delete $rule->{raw};
	}
	$rules;
}

# Append $Config{_exe} when the platform requires one and it is absent,
# matching perlvar's recipe for $^X.
sub _perl_path
{
	my ($bin) = @_;
	if ($^O ne 'VMS') {
		my $exe = $Config{_exe};
		$bin .= $exe if defined $exe && length $exe && $bin !~ /\Q$exe\E\z/i;
	}
	_un_fs($bin);
}

# Makefile.in with the `${...}'s (and `$x's) in `line' replaced.  The
# modifiers (see L<RdKw::WwW::SiteConf::Modifiers>) come after the name.
# `node' is the name of the target (relative to its tree), and `src'
# that of its source (relative to `a'); the latter is only known
# once all prerequisites have been read, so prerequisites cannot reference it.
# With `runs' supplied for a recipe, append substitution segments to
# that array and return nothing.  Each segment has one of these forms:
#   [ text => $text, $where ]    in make's syntax
#   [ word => $value, $where ]   a value for the shell, to be quoted
#                                after it is encoded as bytes
#   [ target => $name, $where, $quoted ]
#                                ${@} (or ${@:Q}, $quoted), if the
#                                backend supplies it (see
#                                L<RdKw::WwW::SiteConf::Builder/recipe_target>)
# A :Q is only a mark: it must be the last modifier, in a recipe, and
# the backend quotes the word (see
# L<RdKw::WwW::SiteConf::Builder/recipe_to_make>).
# Elsewhere it is an
# error, which identifies the location (`noquote' is that, as in `a prerequisite').
# Without `runs' we return the line.
sub _subst
{
	my ($self, $line, $node, $where, $src, $runs) = @_;
	my $D = $self->{D};
	my $out = '';
	my $put = sub {
		my ($kind, $s) = @_;
		# (a word that is empty is still one: it is quoted to '')
		return unless length $s or $kind eq 'word';
		if (!$runs) { $out .= $s; }
		elsif ($kind eq 'text' && @$runs && $runs->[-1][0] eq 'text'
			&& $runs->[-1][2] eq $where) { $runs->[-1][1] .= $s; }
		else { push @$runs, [ $kind, $s, $where ]; }
	};
	my $pos = 0;
	while ((my $i = index($line, '$', $pos)) >= 0) {
		$put->('text', substr($line, $pos, $i - $pos));
		my $end = eval { RdKw::WwW::SiteConf::Modifiers::_expr_end($line, $i) };
		defined $end or do {
			# a `$' at the very end, or before a newline, is a `$'
			if ($@) {   # the message from Modifiers
				(my $why = $@) =~ s/^/$where: /gm;
				die tagmsg(E => $why);
			}
			$put->('text', '$');
			$pos = $i + 1;
			next;
		};
		if (substr($line, $i + 1, 1) eq "\n") {
			$put->('text', '$');
			$pos = $i + 1;
			next;
		}
		my $body = substr($line, $i + 1, $end - $i - 1);
		my ($x, $mods, $lit) = ($body, undef, undef);
		if ($body =~ s!\A\{(.*)\}\z!$1!s) {
			if ($body =~ /\A"/) {
				# a string literal, and maybe modifiers after it
				my $rest;
				($lit, $rest) = eval { RdKw::WwW::GenGenLib::scan_string($body, prog => undef) };
				defined $lit or do {
					(my $why = $@) =~ s/^/$where: /gm;
					die tagmsg(E => $why);
				};
				$rest =~ /\A(?::(.*))?\z/s or _die(__(
					# HEY!  the second %s is a string literal, as ${"..."}
					"%s: junk after the string in %s"), $where, "\${$body}");
				$mods = $1;
				$x = '';
			} else {
				($x, $mods) = ($body =~ /\A([^:]*)(?::(.*))?\z/s);
			}
		}
		# `${A}/x' with an A of `.' would leave `./x' behind, so
		# it takes its slash with it.
		my $slash = substr($line, $end, 1) eq '/' ? '/' : '';
		$pos = $end + length $slash;
		my $val;
		if (defined $lit) {
			$val = $lit;
		} elsif ($x eq '$') {
			# Recipe text is in make's syntax, where the shell's `$'
			# is still $$.
			$val = $runs && !defined $mods ? '$$' : '$';
		} elsif ($x =~ /\A[Uu]\+/) {
			# a character, as in a header (see B<_expand> in F<SiteConf.pm>)
			$x =~ /\A[Uu]\+([0-9A-Fa-f]{1,8})\z/
				and hex($1) <= MAX_RUNE()
				or _die("%s: %s",
					$where, diag(__('bad rune: %s'), "\${$x}"));
			$val = chr hex $1;
		} elsif ($x eq '.UNDEF') {
			$val = undef;
		} elsif ($x eq '@' or $x eq '.TARGET') {
			defined $node or _die($self->{early} ? __(
				# HEY!  the second %s is a variable, as ${@} or ${<}: a BIND:
				# uses it before its value is known
				"%s: too early for %s") : __(
				# HEY!  the second %s is a variable, as ${@} (or ${.TARGET}),
				# in this message and in those that follow it
				"%s: %s outside of a recipe"),
				$where, "\${$x}");
			$val = $node;
			# In a recipe, the backend may specify the file to write itself
			# (see L<RdKw::WwW::SiteConf::Builder/recipe_target>):
			# ${@} and ${@:Q} are a run of their own, for it to substitute.
			# With any other modifier, it is the target's own name, which
			# has different semantics.
			if ($runs && $self->{recipe_target}
				&& (!defined $mods || $mods eq 'Q')) {
				push @$runs, [ target => $node, $where, defined $mods ? 1 : 0 ];
				$self->{rule_now}{recipe_target} = $node if $self->{rule_now};
				$put->('text', $slash);
				next;
			}
		} elsif ($x eq '<' or $x eq '.IMPSRC') {
			defined $src or _die($self->{early} ? __(
				"%s: too early for %s") : __(
				"%s: misplaced %s (not in a recipe)"),
				$where, "\${$x}");
			length $src or _die(__(
				"%s: undefined %s"
				. ' (explicitly suppressed by ${a})'),
				$where, "\${$x}");
			$val = $src;
		} elsif ($x eq '^X' or $x eq "\030" or $x eq '.PERL') {
			$val = _perl_path($^X);
		} elsif ($x eq '.PERLPATH') {
			$val = _perl_path($Config{perlpath});
		} elsif ($x eq '.SHELL') {
			$val = _un_fs($Config{sh});
		} else {
			# ${bin.python} is bin/python, as in a header (see
			# L<RdKw::WwW::GenGenLib/subs_deps>).  It may be undefined
			# only if a modifier such as :U says what it is then.
			(my $key = $x) =~ tr|.|/|;
			defined $D->{$key} or defined $mods && $mods =~ /\A[UD+\-A?]/
				or _die_undef(__("%s: undefined variable: %s"),
				$where, "\${$x}");
			$val = $D->{$key};
		}
		my $word;
		if (defined $mods) {
			eval {
				$val = RdKw::WwW::SiteConf::Modifiers::_apply($val, $mods,
					quote => sub {
						my ($v, $last) = @_;
						$runs or die _status 0, diag(__(
							# HEY!  the second %s is where, as `a prerequisite'
							":Q (shell quote) is not valid in %s"),
							defined $self->{noquote} ? $self->{noquote} : __("a name")) . "\n";
						$last or die _status 0, __(":Q (shell quote) must be the last modifier") . "\n";
						# the backend's, by bytes
						return $word = $v;
					},
					expand => sub {
						local $self->{noquote} = __("a nested expansion");
						$self->_subst($_[0], $node, $where, $src);
					},
					name => "\${$x}",
				);
				1;
			} or do {
				my $e = $@;
				$e =~ /\AE: / and die $e;
				die ref $e && $e->isa('RdKw::WwW::SiteConf::Undefined')
					? $e->at($where) : "E: $where: $e";
			};
		}
		unless (defined $val) {
			# Only an expression that is all of the line stays
			# undefined; anything joined to it makes it empty.
			return undef if !$runs && $i == 0 && $end == length $line;
			$val = '';
		}
		if ($val eq '.' && length $slash) {
			# `./' is no use to anyone
			($val, $slash) = ('', '');
			undef $word;
		}
		$put->(defined $word ? 'word' : 'text', $val);
		$put->('text', $slash);
	}
	$put->('text', substr($line, $pos));
	$out;
}

# A prerequisite (or a source), as it is written in Makefile.in, expanded.
# It is one name: words are told apart where they are written (see
# _raw_words), never by what a variable holds, so `evil path' in ${x} is
# one file, and a name that is empty is not a file at all.
sub _subst_name
{
	my ($self, $word, $node, $where) = @_;
	local $self->{noquote} = __("a prerequisite");
	my $name = $self->_subst($word, $node, $where);
	defined $name && length $name or _die(__(
		# HEY!  The first %s is where, the second what is in Makefile.in
		"%s: %q expands to nothing"), $where, $word);
	$name;
}

# A target as written in Makefile.in: `name' (in b), `${b}/name' or
# `${c}/name', or those with ${B}/ in front.  Returns its key (see
# _key) and its name; the name is what ${@} is.
sub _read_target
{
	my ($self, $spec, $where) = @_;
	my $tree = 'b';
	my $norm = norm_dep($spec, pass_thru => 1);
	my $rest;
	TREE: foreach my $t (qw( b c )) {
		foreach my $base ("\${B}/\${$t}", "\${$t}") {
			defined($rest = uproot($base, $norm)) or next;
			$tree = $t;
			$rest =~ s!\A/+!!;
			last TREE;
		}
	}
	# $rest is the spec as written, unless it begins with a tree.
	defined $rest or $rest = $spec;
	# Characters, as ${U+...}, ${"..."}, ${$} and $$ (in one pass, so
	# that their expanded values are not parsed again), and what Makefile.in
	# assigned or a BIND: bound (not what is configured: ${a} is not for a
	# name in ${b}).
	# Any other ${...} or $ is a tree we do not know.
	my $assigned = $self->{assigned} || {};
	my $bound = $self->{bound} || {};
	my $ours = sub { (my $k = $_[0]) =~ tr|.|/|; $assigned->{$k} || $bound->{$k} };
	my $unknown;
	$rest =~ s/(\$\{(?:[Uu]\+[^}]*|$STR)\})|(\$\{\$\}|\$\$)|\$\{($VAR)\}|\$/
		defined $1 ? $self->_subst($1, undef, $where)
		: defined $2 ? '$'
		: defined $3 && $ours->($3) ? $self->_subst("\${$3}", undef, $where)
		: do { $unknown = 1; $& }
	/ge;
	$unknown and _die(__(
		'%s: %q: target is not preceded by'
		. ' a legal prefix (${b} or ${c})'),
		$where, $rest);
	_check_file($rest, $where);
	($self->_key($tree, $rest), $rest);
}

# Whether this (raw) prerequisite specifies where in ${a} the target
# comes from: it is ${a}, or begins with ${a}/ (any number of slashes).
# The caller excludes a word that begins with ${A}/.  Returns what
# follows, which is empty if that is nowhere in particular; or undef
# if it is not in ${a}.  (A `$' that is no variable, as in `$@', is
# passed through; `$$' and `$x' may come back as `${$}' and `${x}',
# which are the same to _subst.)
sub _source_of
{
	my ($dep) = @_;
	defined(my $rest = uproot('${a}', norm_dep($dep, pass_thru => 1)))
		or return;
	$rest =~ s!\A/+!!;
	$rest;
}

# Whether this (raw) prerequisite is a file we make that is the source:
# it begins with ${B}/${b}/ or ${B}/${c}/, and something follows.
# Returns what follows; or undef if it is not.  ${B}/MY/ and the like
# are no source.
sub _made_source_of
{
	my ($dep) = @_;
	my $norm = norm_dep($dep, pass_thru => 1);
	foreach my $base ('${B}/${b}', '${B}/${c}') {
		defined(my $rest = uproot($base, $norm)) or next;
		$rest =~ s!\A/+!!;
		return length $rest ? $rest : undef;
	}
	undef;
}

# `name = value' in Makefile.in: its lines after the first, which begin
# with a tab (and are the rest of the value, one line each), and a
# comment line or a blank one in between, are read here.  The value is
# the text on the first line after a `#' (that follows a blank) and the
# blanks around it are cut off, then the lines, each as it is but for
# the tab in front and the blanks behind it, joined by a line break.
# It is expanded now, so a variable of it is what it is now.  It cannot
# be quoted (that is for the shell of a recipe), and what is defined
# already cannot be again.  A value that is one expression, undefined
# (as ${x:Dy} of an undefined x is), leaves the variable undefined.
# The lines are `get'; `pending' (and its number) is where one read too
# far is put back, `lineno' the number of the one last read.
sub _assign
{
	my ($self, $name, $first, $get, $pending, $pending_no, $lineno, $where) = @_;
	(my $key = $name) =~ tr|.|/|;
	exists $self->{D}{$key} and _die(__(
		# HEY!  the second %s is a variable, as ${name}
		"%s: %s is already defined"), $where, "\${$name}");
	foreach my $other ($self->_relatives($key)) {
		_die(__(
			# HEY!  both %s are variables, as ${bin} and ${bin.perl}:
			# one is a part of the name of the other
			"%s: %s cannot be defined while %s is defined"),
			$where, "\${$name}", _var($other));
	}
	$first =~ s/\r?\n\z//;
	$first =~ s/(?:\A|[$SP])#.*//s;
	$first =~ s/\A[$SP]+|[$SP]+\z//g;
	my @part = length $first ? ($first) : ();
	while (defined(my $next = $get->())) {
		if ($next =~ /\A\t(.*)\z/s) {
			(my $t = $1) =~ s/[$SP]+\z//;
			push @part, $t;
			next;
		}
		next if $next =~ /\A[$SP]*#(?:[$SP]|\z)/o or $next =~ /\A[$SP]*\z/o;
		# (the line we are on, that we got last, is its number)
		($$pending, $$pending_no) = ($next, $$lineno);
		last;
	}
	local $self->{noquote} = __("a variable assignment");
	my $val = $self->_subst(join("\n", @part), undef, $where);
	$self->{D} = { %{ $self->{D} }, $key => $val };
	$self->{assigned}{$key} = 1;
}

# The defined variables whose names `key' is a part of, or that are a
# part of `key', in the order of their names: `bin' and `bin/perl'
# are each other's.
sub _relatives
{
	my ($self, $key) = @_;
	my $D = $self->{D};
	my @r = grep {
		$_ ne $key && defined $D->{$_}
			&& (index("$_/", "$key/") == 0 || index("$key/", "$_/") == 0)
	} keys %$D;
	sort @r;
}

# A variable as Makefile.in writes it: `${bin.perl}' for `bin/perl'
sub _var
{
	(my $name = $_[0]) =~ tr|/|.|;
	"\${$name}";
}

# The paths of an INCLUDE or AUGMENT line: from the project root, as
# in a header, so that we can open them from here.
sub _include_paths
{
	my ($self, $args, $where) = @_;
	local $self->{D} = { %{ $self->{D} }, A => '.' };
	local $self->{noquote} = __("an include path");
	map {
		my $path = $self->_subst($_, undef, $where);
		defined $path && length $path && $path !~ /\0/ or _die(__(
			"%s: bad include path %q"), $where, $_);
		File::Spec->rel2abs($path, $self->{Rabs});
	} _raw_words($args);
}

sub _augment_error
{
	_die(__(
		"%s: AUGMENT may only amend dependencies"), $_[0]);
}

# One file of rules, `file'; `at' is where the INCLUDE (or AUGMENT)
# that names it is, and `augment' is true for an AUGMENT.
sub _read_rule_file
{
	my ($self, $file, $at, $augment) = @_;
	my $st = $self->{reading};
	local $_;
	my $path = _to_fs($file);
	open my $fh, '<:encoding(UTF-8)', $path or die tagmsg(E => defined $at
		? diag(__("%s: cannot open file %q: %m"), $at, $file)
		: diag(__("cannot open file %q: %m"), $file));
	# (a file is the same file whatever path names it)
	my $key = abs_path($path);
	defined $key or $key = $path;
	$st->{open}{$key} and _die(__(
		"%s: include cycle through %q"), $at, $file);
	local $st->{open}{$key} = 1;

	# A line of the file; one that was read too far is given back
	my ($lineno, $pending, $pending_no) = (0);
	my $get = sub {
		if (defined $pending) {
			$lineno = $pending_no;
			my $l = $pending;
			undef $pending;
			return $l;
		}
		my $l = <$fh>;
		$lineno++ if defined $l;
		$l;
	};

	while (defined($_ = $get->())) {
		next if /\A[$SP]*#(?:[$SP]|\z)/o or /\A[$SP]*\z/o;
		my $line = $lineno;
		my $where = _blame($file, $line);
		# Assignments retain the blanks before a continuation; rule
		# headers need a separator between their words.
		unless (/^\t/) {
			my $assignment = /\A$VAR[ \t]*=/o;
			while (/(?<!\\)(?:\\\\)*\\\r?\n\z/) {
				if ($assignment) {
					s/\\\r?\n\z//;
				} else {
					s/[ \t]*\\\r?\n\z/ /;
				}
				my $next = $get->();
				# a comment line does not end the header (nor is it in it)
				$next = $get->() while defined $next and
					$next =~ /\A[$SP]*#(?:[$SP]|\z)/o;
				defined $next or _die(__(
					"%s: unfinished line continuation"), $where);
				$next =~ s/^[ \t]+//;
				$_ .= $next;
			}
		}
		if (/^\t/) {
			$augment and _augment_error($where);
			@{ $st->{node} } or _die(__(
				# HEY!  %s is where a recipe line is.  A recipe line begins
				# with a tab, and this one has no rule above it.
				"%s: unexpected tabulation"), $where);
			$self->_recipe_line($_, $where);
			next;
		}
		if (/\A($VAR)[ \t]*=(.*)\z/so) {
			$augment and _augment_error($where);
			$st->{node} = [];
			$self->_assign($1, $2, $get, \$pending, \$pending_no, \$lineno, $where);
			next;
		}
		if (/\A[ ]*(INCLUDE|AUGMENT)(?:[$SP]+|\z)(.*)\z/so) {
			my ($directive, $args) = ($1, $2);
			$augment and _augment_error($where);
			$args =~ s/(?:\A|[$SP])#.*//so;
			my @paths = $self->_include_paths($args, $where);
			@paths or _die(__(
				# HEY!  the second %s is the keyword: INCLUDE or AUGMENT
				"%s: %s takes at least one file"), $where, $directive);
			$self->_read_rule_file($_, $where, $directive eq 'AUGMENT') foreach @paths;
			# (a recipe line here is not for the last rule of that file)
			$st->{node} = [];
			next;
		}
		if (/\A$TARGETS:/o) {
			$self->_rule_line($_, $where, $line, $augment);
			next;
		}
		$augment and _augment_error($where);
		(my $text = $_) =~ s/\r?\n\z//;
		_die(__("%s: invalid line: %q"), $where, $text);
	}
	close $fh or die tagmsg(E => diag(__("cannot read file %q: %m"), $file));
}

# A line of the recipe of the rule above (or of the rule on this line)
sub _recipe_line
{
	my ($self, $text, $where) = @_;
	my $st = $self->{reading};
	foreach my $node (@{ $st->{node} }) {
		my $rule = $st->{rule}{$node->[0]};
		if (defined $rule->{stanza} && $rule->{stanza} != $st->{stanza}) {
			_die(__(
				"%s: more than one recipe for %q"),
				$where, $node->[0]);
		}
		$rule->{stanza} = $st->{stanza};
		# Do not substitute yet: ${<} may appear further down.  The
		# variables are those of the rule line, with its BIND:s for
		# this target.
		push @{ $rule->{raw} }, [ $text, $where, $rule->{line_D} || $self->{D} ];
	}
}

# What ${<} is in the recipe of `rule': the file we make that is its
# source, its source in ${a} (empty for none), or else ${a}/${@}.
sub _impsrc
{
	my ($rule) = @_;
	defined $rule->{impsrc} ? $rule->{impsrc}
		: defined $rule->{src} ? $rule->{src} : $rule->{name};
}

# BIND:name or BIND:name=value, with `spec' what follows BIND:.  The
# value is expanded now, with `node' as ${@} and `src' as ${<} (undef
# where they are not known yet), and the variable has it for the rest of
# the rule.  Without `=', or with a value that is one undefined
# expression, the variable is undefined.  What is configured cannot be
# bound.  A variable that is defined, other than by an earlier BIND: of
# this rule, and the variables a part of whose name it is (or that are
# a part of its name), must be undefined first, each by itself.
sub _bind
{
	my ($self, $spec, $node, $where, $src) = @_;
	my ($name, $eq, $text) = ($spec =~ /\A([^=]*)(?:(=)(.*))?\z/s);
	$name =~ /\A$VAR\z/o or _die(__(
		# HEY!  %q is a BIND: as it is written; leave BIND:, name and
		# value alone, and `my.var' is an example of a name
		"%s: %q should be BIND:name or BIND:name=value, with a name such as %s"),
		$where, "BIND:$spec", 'my.var');
	(my $key = $name) =~ tr|.|/|;
	$BUILTIN{$key} and _die(__(
		# HEY!  %s is a variable, as ${b}
		"%s: %s is built in, and BIND: cannot change it"), $where, "\${$name}");
	$self->{configured}{$key} and _die(__(
		"%s: %s is configured, and BIND: cannot change it"), $where, "\${$name}");
	my $val;
	if (defined $eq) {
		local $self->{noquote} = __("a BIND:");
		$val = $self->_subst($text, $node, $where, $src);
	}
	my $D = $self->{D};
	my $undo = sub { (my $n = $_[0]) =~ tr|/|.|; "BIND:$n" };
	if (defined $val) {
		defined $D->{$key} && !$self->{bound}{$key} and _die(__(
			# HEY!  the second %s is a variable, as ${x}, and the
			# third how to undefine it, as BIND:x
			"%s: %s is already defined; undefine it with %s first"),
			$where, "\${$name}", $undo->($key));
		foreach my $other ($self->_relatives($key)) {
			_die(__(
				# HEY!  the second and third %s are variables, as
				# ${bin} and ${bin.perl}, and the fourth how to undefine
				# the third, as BIND:bin.perl
				"%s: %s cannot be defined while %s is defined;"
				. " undefine it with %s first"),
				$where, "\${$name}", _var($other), $undo->($other));
		}
	} else {
		foreach my $other (grep { index($_, "$key/") == 0 } $self->_relatives($key)) {
			_die(__(
				"%s: %s cannot be undefined while %s is defined;"
				. " undefine it with %s first"),
				$where, "\${$name}", _var($other), $undo->($other));
		}
	}
	$self->{D} = { %$D, $key => $val };
	$self->{bound}{$key} = 1;
}

# `targets: prerequisites', maybe with `; recipe' after it.  In a file
# that AUGMENT reads, only the prerequisites are added (no recipe, nor
# source), and the line begins no stanza.  A target may have MAKE: in
# front, which changes nothing.  A BIND: among the targets is for the
# targets after it and for the rest of the rule; one among the
# prerequisites is evaluated for each target, and is for the
# prerequisites after it and the recipe.
sub _rule_line
{
	my ($self, $text, $where, $line, $augment) = @_;
	my $st = $self->{reading};
	my ($tlist, $dep) = ($text =~ /\A($TARGETS):(.*)\z/so);
	# After a `;' is the first line of the recipe, and a tab
	# line after this one is the next
	my $cmd;
	$dep =~ /\A($PREREQ);[ \t]*(.*)\z/so
		and ($dep, $cmd) = ($1, "\t$2");
	$augment && defined $cmd and _augment_error($where);
	# What BIND: binds is for this rule alone.
	local $self->{D} = $self->{D};
	local $self->{bound} = {};
	my @targets;
	{
		# ${@} and ${<} are not known among the targets.
		local $self->{early} = 1;
		foreach my $word (_raw_words($tlist)) {
			if ($word =~ s/\ABIND://) {
				$self->_bind($word, undef, $where);
				next;
			}
			$word =~ s/\AMAKE://;
			length $word or _die(__("%s: %q something?"), $where, 'MAKE:');
			push @targets, [ $self->_read_target($word, $where) ];
		}
	}
	@targets or _die(__("%s: null target list"), $where);
	unless ($augment) {
		$st->{node} = \@targets;
		$st->{stanza} = ++$st->{stanzas};
	}
	my @words = _raw_words($dep);
	# The first word that is no BIND: may be the source.
	my ($first_at) = grep { $words[$_] !~ /\ABIND:/ } 0 .. $#words;
	my ($D, $bound) = ($self->{D}, $self->{bound});
	foreach my $node (@targets) {
		my ($key, $name) = @$node;
		my $rule = ($st->{rule}{$key} ||= { recipe => [], raw => [], deps => [],
			want => [], name => $name });
		if ($augment) {
			push @{ $st->{augmented} }, [ $rule, $where ];
		} else {
			$rule->{at} ||= $where;
			$rule->{line} ||= $line;
		}
		# Each target binds for itself, from what the targets bound.
		local $self->{D} = $D;
		local $self->{bound} = { %$bound };
		my $decide = !$augment && !$rule->{decided} && defined $first_at;
		$rule->{decided} = 1 if $decide;
		# ${<} is known once the source is: on an earlier line, or
		# after the word that may be it.
		my $src = $rule->{decided} && !$decide ? _impsrc($rule) : undef;
		foreach my $i (0 .. $#words) {
			my $word = $words[$i];
			if ($word =~ s/\ABIND://) {
				local $self->{early} = 1;
				$self->_bind($word, $name, $where, $src);
				next;
			}
			if ($decide && $i == $first_at) {
				$word = $self->_source_word($rule, $word, $name, $where);
				$src = _impsrc($rule);
				defined $word or next;
			}
			$self->_prerequisite($rule, $word, $name, $where);
		}
		$rule->{line_D} = $self->{D} unless $augment;
	}
	$self->_recipe_line($cmd, $where) if defined $cmd;
}

# The first prerequisite of `rule' (that is no BIND:), `word', as it is
# written: if it is the source, record it.  Returns what is left of it
# as a prerequisite: itself, a JUST: of a file we make, or undef for a
# source in ${a}.
sub _source_word
{
	my ($self, $rule, $word, $name, $where) = @_;
	# NEED:, JUST: and JUST-NEED: are hard dependencies, as a source
	# is, so the first word is still the source with one of them in
	# front.  WANT: and JUST-WANT: make it no source: a source cannot be
	# optional.
	my ($bare, $pre) = ($word, '');
	$bare =~ s/\A(NEED|JUST(?:-NEED)?):// and $pre = $1;
	# ${A}/ in front makes it an ordinary prerequisite.  So
	# ${A}/${a}/x.md adds x.md, and ${a}/${@} is still implied.
	return $word if $bare =~ m{\A\$(?:\{A\}|A)/};
	if (defined(my $from = _source_of($bare))) {
		# ${a} alone indicates that there is no source (and ${<} is not known)
		my $name_of = length $from
			? $self->_subst_name($from, $name, $where) : '';
		length $from and _check_file($name_of, $where);
		$rule->{src} = $name_of;
		$rule->{source_at} = $where;
		# Its header is read, unless it is a JUST:.
		$rule->{src_just} = 1 if $pre =~ /\AJUST/;
		return undef;
	}
	if (defined(my $from = _made_source_of($bare))) {
		# A file we make: ${<} is its name in its tree.  There is no
		# source in ${a}, and its header is not read, as for any JUST:
		# of a file we make.
		my $name_of = $self->_subst_name($from, $name, $where);
		_check_file($name_of, $where);
		$rule->{src} = '';
		$rule->{impsrc} = $name_of;
		$rule->{source_at} = $where;
		return "JUST:$bare";
	}
	$word;
}

# A prerequisite of `rule', `word', as it is written.  NEED:x (or just
# x) is a prerequisite, and WANT:x marks an optional prerequisite.
# Parse the prefix before expansion and apply it to each expanded word.
# Other prefixes are invalid.
sub _prerequisite
{
	my ($self, $rule, $word, $name, $where) = @_;
	my ($kind, $just) = ('deps', 0);
	if ($word =~ s/\A([^$SP\$\/:]*)://o) {
		my $pre = $1;
		my $how = $PREFIX{$pre}
			or _die(__(
				"%s: %q: a prerequisite must start with NEED:, WANT:,"
				. " JUST: (or JUST-NEED:) or JUST-WANT:, not %q"),
				$where, "$pre:$word", "$pre:");
		($kind, $just) = @$how;
		# HEY!  %q is `NEED:' or `WANT:', literally.
		length $word or _die(__("%s: %q something?"),
			$where, "$pre:");
	}
	# A prerequisite is a path from the project root, as in a
	# header, where ${A} is `.'.  The graph keeps it as the
	# build dir sees it.
	my $dep = do {
		local $self->{D} = { %{ $self->{D} }, A => '.' };
		$self->_subst_name($word, $name, $where);
	};
	my $built = $self->_to_build($dep);
	push @{ $rule->{$kind} }, $built;
	$rule->{dependency_at}{$kind}{$built} ||= $where;
	# It is JUST only if every word that lists it is JUST.
	$rule->{ $just ? 'j' : 'nj' }{$built} = 1;
	# Note also where it first appears without JUST, if it
	# does: a file we make cannot, see B<_made> in F<SiteConf.pm>.
	$rule->{plain_at}{$kind}{$built} ||= $where unless $just;
	# A file of ${B}/MY that we write cannot either,
	# see B<_mine_dep> in F<SiteConf.pm>.  It is matched by its
	# normalized spelling, as in a header.
	$rule->{mine_at}{$kind}{$built} ||= [ $word, $where ]
		if !$just && _mine(norm_dep($word, pass_thru => 1));
}

1;
