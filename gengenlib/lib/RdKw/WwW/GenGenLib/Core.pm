package RdKw::WwW::GenGenLib::Core;

use 5.008;
use strict;
use warnings;

use version;
our $VERSION = '0.01_00';
$VERSION = version->parse( $VERSION );

=head1 NAME

WwW::GenGenLib::Core - make-like variable files, options, and file writes

=head1 DESCRIPTION

L<RdKw::WwW::GenGenLib> exports and documents these functions.

=over

=item B<read_make>

See L<RdKw::WwW::GenGenLib/read_make>.

=item B<write_make>

See L<RdKw::WwW::GenGenLib/write_make>.

=item B<fancify_vars>

See L<RdKw::WwW::GenGenLib/fancify_vars>.

=item B<dullify_vars>

See L<RdKw::WwW::GenGenLib/dullify_vars>.

=item B<escape_vars>

See L<RdKw::WwW::GenGenLib/escape_vars>.

=item B<escape_var>

See L<RdKw::WwW::GenGenLib/escape_var>.

=item B<unescape_vars>

See L<RdKw::WwW::GenGenLib/unescape_vars>.

=item B<unescape_var>

See L<RdKw::WwW::GenGenLib/unescape_var>.

=item B<scan_string>

See L<RdKw::WwW::GenGenLib/scan_string>.

=item B<write_file>

See L<RdKw::WwW::GenGenLib/write_file>.

=item B<load_vars>

See L<RdKw::WwW::GenGenLib/load_vars>.

=item B<load_opts>

See L<RdKw::WwW::GenGenLib/load_opts>.

=item B<load_mdir>

See L<RdKw::WwW::GenGenLib/load_mdir>.

=item B<split_opts>

See L<RdKw::WwW::GenGenLib/split_opts>.

=item B<parse_opts>

See L<RdKw::WwW::GenGenLib/parse_opts>.

=item B<save_mdir>

See L<RdKw::WwW::GenGenLib/save_mdir>.

=back

=cut

use IO::Handle ();
use File::Basename qw( basename dirname );
use File::Compare ();
use File::Path ();
use File::Spec;
use File::Temp ();
use RdKw::WwW::GenGenLib::Misc qw( _status _getkwds _getprog _decode_string );

# I18N
use RdKw::I18N::CodeSets qw( MAX_RUNE );
use RdKw::I18N::CodeSets::Functions qw( diag tagmsg to_env to_fs un_env );
# Use the same gettext domain as GenGenLib.pm.
use RdKw::L10N::TextDomain ':module' => 'RdKw::WwW::SiteConf::L10N';

# Whether File::Temp::tempfile takes PERMS (see write_file)
use constant HAS_PERMS => eval { File::Temp->VERSION('0.2310'); 1; };

# POSIX white space since [[:space:]] is too broad.
# (This is the same character set used in SiteConf.pm)
my $SP = '\t\n\cK\f\r ';

# A name is letters, digits, and `_', in parts.  In memory the parts are
# joined by `/', and in a make file by `.'.  A name never begins with a
# dot, so names such as .TARGET and .UNDEF stay ours.
my $NAME = qr/\A\w+(?:\/\w+)*\z/;
my $MAKE_NAME = qr/\A\w+(?:\.\w+)*\z/;

# Order names part by part: a shorter part first, then by characters,
# and a name before the names under it.
sub _cmp_names
{
	my @a = split /\//, $_[0], -1;
	my @b = split /\//, $_[1], -1;
	while (@a && @b) {
		my ($x, $y) = (shift @a, shift @b);
		my $c = length($x) <=> length($y) || $x cmp $y;
		return $c if $c;
	}
	@a <=> @b;
}

sub read_make
{
	local ($_, $.);
	my ($file, %opt) = @_;
	my $prog = _getprog(\%opt, 'read_make');
	my $missing_ok = $opt{forgive_missing};
	my $kwds = { prog => $prog };

	open (my $fh, '<', to_fs($file, $kwds)) or
		$!{ENOENT} && $missing_ok ? return :
		die tagmsg($prog => diag(__(
			"cannot open file %q: %m"), $file));
	binmode $fh, ':encoding(UTF-8)';

	my %O;
	while (<$fh>) {
		next if /^\s*#/ or /^\s*$/;
		my ($k, $v) = split /=/, $_, 2;
		defined $v or die _status 0, tagmsg($prog => diag(__(
			"%#q line %d: missing `='"), $file, $.));
		$k =~ s/^[$SP]+|[$SP]+$//g;
		$v =~ s/^[$SP]+|[$SP]+$//g;
		$k = '' if $k eq '.';
		$k eq '' or $k =~ $MAKE_NAME or die _status 0,
			tagmsg($prog => diag(__(
			"%#q line %d: bad name: %q"), $file, $., $k));
		$k =~ tr|.|/|;
		if ($v eq '${.UNDEF}') {
			$O{$k} = undef;
			next;
		}
		$O{$k} = unescape_vars($v, $kwds);
	}

	if ($fh->error()) {
		die tagmsg($prog => diag(__("cannot read file %q: %m"), $file));
	}

	close $fh;
	%O;
}

sub write_make
{
	my ($file, $H, %opt) = @_;
	my $prog = _getprog(\%opt, 'write_make');
	# Quote with $cs->diag in case $prog contains
	# a newline, and breaks the whole file for us.
	my $text = "";
	foreach my $k (sort { _cmp_names($a, $b) } keys %$H) {
		$k eq '' or $k =~ $NAME or die _status 0, tagmsg(
			# HEY!  The name is bad because it has a character
			# other than a letter, a digit, `_', or `/' between
			# parts, or an empty part.
			$prog => diag(__("bad name: %q"), $k));
		(my $name = length $k ? $k : '.') =~ tr|/|.|;
		my $s = defined $H->{$k} ? escape_vars($H->{$k}) : '${.UNDEF}';
		$text .= "$name=\t" . $s . "\n";  # no $opt
	}
	write_file($file, $text, prog => $prog);
}

sub fancify_vars
{
	my $opt = _getkwds(\@_);
	my $prog = _getprog($opt, 'fancify_vars');
	my %flat = @_;
	my %tree;
	# A name comes before the names under it, so that a conflict is
	# always found at a part on the way to the longer name.
	foreach my $name (sort { _cmp_names($a, $b) } keys %flat) {
		$name =~ $NAME or die _status 0, tagmsg($prog => diag(__(
			"bad name: %q"), $name));
		my @part = split /\//, $name;
		my $leaf = pop @part;
		my $node = _fancify_branch(\%tree, \@part, $name, $prog);
		$node->{$leaf} = $flat{$name};
	}
	\%tree;
}

# The hash at the end of the parts `part' of `name', made as needed.
# A part that already holds a value cannot also hold names.
sub _fancify_branch
{
	my ($node, $part, $name, $prog) = @_;
	my @seen;
	foreach my $p (@$part) {
		push @seen, $p;
		if (exists $node->{$p} && ref $node->{$p} ne 'HASH') {
			die _status 0, tagmsg($prog => diag(__(
				# HEY!  The first %q is a name that has a value,
				# and the second a name under it, as in
				# `www' and `www/title'.
				"%q should not have a value, because %q is under it"),
				join('/', @seen), $name));
		}
		$node = $node->{$p} ||= {};
	}
	$node;
}

sub dullify_vars
{
	my ($tree, %opt) = @_;
	my $prog = _getprog(\%opt, 'dullify_vars');
	ref $tree eq 'HASH'
		or die _status 0, tagmsg($prog => diag(__(
			# HEY!  %s is the name of an argument: tree.
			"%s should be a hash reference"), 'tree'));
	my @flat;
	_dullify_node($tree, undef, \@flat, $prog);
	@flat;
}

# Append the names and values under the hash `node' to `flat'.  The
# names begin with `prefix', the name of `node', unless it is undef.
sub _dullify_node
{
	my ($node, $prefix, $flat, $prog) = @_;
	foreach my $part (sort { _cmp_names($a, $b) } keys %$node) {
		my $name = defined $prefix ? "$prefix/$part" : $part;
		$part =~ /\A\w+\z/ or die _status 0, tagmsg($prog => diag(__(
			"bad name: %q"), $name));
		my $value = $node->{$part};
		if (ref $value eq 'HASH') {
			_dullify_node($value, $name, $flat, $prog);
			next;
		}
		ref $value and die _status 0, tagmsg($prog => diag(__(
			"%q should be a string, undef, or a hash reference"), $name));
		push @$flat, $name, $value;
	}
}

sub escape_vars
{
	# Consume up to one trailing HASH, in case
	# we get keyword args in the future.
	my $opt = _getkwds(\@_);
	wantarray ? map { escape_var($_, %$opt) } @_ : escape_var($_[0], %$opt);
}

sub escape_var
{
	my ($v) = @_;
	return undef unless defined $v;
	my $n = length $v;
	my $out = '';
	for my $i (0 .. $n - 1) {
		my $c = substr $v, $i, 1;
		if ($c eq ' ') {
			$out .= $i > 0
				&& $i < $n - 1
				&& substr($v, $i - 1, 1) ne ' '
				&& substr($v, $i + 1, 1) ne ' '
				? ' ' : '${U+0020}';
		} elsif ($c eq '$') {
			$out .= substr($v, $i + 1, 1) eq '{' ? '${$}' : '$';
		} elsif ($c =~ /[\p{Cc}\p{Cf}\p{Cs}\p{Co}\p{Z}]/) {
			$out .= sprintf '${U+%04X}', ord $c;
		} else {
			$out .= $c;
		}
	}
	$out;
}

sub unescape_vars
{
	# Consume up to one trailing HASH.  (See escape_vars)
	my $opt = _getkwds(\@_);
	wantarray ? map { unescape_var($_, %$opt) } @_ : unescape_var($_[0], %$opt);
}

sub unescape_var
{
	my ($text, %opt) = @_;
	my $prog = _getprog(\%opt, 'unescape_vars');
	$text =~ s{\$\{(?:(\$)|[Uu]\+([0-9A-Fa-f]{1,8})|"((?:[^"\\]|\\.)*)")\}}{
		my $all = $&;
		if (defined $1) {
			'$';
		}
		elsif (defined $2) {
			my $cp = hex $2;
			$cp <= MAX_RUNE() or die _status 0,
				tagmsg($prog => diag("%q: %s",
					$all, __('bad rune')));
			chr $cp;
		}
		else {
			my $s = _decode_string($3);
			defined $s ? $s : $all;
		}
	}gesx;
	$text;
}

sub scan_string
{
	my ($text, %opt) = @_;
	my $prog = _getprog(\%opt, 'scan_string');
	$text =~ /\A"/ or return;
	$text =~ /\A"((?:[^"\\]|\\.)*)"/s or die _status 0, tagmsg(
		$prog => diag(__("unterminated string: %q"), $text));
	my ($body, $end) = ($1, $+[0]);
	defined (my $s = _decode_string($body))
		or die _status 0, tagmsg($prog =>
			diag("%q: %s", $body, $@));
	($s, substr($text, $end));
}

sub write_file
{
	my ($file, $text, %opt) = @_;

	my $prog = _getprog(\%opt, 'write_file');
	defined $opt{encoding} or $opt{encoding} = "UTF-8";
	my $mode = defined $opt{mode} ? $opt{mode} : 0666;
	my $layer = $opt{raw} ? ':raw' : ":encoding($opt{encoding})";

	# The temporary file is in the same directory, so that we are
	# not crossing file systems, thus rename remains atomic.  Also,
	# since we deal now with redo *.do files (whose file names are
	# beyond our control), we generate a unique file name with
	# File::Temp::tempfile since a fixed prefix does not suffice.
	my $dir = dirname($file);
	my $file_fs = to_fs($file, { prog => $prog });
	my $dir_fs = to_fs($dir, { prog => $prog });

	# The template is ASCII, so the name is the same in bytes; but it
	# must be bytes, or perl would upgrade $dir_fs when it joins them.
	(my $template = '.' . basename($file)) =~ tr/A-Za-z0-9._-/_/c;
	utf8::downgrade($template);
	# File::Temp makes the file 0600.  A file we write should have the
	# mode that open() gives it: 0666 less the umask.  File::Temp 0.2310
	# and later take PERMS, which goes to sysopen (and so the umask
	# applies); before that, we chmod it later ourselves (which, by the
	# way, is the same solution given in RT#82516: <https://rt.cpan.org
	# /Public/Bug/Display.html?id=82516>)
	my ($fh, $tmp_fs) = eval {
		File::Temp::tempfile("$template.XXXXXXXX",
			DIR => $dir_fs,
			(HAS_PERMS() ? (PERMS => $mode) : ()),
			UNLINK => 0) }
		or die tagmsg($prog => diag(__(
			"cannot create file %q: %m"),
			File::Spec->catfile($dir, "$template.XXXXXXXX")));
	my $tmp = File::Spec->catfile($dir, basename($tmp_fs));

	my $fail = sub {
		my $msg = diag(@_);
		{
			local $!;
			close $fh;
			unlink $tmp_fs;
		}
		die tagmsg($prog => $msg);
	};
	chmod $mode & ~umask, $tmp_fs
		or $fail->(__("cannot chmod file %q: %m"), $tmp)
		unless HAS_PERMS();
	binmode $fh, $layer
		or $fail->(__("cannot write file %q: %m"), $tmp);
	print $fh $text
		or $fail->(__("cannot write file %q: %m"), $tmp);
	close $fh
		or $fail->(__("cannot write file %q: %m"), $tmp);

	my $exists = -e $file_fs;
	# The modes come from fresh stat calls on both files, so the mode
	# that the umask left on the temporary file is what is compared.
	if ($exists && File::Compare::compare($tmp_fs, $file_fs) == 0
		&& _file_mode($tmp_fs) == _file_mode($file_fs))
	{
		unlink $tmp_fs;
		return 0;  # numeric falsehood, so `>' isn't upset
	}
	rename $tmp_fs, $file_fs
		or $fail->(__("cannot rename %q to %q: %m"), $tmp, $file);
	$exists ? 1 : 2;
}

# The permission bits of a file, or -1 if stat fails.
sub _file_mode
{
	my @st = stat $_[0];
	@st ? $st[2] & 07777 : -1;
}

sub load_vars
{
	my ($Bdir, %opt) = @_;
	my $prog = _getprog(\%opt, 'load_vars');
	$Bdir = '.' unless defined $Bdir and length $Bdir;
	my $file = _check_make($Bdir, 'config.mk', $prog);
	return read_make($file, prog => $prog) unless defined $opt{pick};
	load_mdir(File::Spec->catdir($Bdir, 'MY', 'var'), $file,
		%opt, prog => $prog);
}

sub load_opts
{
	my ($Bdir, %opt) = @_;
	my $prog = _getprog(\%opt, 'load_opts');
	$Bdir = '.' unless defined $Bdir and length $Bdir;
	my $file = _check_make($Bdir, 'option.mk', $prog);
	return read_make($file, prog => $prog) unless defined $opt{pick};
	load_mdir(File::Spec->catdir($Bdir, 'MY', 'opt'), $file,
		%opt, prog => $prog, thing => __(
			# HEY!  This is a value from MY/option.mk and MY/opt/*.
			# It is the %s of "missing %s %q" and "undefined %s %q".
			"option"));
}

sub load_mdir
{
	my ($md, $mf, %opt) = @_;
	my $prog = _getprog(\%opt, 'load_mdir');
	my $thing = defined $opt{thing} ? $opt{thing} : __(
		# HEY!  This is a value from MY/config.mk and MY/var/*.
		# It is the %s of "missing %s %q" and "undefined %s %q".
		"variable");

	# Check the arguments, then read, then apply the policies.
	my $pick = _load_pick($opt{pick}, $prog);
	my $optional = _load_policy('optional', $opt{optional}, $pick, $prog);
	my $nullable = _load_policy('nullable', $opt{nullable}, $pick, $prog);
	my %vars = _load_leaves($md, $mf, $pick, $prog);
	foreach my $key (@$pick) {
		if (!exists $vars{$key}) {
			$optional->{$key}
				or die _status 0, tagmsg($prog => diag(__(
					# HEY!  %s is "variable" or "option", and %q
					# is its name.
					"missing %s %q"), $thing, $key));
		} elsif (!defined $vars{$key}) {
			$nullable->{$key}
				or die _status 0, tagmsg($prog => diag(__(
					# HEY!  %s is "variable" or "option", and %q
					# is its name.
					"undefined %s %q"), $thing, $key));
		}
	}
	%vars;
}


# The make file `name' that configure writes in ${B}/MY.  Die kindly
# if it is not there.
sub _check_make
{
	my ($Bdir, $name, $prog) = @_;
	my $file = File::Spec->canonpath(File::Spec->catfile($Bdir, 'MY', $name));
	-f to_fs($file, { prog => $prog })
		or die _status 0, tagmsg($prog => diag(__(
			# HEY!  Keep a winky face in the translation ;)
			# This message is likely to get seen by newbies,
			# so we want to keep it fun.
			"You have not configured! (no %q)\n"
			. "You should ./configure first. ;)"),
			$file));
	$file;
}

# The names of the pick option.  Each must be a name that save_mdir
# can write, because it may be read from a file of its own.
sub _load_pick
{
	my ($pick, $prog) = @_;
	ref $pick eq 'ARRAY'
		or die _status 0, tagmsg($prog => diag(__(
			# HEY!  %s is the name of an option of the function: pick.
			"%s should be an array reference"), 'pick'));
	foreach my $key (@$pick) {
		defined $key && $key =~ $NAME
			or die _status 0, tagmsg($prog => diag(__(
				"bad name: %q"), defined $key ? $key : ''));
	}
	$pick;
}

# The picked names that the policy `what' (optional or nullable)
# relaxes, as a hash.  A true value relaxes every picked name, and an
# array relaxes the names it lists, each of which must be picked.
sub _load_policy
{
	my ($what, $policy, $pick, $prog) = @_;
	my %picked = map { $_ => 1 } @$pick;
	unless (ref $policy) {
		return $policy ? \%picked : {};
	}
	ref $policy eq 'ARRAY'
		or die _status 0, tagmsg($prog => diag(__(
			# HEY!  %s is the name of an option of the function:
			# optional or nullable.
			"%s should be a boolean or an array reference"), $what));
	foreach my $key (@$policy) {
		defined $key && $picked{$key}
			or die _status 0, tagmsg($prog => diag(__(
				# HEY!  %s is optional or nullable, and %q a name
				# that it lists.
				"%s: %q should be one of the picked names"),
				$what, defined $key ? $key : ''));
	}
	+{ map { $_ => 1 } @$policy };
}

# The values of the picked names.  A name is read from its own file
# in `md' if there is one, as save_mdir writes it, and otherwise from
# the make file `mf' if it is defined.  A name in neither is left out.
sub _load_leaves
{
	my ($md, $mf, $pick, $prog) = @_;
	my (%vars, $make);
	foreach my $key (@$pick) {
		my $leaf = File::Spec->catfile($md, split(/\//, $key));
		my ($found, $value) = _load_leaf($leaf, $prog);
		if ($found) {
			$vars{$key} = $value;
			next;
		}
		# The make file is read once, and only if a name needs it.
		defined $mf or next;
		$make ||= { read_make($mf, prog => $prog) };
		$vars{$key} = $make->{$key} if exists $make->{$key};
	}
	%vars;
}

# Read the file `leaf' that save_mdir wrote.  Return nothing if there
# is no such regular file.  Otherwise, return 1 and the value: undef
# for an empty file, and else the bytes, decoded with the environment
# encoding, and then without the line feed at the end.
sub _load_leaf
{
	my ($leaf, $prog) = @_;
	my $fs = to_fs($leaf, { prog => $prog });
	-f $fs or return;
	open my $fh, '<:raw', $fs
		or die tagmsg($prog => diag(__(
		"cannot open file %q: %m"), $leaf));
	my $bytes = do { local $/; <$fh>; };
	close $fh or die tagmsg($prog => diag(__(
		"cannot read file %q: %m"), $leaf));
	return (1, undef) unless defined $bytes && length $bytes;
	# save_mdir encodes the value with its line feed, so the line feed
	# is cut after decoding.
	my $value = un_env($bytes, { prog => $prog });
	$value =~ s/\n\z//;
	(1, $value);
}

sub split_opts
{
	my ($arg, %opt) = @_;
	my $prog = _getprog(\%opt, 'split_opts');
	my ($key, $mod, $val) = _split_opts($arg, $prog);
	my $car = $mod eq '@' ? 1 : $mod eq '!' ? 0 : $mod eq '~' ? -1 : undef;
	wantarray ? ($key, $car, $val) : $key;
}

# split_opts, with the errors tagged by the option `me' if it is defined.
sub _split_opts
{
	my ($arg, $prog, $me) = @_;
	my ($name, @val) = length $arg ? split(/=/, $arg, 2) : ('');
	my ($key, $mod) = ($name =~ /\A(\w+(?:[.\/]\w+)*|)([@!~]?)\z/)
		or die _status 0, tagmsg($prog =>
			tagmsg($me => diag(__(
			"bad name: %q"), $name)));
	# Canonical hash map key delimiter is `/'
	$key =~ tr|.|/|;
	($key, $mod, @val);
}

sub parse_opts
{
	my ($O, $Ok, $arg, $flag, $Od, %opt) = @_;
	my $prog = _getprog(\%opt, 'parse_opts');
	my $me = defined $flag ? "-$flag" : undef;
	$Od or $Od = { map {( $_ => undef )} keys %$O };

	my ($key, $mod, $val) = _split_opts($arg, $prog, $me);
	my $car;
	if (!defined $val) {
		# In the absence of `=', exactly one of
		# $O and $Ok is mutated depending on the
		# modifier's presence: branch accordingly.
		goto CHMOD if $mod;
		_o_reset($O, $Od, $key, _o_kids($key, $O, $Od));
		_o_write($opt{spec}, $key, 1) if $opt{spec};
		goto SHINE;
	}
	foreach (_o_parents($key), _o_kids($key, $O, $Od)) {
		defined $O->{$_} and die _status 0, tagmsg($prog =>
			tagmsg($me => diag(__(
				"%q conflicts with defined name %q"),
				$key, $_)));
		delete $O->{$_};
		exists $Od->{$_} and die _status 0, tagmsg($prog =>
			tagmsg($me => diag(__(
				"%q conflicts with reserved name %q"),
				$key, $_)));
	}
	if ($opt{closed} && !exists $Od->{$key}) {
		die _status 0, tagmsg($prog => tagmsg($me => diag(__(
			"illegal name: %q"), $key)));
	}
	$O->{$key} = $val;
	_o_write($opt{spec}, $key, 1, $val) if $opt{spec};
	goto SHINE unless $mod;

CHMOD:
	my $modval = undef;
	if ($mod eq '@') {
		$car = $modval = 1;
		$Ok->{$key} = 1;
	} elsif ($mod eq '!') {
		$car = $modval = 0;
		$Ok->{$key} = 0;
	} else {
		$car = -1;
		_o_reset($Ok, {}, $key);
	}
	_o_reset($Ok, {}, _o_kids($key, $Ok));
	_o_write($opt{spec}, $key, 0, $modval) if $opt{spec};
SHINE:
	wantarray ? ($key, $car, $val) : $key;
}

sub _o_parents
{
	my ($name) = @_;
	my @parents;
	while ($name =~ s/\/[^\/]+\z//) {
		push @parents, $name;
	}
	push @parents, '' unless $name eq '';
	@parents;
}

sub _o_kids
{
	my $name = shift;
	my %once;
	if (length $name) {
		# Help keep %once small!
		grep { /\A\Q$name\E\// && !$once{$_}++ } map { keys %$_ } @_;
	} else {
		# Everything excluding the root node.
		grep { length && !$once{$_}++ } map { keys %$_ } @_;
	}
}

sub _o_reset
{
	my ($O, $Od, $key) = splice @_, 0, 2;
	foreach (@_) {
		exists $Od->{$_} ? $O->{$_} = $Od->{$_} : delete $O->{$_};
	}
}

sub _o_write
{
	my ($ocmd, $key, $ind, $val) = @_;
	$ocmd->{$key} ||= [undef, undef];
	$ocmd->{$key}[$ind] = $val;
	foreach (_o_kids($key, $ocmd)) {
		if ($ocmd->{$_}) {
			undef $ocmd->{$_}[$ind];
			grep { defined } @{$ocmd->{$_}}[0..1]
				or delete $ocmd->{$_};
		}
	}
}

sub _o_keep
{
	my ($key, @maps) = @_;
	foreach my $map (@maps) {
		foreach ($key, _o_parents($key)) {
			return $map->{$_} if exists $map->{$_};
		}
	}
	0;
}

sub save_mdir
{
	my ($md, $mf, $O, $oO, $Ok, $OK, %opt) = @_;
	my $prog = _getprog(\%opt, 'save_mdir');
	my $kwds = { prog => $prog };

	my $journal = "$md.old";
	my $jfs = to_fs($journal, $kwds);
	my %pending = -e $jfs ? read_make($journal, prog => $prog) : ();
	my %all = map { $_ => 1 } keys %pending, keys %$O, keys %$oO;
	my (%paths, %want);
	foreach my $key (keys %all) {
		# The empty name would make ${md} itself a leaf.
		length $key or die tagmsg($prog => diag(__(
			"%s: empty name."), $md));
		$key =~ $NAME or die tagmsg($prog => diag(__(
			"bad name: %q"), $key));
		$paths{$key} = to_fs(File::Spec->catfile($md, split('/', $key)), $kwds);
		exists $O->{$key} && _o_keep($key, $Ok, $OK) or next;
		my $value = defined $O->{$key} ? "$O->{$key}\n" : "";
		$want{$key} = to_env($value);
	}
	write_make($journal, \%all, prog => $prog);

	# Publish the manifest (*.mk).
	write_make($mf, $O, prog => $prog);

	# Remove obsolete leaves before creating new ones:
	# a former leaf may now be a directory, or vice versa.
	foreach my $key (sort { length($b) <=> length($a) || $a cmp $b } keys %all) {
		next if exists $want{$key};
		my $path = $paths{$key};
		unless (-d $path && !-l $path) {
			if (unlink $path) {
				$opt{report}->($key, -1) if $opt{report};
			} else {
				$!{ENOENT} || $!{ENOTDIR}
					or die tagmsg($prog => diag(__(
					"cannot remove %q: %m"), $path));
			}
		}
		foreach my $parent ($key, _o_parents($key)) {
			my $dir = File::Spec->catdir($md, split('/', $parent));
			my $dir_fs = to_fs($dir, $kwds);
			-d $dir_fs && !-l $dir_fs or next;
			if (rmdir $dir_fs) {
				$opt{report}->("$parent/", -1) if $opt{report};
			} else {
				$!{ENOTEMPTY} || $!{EEXIST} || $!{ENOENT}
					or die tagmsg($prog => diag(__(
					"cannot remove %q: %m"), $dir));
			}
		}
	}
	foreach my $key (sort keys %want) {
		my $dir_fs = dirname($paths{$key});
		File::Path::make_path($dir_fs, { error => \my $err });
		foreach (@$err) {
			my (undef, $why) = %$_;
			my $dir = RdKw::I18N::CodeSets->locale->un_fs($dir_fs);
			die _status 0, tagmsg($prog => diag(__(
				# HEY!  %s is the system error message.
				"cannot create directory %q: %s"), $dir, $why));
		}
		my $res = write_file($paths{$key}, $want{$key}, raw => 1, prog => $prog);
		$opt{report}->($key, $res) if $opt{report};
	}
	unlink $jfs or die tagmsg($prog => diag(__("cannot remove %q: %m"), $journal));
	return;
}

1;
