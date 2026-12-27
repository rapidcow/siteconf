package RdKw::WwW::GenGenLib;

use 5.008;
use strict;
use warnings;

use version 0.9913;
our $VERSION = '0.01_00';
$VERSION = version->parse( $VERSION );

use Exporter ();
our @ISA = qw( Exporter );

=head1 NAME

WwW::GenGenLib - general-purpose generation utilities

=head1 SYNOPSIS

    use RdKw::WwW::GenGenLib qw(
        read_make write_make fancify_vars dullify_vars load_vars load_opts
        escape_vars escape_var unescape_vars unescape_var scan_string
        write_file split_opts format_opts parse_opts
        load_mdir lock_mdir save_mdir

        read_deps norm_deps norm_dep subs_deps subs_dep
        escape_deps escape_dep split_dep walk_deps follow_ok
        check_have enroot uproot decomp

        read_manifest
    );

=head1 DESCRIPTION

This module has been stripped down to the core of the build
system and now operates without web-specific libraries (i.e.,
L<URI> and L<URI::Escape>).  For the web-specific parts see
L<RdKw::WwW::GenLib>.

File names are character strings, encoded for system calls using
L<RdKw::I18N::CodeSets/filesys>.  File contents are always UTF-8.

Errors use translations from the C<siteconf> text domain when
L<RdKw::WwW::SiteConf::L10N> provides the catalog location and
L<Locale::Messages> can read a matching translation.  Otherwise,
they use the original message IDs.  Diagnostic display follows
C<< RdKw::I18N::CodeSets->locale >>; for example:

    local $RdKw::I18N::CodeSets::LOCALE
        = RdKw::I18N::CodeSets->new(diag => 'ascii');

=cut

# Core.pm and Deps.pm hold the code.  This module holds the
# documentation and the version, which they inherit.
my %FROM = (
	Core => [ qw(
		read_make write_make fancify_vars dullify_vars
		write_file load_vars load_opts load_mdir
		split_opts format_opts parse_opts lock_mdir save_mdir
		escape_vars escape_var
		unescape_vars unescape_var
		scan_string ) ],
	Deps => [ qw(
		read_deps norm_deps norm_dep subs_deps subs_dep
		escape_deps escape_dep
		split_dep walk_deps follow_ok
		check_have enroot uproot decomp ) ],
);

our @EXPORT_OK = ( (map { @$_ } values %FROM), 'read_manifest' );

# Core.pm and Deps.pm load this module for its version, so either may
# be compiled before this module or after it.  Each sub here looks up
# its definition when it is called, which works in both orders.
foreach my $mod (keys %FROM) {
	foreach my $name (@{ $FROM{$mod} }) {
		my $sub = "RdKw::WwW::GenGenLib::${mod}::$name";
		no strict 'refs';
		*$name = sub { goto &$sub; };
	}
}

require RdKw::WwW::GenGenLib::Core;
require RdKw::WwW::GenGenLib::Deps;

=head1 ROUTINES

=over

=item B<read_make> I<file>[, B<prog> => 'read_make', B<forgive_missing> => 0]

This reads user-configured F<MY/*.mk> files.
They're kind of like DOS-INI / GNU libconfini, but
well... dumber.  Namely, there is no line continuation,
and whitespaces are heartlessly stripped.  And
certainly no comments but whole lines.  We also want to
see C<=>, which is admittedly unnecessary, but
that's what we call ourselves: read L<make(1)>-like
declarations.  Helps keep the mind sane. ;D

A value escapes characters that cannot appear literally, using header syntax:
C<${U+0020}> is a space and C<${$}> a C<$> (see L</unescape_vars>).

A value of exactly C<${.UNDEF}> is undef.  C<${.UNDEF}> anywhere
else in a value is an error.

A name is letters, digits, and C<_>, in parts joined by C<.>, as in
C<www.title>.  Any other name is an error.  The name that is returned
has its parts joined by C</> instead, as in C<www/title>, which is how
the other functions here name it.  A name never begins with a dot, so
names such as C<.UNDEF> stay ours.  The name C<.> is the empty
name, which is the root of all names to L</parse_opts> and
L</save_mdir>.

Errors are prefixed with B<prog>, else C<'read_make'>.
The B<forgive_missing> behaves like the same option in
L</read_deps>, and returns an empty list on files not found.
The default is also to not forgive (0, or false).

The B<prog> option, the B<forgive_missing> option, and
escaped values were added in 0.0100.

=item B<write_make> I<file>, I<\%vars>[, B<prog> => 'write_make']

The reverse of L</read_make>, through L</write_file>.  A name of
I<\%vars> is letters, digits, and C<_>, in parts joined by C</>, and
it is written with the parts joined by C<.>.  Any other name is an
error, but for the empty name, which is written as C<.>.  The names
are sorted part by part: a shorter part first, then
by characters, and a name before the names under it.  Values are
escaped by L</escape_vars>, and an undef value is written C<${.UNDEF}>.

Errors are prefixed with B<prog>, else C<'write_make'>.
The B<prog> option and escaped values were added in 0.0100.

=item B<fancify_vars> I<name>, I<value>, ...[, { B<prog> => 'fancify_vars' }]

The names and values that L</load_vars> or L</load_opts> returns, as a
reference to a hash of hashes: the name C<www/title> is
C<< $tree->{www}->{title} >>.  This is how L<Template> looks up
C<www.title>:

    my %v = (
        D => fancify_vars(load_vars($B)),
        O => fancify_vars(load_opts($B)),
    );

A name that has a value cannot also have names under it, so C<www> and
C<www/title> together are an error.  A name is as for L</write_make>.

Errors are prefixed with B<prog>, else C<'fancify_vars'>.

Added in 0.0100.

=item B<dullify_vars> I<\%tree>[, B<prog> => 'dullify_vars']

The reverse of L</fancify_vars>: the names and values in I<\%tree>, as
a list, sorted as L</write_make> sorts them.  A value that is a hash
reference holds the names under its own.  An empty hash has no names,
and so is gone.  Any other reference is an error.

Errors are prefixed with B<prog>, else C<'dullify_vars'>.

Added in 0.0100.

=item B<escape_vars> I<value>, ...

=item B<escape_var> I<value>

I<value> as one line of a F<MY/*.mk> file can hold it, which is as it is
but for what a line, a shell reading it, or a person reading it could
take for something else.  A character that is a control, a format
character (a zero-width joiner, a bidirectional override), a private use
or surrogate code point, or any white space (even a no-break space)
is C<${U+>I<hex>C<}>, and so is a space at either end of the value or next to
another space.  A space with something else on both sides is just a space,
and every other character, including those of any script, is itself.
A C<$> is C<${$}> if a C<{> comes next, so that it cannot be taken for the
start of an escape; any other C<$> is just a C<$>.

This is much less than what L</escape_deps> does, which escapes whatever
means something to make, a shell or a header, because a file made for
L</read_make> (and a shell loop that reads a line at a time) does not
need those extra escapes.  Names are never escaped.

Added in 0.0100.  EXPERIMENTAL.

=item B<unescape_vars> I<text>, ...

=item B<unescape_var> I<text>

The inverse of L</escape_vars>: C<${U+>I<hex>C<}> (one to eight hexadecimal
digits, and C<u+> will do) is the character of that code point, and
C<${$}> is a C<$>.  Anything else, a C<$> that comes before a C<{>
included, is itself.

Added in 0.0100.

=item B<scan_string> I<text>[, B<prog> => 'scan_string']

If I<text> starts with a string literal, return its characters and what
follows its closing quote; else return nothing.  A string is in double
quotes, and a backslash begins one of these:

    \a \b \t \n \v \f \r \e   the control characters of C
    \s                        a space
    \x{hex}                   a code point (1 to 8 hex digits)
    \\ \"                     a backslash, a double quote

Anything else after a backslash, a code point above U+10FFFF, and a
string that is not closed are errors.  Nothing else is special in
there, so C<$> and C<}> are as they are.

A string uses the syntax C<${"..."}> in a value or a name, where it is the
same as C<${U+>I<hex>C<}> for each of its characters, or the C<"..."> alone,
where the caller enables string literals.  L</unescape_vars> and L</norm_deps>
read C<${"..."}>; a string that is malformed is left as it is by
the former.  The code point of C<\x{...}> may be written
C<\x{3b1}> as well as C<\x{03B1}>.

Added in 0.0100.

=item B<write_file> I<file>, I<text>[, B<prog> => I<prog>, B<encoding> => "UTF-8", B<mode> => 0666, B<raw> => 1]

Replace I<file> with I<text> (characters, written as UTF-8) -- but
only if that would change its content or its mode.  Preserving the
mtime means a reconfiguration that changes nothing will not rebuild
the world.
Return 2 if the file is created, 1 if updated, and 0 if not modified.

The B<encoding> option sets the Perl IO layer to that encoding.
The B<mode> option sets the file mode via L<perlfunc/chmod>,
after applying the current process's umask.  For File::Temp 0.2310
or newer, this is passed to L<perlfunc/sysopen> directly.  A file
with the same content but another mode is replaced too.

With B<raw> => 1, I<text> is bytes.  They are written as they are.
Use this for a Makefile: its names are encoded by
L<RdKw::I18N::CodeSets/to_fs>, and make reads them as bytes.

This function is not compatible with the original B<update_file>
in genlib 0.0000; use
C<< $r > 1 ? 'created' : $r ? 'updated' : 'unchanged' >>.

The B<prog>, B<raw>, and B<encoding> options were added in 0.0100.

=item B<load_vars> I<B>[, B<prog> => 'load_vars', B<pick> => [...], B<optional> => 0, B<nullable> => 0, B<lock> => I<fh>, B<alias> => I<\%aka> ]

=item B<load_opts> I<B>[, B<prog> => 'load_opts', B<pick> => [...], B<optional> => 0, B<nullable> => 0, B<lock> => I<fh>, B<alias> => I<\%aka> ]

B<load_vars> returns the variables of F<${B}/MY/config.mk>, and
B<load_opts> the options of F<${B}/MY/option.mk>, as a list of names
and values (see L</read_make>).  I<B> defaults to C<.>.  If the file is
not there, they die kindly: you have not configured.

They return what L</load_mdir> returns for the stem F<${B}/MY/config>
or F<${B}/MY/option> and the directory F<${B}/MY/var> or
F<${B}/MY/opt>, which L</save_mdir> writes.  B<pick>, B<optional>,
B<nullable>, B<lock>, and B<alias> are passed directly to L</load_mdir>.
B<load_opts> passes B<thing> => C<__("option")>.

Errors are prefixed with B<prog>, else C<'load_vars'> or C<'load_opts'>.

Added in 0.0100.

=item B<load_mdir> I<md>, I<mf>[, B<pick> => [...], B<prog> => 'load_mdir', B<thing> => __("variable"), B<optional> => 0, B<nullable> => 0, B<lock> => I<fh>, B<alias> => I<\%aka> ]

The picked names, as a list of names and values.  B<pick> is a
reference to a list of names.  I<mf> is the stem of the files that
L</save_mdir> writes: the make file F<I<mf>.mk> and the sidecar map
F<I<mf>.km>.  Without B<pick>, return every name of F<I<mf>.mk>, as
L</read_make> does; B<optional> and B<nullable> have no effect then.
If I<mf> is undef, B<pick> is required.

A name that the sidecar map F<I<mf>.km> turns on is read first from
its own file under I<md>, as L</save_mdir> writes it; see
L</save_mdir> for how a name finds its flag and its path.  The name
C<www/title> without an alias is the file F<www/title> there.  The file
holds the value in the environment encoding, and a line feed at the
end, which is not part of the value.  An empty file is undef.  Without
F<I<mf>.km>, no name is read from a file under I<md>.  On a file
system that ignores case, a leaf F<b> therefore cannot answer for the
name C<B>.

A name without such a regular file is read from F<I<mf>.mk>, and the
make file is read only if a name needs it.  If I<mf> is undef, there is
neither a sidecar map nor a make file: every name is read from its own
file, and a name without one is missing.  A name is a leaf: there are
no wildcards, and a name of a directory is read from the make file.
A name is letters, digits, and C<_>, in parts joined by C</>.

The files are read under a shared lock of F<I<md>.lck>, which waits
for a writer (see L</lock_mdir>).  B<lock> is a handle that the caller already locked,
in which case no other lock is taken.

A picked name must exist, and its value must be defined.
B<optional> relaxes the first rule, and B<nullable> the second:

=over

=item a false value (the default)

The rule holds for every picked name.

=item a true value that is not a reference

The rule is relaxed for every picked name.

=item a reference to a list of names

The rule is relaxed for the names in the list.  Each must be picked.

=back

A name that is missing and optional is left out of the result, so that
C<exists> tells it from a name whose value is undef.

B<alias> is a reference to a hash, which is filled with the aliases
of the sidecar map F<I<mf>.km>: each name that has an alias, mapped
to its alias.  What the hash held before is gone.  A name without an
alias is left out.  Without F<I<mf>.km>, or if I<mf> is undef, the
hash is empty.  The map is read with or without B<pick>, so

   load_vars($B, pick => [], alias => \%aka)

reads the aliases of F<${B}/MY/config.km> alone: it reads no
variable, and not F<${B}/MY/config.mk>.  If the map gives the name C<b>
the record C<1,bunny>, C<%aka> is C<< ( b => 'bunny' ) >>.

B<thing> is the translated word for a value in the errors
C<missing %s %q> and C<undefined %s %q>.  It defaults to the
translation of C<variable>.

Errors are prefixed with B<prog>, else C<'load_mdir'>.

Added in 0.0100.

=item B<split_opts> I<arg>[, B<prog> => 'split_opts', B<flag> => undef]

(Note that the "s" in "opts" does not indicate plurality,
but rather short for "string".)

Split a single option argument, as L</parse_opts> reads it, into its
key, its sidecar action, its alias, and its value.  An argument is
I<name>[I<modifier>][C<{>I<alias>C<}>][C<=>I<value>].  The key is
canonical, with parts joined by C</>, and so is the alias.

In list context, return four elements:

=over

=item the key

=item the sidecar action

C<1> for C<@>, C<0> for C<!>, C<-1> for C<~>, and C<undef> without a
modifier.

=item the alias

The name in braces, C<''> for C<{}>, or C<undef> without braces.

=item the value

The text after the first C<=>, which may be empty, or C<undef> if
there is no C<=>.

=back

In scalar context, return only the key.  A malformed name or alias is
an error.  The empty name, which is the root, may have neither a value
nor a nonempty alias.

B<flag> adds an option label to errors, after the B<prog> prefix.
Supply the complete label, such as C<-O>, including the leading
hyphen.  An undefined or empty label adds no prefix.

    split_opts('www.base_url@=/')   # ('www/base_url', 1, undef, '/')
    split_opts('www~')              # ('www', -1, undef, undef)
    split_opts('B@{build_root}')    # ('B', 1, 'build_root', undef)
    split_opts('B{}')               # ('B', undef, '', undef)

Added in 0.0100.

=item B<format_opts> I<key>, I<car>, I<aka>, I<val>

The argument that L</split_opts> splits into I<key>, I<car>, I<aka>,
and I<val>.  An undefined or empty I<aka> writes no braces, so the
result keeps the alias that is there.

    format_opts('B', 1, 'build_root')     # 'B@{build_root}'
    format_opts('www/title', undef, '', 'x')  # 'www.title=x'

=item B<parse_opts> I<O>, I<Ok>, I<arg>[, I<name>, I<Od>, I<OK>, B<prog> => 'parse_opts', B<closed> => 0, B<spec> => I<\%S>]

Parse a single option argument and update the
option hash I<O> with the option sidecar I<Ok>.

Optionally, the option name with I<name>; option
defaults with I<Od> (as a read-only allowlist);
and sidecar defaults I<OK>, which default to no records.

If B<closed>, new keys not found in I<Od> may not
be added.  The default is not B<closed>, meaning
new keys may materialize freely.

Each record of I<Ok> is I<FLAG>[C<,>I<ALIAS>], where I<FLAG> is C<1>,
C<0>, or empty.  The modifier C<@> or C<!> sets the flag of the name,
keeps its alias, and removes the flags under the name; a record left
with neither a flag nor an alias is removed.  The modifier C<~>
replaces the records of the name and of the names under it with those
of I<OK>.  An alias in braces then sets the alias of the name alone,
and C<{}> restores its alias in I<OK>, or removes it if I<OK> has none.
See L</save_mdir> for what the records mean.

    -OB@{build_root}    # B => '1,build_root'
    -OB~{build_root}    # B => ',build_root', with no record for B in OK
    -OB!                # B => '0', or '0,build_root' if it had that alias
    -OB@{B}             # B => '1,B'
    -OB~                # the record of B in OK, or none

B<spec> is an optional hash reference to store
the canonical command-line specifications, for
display purposes.  Each entry is [I<car>, I<aka>, I<val>]: the flag
(C<1>, C<0>, or undef), the alias (never undef; C<''> for none), and
the value.  A flag or a value of a name replaces the same column of the
names under it, and C<~> also resets their aliases.  L</format_opts>
writes an entry back as an argument.

Return the same key, sidecar action, alias, and original argument
value as L</split_opts>.  In scalar context, return only the key.
Restoring defaults does not change the returned value, and C<spec> does
not change the return format.

=item B<lock_mdir> I<md>[, B<prog> => 'lock_mdir', B<shared> => 0 ]

Lock the stable file F<I<md>.lck>, which is created if it is not
there, and return its handle.  The lock lasts as long as the handle.
The lock is exclusive, or shared if B<shared> is true.  A shared lock
waits for an exclusive one.  An exclusive lock does not wait: if any
other lock is held, shared or exclusive, it is an error.

A writer takes the exclusive lock before it reads the old state, and
holds it until L</save_mdir> returns.  A reader takes the shared lock
while it reads files that must agree, as L</load_mdir> does.  A
process that holds the lock passes its handle as B<lock> to these
functions, since a second lock of the same file in one process would
wait for the first.

=item B<save_mdir> I<md>, I<mf>, I<o>, I<ok>, I<O>, I<Ok>[, B<prog> => 'save_mdir', B<report> => I<\&report>, B<lock> => I<fh> ]

Materialize the defined options of I<O> that the sidecar turns on.
I<o> and I<ok> are the previous options and sidecar map, and I<O> and
I<Ok> the new ones.  Values are
encoded in the environment encoding, with a trailing LF.  An undefined
value is represented by an empty file, and an unencodable value
results in an error.

Each sidecar record is I<FLAG>[C<,>I<ALIAS>] (see L</parse_opts>).  The
flag says whether a name has a file.  To find it, search I<Ok> from the name through its parents, nearest first, ending
at the root C<''>.  The first record with a flag wins.  If no record
has a flag, the name has no file, as if I<Ok> held C<< '' => 0 >>.
I<Ok> is the whole map: defaults such as those of L</parse_opts> must
already be in it.

The alias says where the file is, relative to I<md>: the alias of the
name itself in I<Ok>, else the name.  An alias on C<www> has no effect
on C<www/title>, and the root may have no alias.  Two files at the same
path, or a file under the path of another, are an error.

I<mf> is a stem.  The function writes the make file F<I<mf>.mk> with
I<O>, and the sidecar map F<I<mf>.km> with I<Ok>.  An empty I<Ok> has
no file, and an old one is removed.  Without a sidecar map,
L</load_mdir> reads no file under I<md>, which agrees with an empty
I<Ok>.  The function returns the
results of the two files: what L</write_file> returns for each, except
C<-1> for a sidecar map that is removed, and C<0> for one that is
absent before and after.

C<save_mdir> writes or removes the files that I<ok> turns on for I<o>,
those that I<Ok> turns on for I<O>, and those that the journal names.
It also removes the obsolete file of each name that the old
F<I<mf>.mk> defines and the old F<I<mf>.km> turns on, by the flag of
the name or of a parent.  This lets it remove an old alias, or a file
that a parent's flag turned on, after a reset of the sidecar map.  If
either saved map cannot be read, the pair contributes no paths.

A flag alone does not authorize removal.  For example, if F<I<mf>.km>
turns on C<B> but F<I<mf>.mk> has no C<B>, the file F<b> of C<b>
stays even on a file system that ignores case.

The journal F<I<md>.jnl> records the union of the old and new paths
before any file is changed.  A subsequent call can recover from an
interrupted call without walking the directory.  The make file and the
sidecar map are written after the journal and before the files under
I<md> are changed.  This is not a power-loss durability guarantee.

The function holds the exclusive lock of L</lock_mdir> while it works.
A caller that reads the old state takes that lock first, keeps I<o>
and I<ok> until this function returns, and passes the handle as
B<lock>.

The optional I<\&report> callback is called with a path relative to
I<md> and a result for each change to I<md>: C<-1> for what is
removed, and otherwise what L</write_file> returns for a leaf (C<2>
created, C<1> updated, C<0> unchanged).  A directory is named with a
trailing C</>, and I<md> itself, when it is empty and removed, is
C</>.

=item B<read_deps> I<file>[, B<forgive_missing> => 0, B<prog> => 'read_deps', B<lines> => I<\%lines>, B<sniff> => 31]

This is an ambitious one.  Essentially, we're trying
to propose a framework for a lean, but robust build
dependency specification.  This function itself doesn't
do much, but it reads/parses outgoing edges of what's
conceptually a I<dependency graph>.  Here's how.

=over

=item *

We have the reflexive node name called C<HAVE>.
This is a unique value; you cannot be Heisenberg.

=item *

Dependency C<NEED> is just normal dependency.
Its absence would cause any attempts at building
the target explode on the spot.  Such fellas are
called hard-dependency retronymically due to...

=item *

Soft-dependency C<WANT> conceptually means that the
transformation rule responsible for producing some
target from this node I<can> utilize this resource
but will degrade accordingly if it is absent.  In
practice, soft-dependencies are checked at configuration
time, and if it is missing, it is removed from the
dependency list, optionally emitting a warning.

=item *

C<JUST-NEED> and C<JUST-WANT> are the same two, but what they name
is only a name: its own header is not read, and what it declares
is not followed.  They are for files that are not text (for example,
a serialized binary file), or whose header is none of our business.
C<JUST> is an alias for C<JUST-NEED>.
Added in 0.0100.

=item *

C<GIVE> and C<PAVE> each take one name, as C<HAVE> does, and are
returned the same way (a string, not a list).  More than one is an
error.

=item *

C<PROVIDE>, C<REQUIRE>, C<PRECEDE> and C<SUCCEED> are about services
(daemons), and are returned as lists, like C<NEED>.  C<PROVIDE> is the
name of the service in this file, or its names.  C<REQUIRE> is the
services that it depends on.  The other two only set an order: this
service comes before those that it C<PRECEDE>s, and after those that it
C<SUCCEED>s.  They are not build dependencies: L</walk_deps> does not
follow them, and nothing else in this distribution uses them yet.
Added in 0.0100.

=back

This function returns a hash map.  So:

   [%#
   # HAVE: ethan
   # WANT: art music
   # WANT: 2-draw
   # NEED: puterz!!!
   -%]
   # WANT: jork-off :,<

becomes

   (
      HAVE => "ethan",
      WANT => [ "art", "music", "2-draw" ],
      NEED => [ "puterz!!!" ],
   )

The header is found within the first few lines, and ends at the
first line that is not another header line.  For this reason,
you won't see my evil desires following the TT2 closing tag...

A header line is a comment (in any of the styles listed in the
source, after nothing but blanks and punctuation, as in C<[%- # NEED: ...>),
blanks, a field name and a colon.  A comment after code, as in
C<x = 1  # NEED: ...>, is not a header line.  The fields are C<HAVE>, C<GIVE>, C<PAVE>, C<NEED>, C<WANT>,
C<JUST-NEED> (or C<JUST>), C<JUST-WANT>, C<PROVIDE>, C<REQUIRE>, C<PRECEDE>
and C<SUCCEED>, in capitals; a field of any other name (C<USE:>, C<vim:>, C<Have:>)
is ignored: it neither ends the header nor
begins one.  The names a field lists are separated by blanks (spaces
and tabs) and by nothing else, so a no-break space is part of a name.
A line with C<${"> may have a string, C<${"..."}>, in a name, with
blanks and colons in it: C<NEED: ${"two words"}> is one name.  Names
end at the end of the line, or at a colon (touching the last
name or not), as a vim modeline does; what follows is not read.
That is what makes a block comment work:

   <!-- NEED: to-get-some-sleep: -->
   /*** WANT: evil${U+0020}file: ***/
   [%# HAVE: ${a}/abc :  # and anything else at all -%]

If you want the literal colon, escape it with C<${U+003A}>
(see L</escape_deps>).

The names undergo no parameter expansions.  So:

   # HAVE: ${a}/index.html
   # JUST: ${B}/${b}/style.css

becomes

   (
     HAVE => '${a}/index.html',
     'JUST-NEED' => [ '${B}/${b}/style.css' ],
   )

But you may use L</norm_deps> and L</subs_deps> to
interpret those.

The scan for header goes on for a while (see B<sniff> below)
but stops at the first line that is malformed UTF-8.
This means that B<read_deps> is safe to call on binary
files.  (Prior to 0.0001, B<read_deps> would choke on
malformed UTF-8.)

I<file> is a character string (see L</DESCRIPTION>);
one that cannot be encoded for the file system is an error,
forgiven or not.

B<forgive_missing> is an optional boolean that decides
whether a file that cannot be found is forgiven.
Defaults to 0 (false; do not forgive).

B<lines> is an optional reference to a hash, which is filled with
the line numbers of what is read, in the shape of the result: a
number for C<HAVE>, and for each other field a list as long as its
names, the line of each.  For example, a C<NEED> of two names on
line 3 and one on line 4 gives C<< NEED => [3, 3, 4] >>.  What it
held before is gone.

B<sniff> is the number of lines that may come before a header.
A header that begins on line B<sniff> + 1 or earlier is read; after
that, the scan gives up.  A header that has begun is read to its end,
however long.  Defaults to 31, so a header may begin as late as line
32.  A B<sniff> of 0 has no limit.

The B<forgive_missing> option was added in 0.0002.
The B<prog>, B<lines>, and B<sniff> options were added in 0.0100.

=item B<enroot> I<root>, I<path>...

Plant I<path> onto the I<root> directory.  Up to one
trailing slash is removed from I<root> (provided the
slash isn't the only character), and the empty string
or C<"."> is the identity which preserves I<path>.

The variadic form is defined by a left-fold on the
binary form.  That is, C<enroot($A, $B, $C)> is computed
as C<enroot(enroot($A, $B), $C)>.  When no paths are
provided, B<enroot> simply appends a trailing slash
to I<root>.

Added in 0.0002.

=item B<uproot> I<root>, I<path>[, { B<native> => 0 }]

Un-plant I<path> from the I<root> directory, if possible.
B<native> is an optional boolean that selects the syntax of
both arguments.  Defaults to 0 (false).

When B<native> is false, both arguments are in the slash-only
syntax of dependency specifications, where a backslash is an
ordinary character.  This function returns the empty string
if I<root> and I<path> are equivalent modulo at
most one trailing slash, undef if I<root> and
I<path> are unrelated, and a non-empty string if
I<root> is a prefix of I<path> such that
C<enroot($root, uproot($root, $path))> equals
C<path>.  A leading slash is part of the root: a
relative root never contains an absolute path, nor
the other way around.  (What is returned is merely
the rest, and may begin with a slash itself, as in
C<uproot('a', 'a//x')>.)

When B<native> is true, I<root> and I<path> are host pathnames
in the syntax of L<File::Spec>, and the result uses C</> separators,
ready for L</escape_dep>.  L<File::Spec/abs2rel> compares them, so a
relative I<root> may contain an absolute I<path> in the current
directory, and the round trip through L</enroot> does not hold.
The result is empty if I<root> and I<path> are equivalent.  It is
undef if I<path> is outside I<root>, if the relative path has an
updir component, or if either argument is drive-relative.  An empty
I<root> is the current directory, as C<"."> is.  The comparison is
lexical: it does not resolve filesystem aliases or symbolic links.

Since 0.0100, C<uproot($root, undef)> is undef.  An undef result is
one value in list context too, so a call can be an argument of another
function, as in C<file2uri(uproot('www', $file), prog =E<gt> $prog)>.

Added in 0.0002.  The B<native> option was added in 0.0100.

=item B<decomp> I<\%D>, I<path>, I<prefix>...[, { B<strict> => 0, B<prog> => 'decomp' }]

Split the host pathname I<path> into one of the symbolic
I<prefix>es and the rest.  Each I<prefix> is a specification such
as C<'${B}/${b}'>, expanded by L</subs_deps> with the definitions
I<D>.  I<path> is under a prefix if L</uproot> with B<native> finds it
there.  The longest expansion wins; on a tie, the first prefix wins.
A prefix that expands to C<"."> or the empty string has length 0.

On success, return the prefix as given, without its trailing
slashes, and the rest of I<path> with C</> separators, as
L</uproot> returns it.  The rest is empty if I<path> is the
prefix itself.  If no prefix leads to I<path>, return the empty
string and I<path> as it is.  Nothing is escaped.  To write the
path as a header would, join the two with a C</> and escape the
rest:

    my ($root, $rest) = decomp(\%D, $path, qw( ${a} ${B}/${b} ${B}/${c} ));
    my $alias = !length $root ? undef
        : length $rest ? "$root/" . escape_dep($rest)
        : $root;

A prefix with an undefined variable leads nowhere.  A malformed
escape is literal text, as L</norm_deps> leaves it.  With B<strict>,
both are errors.

Added in 0.0100.

=item B<norm_dep> I<spec>, [ B<strict> => 0, B<pass_thru> => 0 ]

=item B<norm_deps> I<spec>... { B<strict> => 0, B<pass_thru> => 0 }

Symbolically normalize dependency specification,
as read by L</read_deps>.  Variables are demarcated
with braces, and the C<'${A}/'> prefix is stripped.

In the case that I<spec> is literally C<'${A}'>,
return the empty string.

In list context; in scalar context, normalize just
the first argument.

A variable is C<${name}>, where the name is anything up to
the closing brace (there are no escapes in there), or C<$n>
for a single word character as it is in L<siteconf(1)>; and
C<$$> is a literal C<$>.  C<${U+>I<hex>C<}> is not a variable
but a character, by its code point: 1 to 8 hex digits, in any
case (and so is the C<U>), up to C<FFFFFFFF> (it fits an unsigned
32-bit int; Unicode validity is not checked); it is normalized to
C<${U+>I<hex>C<}>, in capitals and of at least 4 digits, and the
character is what L</subs_deps> gives (see L</escape_deps>).  A string,
C<${"..."}>, is escaped with the same rules as L</escape_deps>:
C<${"hello world"}> is C<hello${U+0020}world>.  Any
other C<$> is malformed: a trailing one, an unterminated C<${>,
an empty C<${}>, a C<${U+>I<hex>C<}> that is no code point, a C<$>
before a C<}> or a C<.>, and so on.  The optional B<strict>
option decides whether to die on malformed input, or to
replace unpaired dollar signs
with literal dollar signs.  Defaults to B<strict> => 0.

With B<pass_thru> => 1, unrecognized dollar signs are
left unchanged, for example C<$@>, rather than escaped.
Recognized variables and the project root are still normalized.
B<strict> takes precedence: malformed input still dies even
with B<pass_thru> enabled.  Defaults to B<pass_thru> => 0.

Added in 0.0002.  The option B<pass_thru> was added in 0.0003,
and the C<${U+>I<hex>C<}> escapes were added in 0.0100.

=item B<subs_dep> I<\%D>, I<spec>, [ B<strict> => 0, B<on_missing> => 'vanish' ]

=item B<subs_deps> I<\%D>, I<spec>... { B<strict> => 0, B<on_missing> => 'vanish' }

Substitute dependency specifications with
the given definitions.  L</norm_deps> is
called to normalize the specification (and
is given the options, if any).  The map is
optional since 0.0100, so this could be an
inverse operation of L</escape_deps>.
B<strict> is passed to L</norm_deps>.
A dot in the name of a variable is a C</> in the name looked up, so
C<${www.title}> is the definition of C<www/title>, as
L</read_make> returns it.
The B<on_missing> option (added in 0.0100) may be one of:

=over

=item C<"croak">

Missing variables result in an error.

=item C<"vanish"> (default)

Missing variables are the empty string.

=item a unary callback

Missing variables invoke the callback to get
a string suitable for substitution.

=back

A variable that makes up a whole path segment
and is followed by a slash is a directory, and
is planted like L</enroot> does: it keeps one
trailing slash, so C<${a}/x> is F<site/x> when
C<${a}> is either C<site> or C<site/>, and a
C<.> or empty one vanishes altogether (just
F<x>).  Everywhere else it is plain text, and
nothing is special about C<.> there: C<x-${a}/y>
is F<x-./y>, and C<${B}/${p}> is just
C<< enroot($B) . $p >>.

A C<${U+>I<hex>C<}> is its character, and is nothing more:
C<${U+002E}${U+002E}/> is F<../> as much as C<../> is,
and C<${U+002F}> is a slash like any other.
These character escapes were added in 0.0100.

Added in 0.0002.

=item B<escape_deps> I<name>... { B<unicode> => 0, B<unicode_space> => 0 }

=item B<escape_dep> I<name>, [ B<unicode> => 0, B<unicode_space> => 0 ]

Quote a literal name as a spec that is read as that name and
nothing else: L</subs_deps> (without definitions, or with any)
gives it back, L</split_dep> finds no root in it, and
L</read_deps> reads it as one name, whatever is in it.  The
escaped dependency specifications are returned as a copy (in
scalar context, the first).

What is safe is left as it is: letters and digits (in ASCII), and
C</ . _ - + @>.  A C<$> is C<${$}>, and anything else is
C<${U+>I<hex>C<}>, its code point (as in C<${U+0020}> for a space,
or C<${U+003A}> for a colon).  That is any metacharacter (of the
shell, make, a header line) and any comment character, whether or
not it means anything where the name is going: C<;>, C<#>, C<:>,
C<%>, quotes, globs, braces and the like.  It is uglier than it has
to be, but it does not need to know where it is going.

With B<unicode> => 1, what is above C<~> is safe too, but for
controls (C<DEL> and the C1s), surrogates, the line and
paragraph separators, and white space (such as the no-break
space).  B<unicode_space> => 1 leaves that white space alone
as well, though there is little good in a name that looks like
it is two; a space, tab or vertical space is escaped regardless.

Added in 0.0100.

=item B<split_dep> I<spec>

Split a dependency specification into its symbolic
root and the remainder of the path.  The symbolic
root consists of C</>-separated segments entirely
derived from a variable.

Added in 0.0002.

=item B<walk_deps> I<\%D>, I<spec>... { B<prog> => 'walk_deps', B<graph> => I<\%G>, B<follow> => \&follow_ok, B<essential> => 0, B<terminal> => 0 }

An optional B<prog> names the program in file and header diagnostics.

Enumerate all dependencies of a path specification.
I<\%D> is a required map of variable definitions.
I<\%G> is an optional map for normalized path
specifications associated with their header values.
Every specification is normalized (see L</norm_deps>)
on its way in, so the list returned and the keys of
I<\%G> are normalized too, and C<$a/x> and C<${a}/x>
are the same entry.

Return the dependencies (NEEDs, JUST-NEEDs, WANTs and
JUST-WANTs) of the given path specifications pooled,
recursively with the dependents of all relative
non-build dependents, and update I<\%G> as a side-effect.
This list is deduplicated symbolically, and files that
are either not regular files, are build dependents, or
lack headers are returned without their dependents.

Note that build dependents are solely identified
symbolically by the C<${B}> prefix.

A C<JUST-NEED> or C<JUST-WANT> lists the file without
opening it or adding it to I<\%G>.  An ordinary dependency
on the same file can still expand it.
With B<essential> => 1, C<WANT> and C<JUST-WANT>
lines are dropped.  With B<terminal> => 1, only
leaf nodes are returned.  These are nodes with no outgoing
edges in the walk, including files reached only through
C<JUST-NEED> or C<JUST-WANT>.

Every specification reached for expansion is a key of I<\%G>,
so the graph is a negative cache too.  Its value is:

=over

=item *

the header (what L</read_deps> returns, as a hash
reference), for a regular file that was read;

=item *

an empty hash, for what has no header to read: a file
without one, or one that is not a regular file, or is
not there at all (so a WANT that is missing is still in
the list, and is not looked for again);

=item *

C<undef>, for what B<follow> denied: it is listed, but
was never read (see L</follow_ok>).

=back

C<exists> records only that the walk reached this path;
whether it was read is whether the value is defined.
A graph passed to another walk is taken as it is, and
what it holds is not read or followed again.

Added in 0.0002.  The options B<essential> and B<terminal>
were added in 0.0100.

=item B<follow_ok> I<\%D>, I<spec>

Default implementation of the B<follow> option.
Entries denied this way are permanently cached
as C<undef> in the graph.

Added in 0.0002.

=item B<check_have> I<\%D>, I<apath>, I<have>[, B<prog> => 'check_have']

Check that I<have>, the C<HAVE> of I<apath> (see L</read_deps>), names
I<apath>.  I<have> is expanded as L</subs_deps> does, with I<\%D> and
C<${A}> as C<.>; a variable that is not in I<\%D> is an error.  Both
paths are compared after L<File::Spec/canonpath>, so I<apath> is
from the project root, as C<HAVE> is.  Die if I<have> is undef or
names another file.  Return the expanded I<have>.

Added in 0.01_00.

=item B<read_manifest> I<\%D>, I<file>[, { B<prog> => 'read_manifest' }]

The goals in I<file> (a name, or a reference to the text), as an
L<RdKw::WwW::GenGenLib::Manifest>, which documents the manifest format.
The names in it are unescaped, as L</subs_dep> does without definitions:
C<${U+0020}> is a space, and C<${$}> a C<$>.  I<\%D> is required, as
for L</walk_deps>, and is substituted in the paths of C<INCLUDE> only;
those are opened from the current directory, which is taken to be
C<${A}>.  An empty map reads a manifest that includes nothing that
needs a definition.

Errors are prefixed with B<prog>, else C<'read_manifest'>.

Added in 0.0100.


=cut

sub read_manifest
{
	require RdKw::WwW::GenGenLib::Manifest;
	RdKw::WwW::GenGenLib::Manifest->read(@_);
}

=back

=cut

1;
