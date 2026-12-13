The AI initiative Marin at Stanford University has
nice [writing guidelines][marin].  Please refer to
them in the file here:

@ai/writing-style.md

Marin is licensed under Apache-2.0 License, in case
that is any relevant.

[marin]: https://github.com/marin-community/marin/blob/main/docs/dev-guide/writing-style/ai-writing-donts.md

## Testing

Run `../env.pl make test` from each package directory: `codesets`,
`textdomain`, `gengenlib`, `genlib`, `siteconf-l10n`,
`template-provider`, `siteconf`, `siteconf-ninja`, `siteconf-redo`, and `siteconf-task`. This rebuilds
`blib` and uses the workspace packages; direct `prove` runs can use
obsolete share directory (which holds the template files).

Before testing `siteconf-l10n`, run
`perl Makefile.PL LINGUAS='en zh'` in that directory so both language
catalogs are tested.

Alternatively: run `make && make test` at top-level.

## Style

Standard prologue:

```
use utf8;      # use sparingly; ONLY for non-ASCIIs string literals.
use 5.008;     # optional
use strict;    # REQUIRED
use warnings;  # REQUIRED

use version;
our $VERSION = '0.03_00';
$VERSION = version->parse( $VERSION );

# Inheritance (e.g., Exporter)
use Exporter ();
our @ISA = qw( Exporter );

# If POD itself has Unicode...

=encoding UTF-8

=head1 NAME

WwW::Example - short description

=for comment *** Omit the RdKw:: prefix, so that Makefile.PL
             *** can use this as the abstract directly.

=head1 SYNOPSIS

    # Use 4 spaces! (unlike the rest of the source)

    # Libraries
    use RdKw::WwW::Example;
    # ...

    # Scripts (we only have one, but eh.)
    example [-fvq] [-s SHORTOPT] [--see LONGOPT] [--this|--that]
            [--] <arg1> <arg2>

=head1 DESCRIPTION

... Nothing specific here; just whatever is applicable.

=cut

# Other imports (may be glued if this is short.)
# Sort by names as if RdKw:: was invisible
# (so RdKw::I18N::* < Template.)
use Cwd qw( getcwd );
use Encode ();
use File::Basename qw( dirname basename );
use File::Spec;
use POSIX ();
use RdKw::WwW::GenGenLib 0.01_00 qw( read_deps );

# I18N
use RdKw::I18N::CodeSets qw( MAX_RUNE ); # only if needed
use RdKw::I18N::CodeSets::Functions qw( diag tagmsg );
# Use the same gettext domain as SiteConf.pm.
use RdKw::L10N::TextDomain ':module' => 'RdKw::WwW::SiteConf::L10N';

# In tests, put local modules together!
use FindBin;
use lib "$FindBin::Bin";
use E2E qw( capture );
use TestPath qw( perl5lib );

our @EXPORT_OK = qw(
	peach pitbull princess
    hitchhiker galaxy guide);
```

NO parenthetical fragments unless they fit grammatically into the surrounding
sentence.  A parenthetical that stands on its own must be a complete sentence;
its final period is optional.  For example, `# (The catalog is optional)` is
allowed; `# (which is optional)` on its own is not.  Avoid incoherent, indirect,
or unclear relative clauses.  Do not inherit these parenthetical fragments or
relative clauses from surrounding code.

Prefer high-level comments that explain intent or constraints.
Omit comments that only restate the code.  Prefer to write code
in a way such that the code speaks for itself and does not use
comments as an escape hatch.

Always write an explicit `->` between chained array or hash subscripts,
including in synopsis examples and other documentation code blocks:
`$a[0]->{key}`, `$a{key}->[0]`, and `$ref->{items}->[0]->{key}`.
Perl 5.8 permits omitted arrows in those three forms;
we use explicit arrows consistently for readability.
After a parenthesized list slice, Perl 5.8 requires the arrow:
write `($mf->goals)[0]->{need}`.  Omitting that arrow became supported
in Perl 5.10.  See
[perl5100delta, "Subscripts of slices"](https://perldoc.perl.org/perl5100delta#Subscripts-of-slices).

End statements inside Perl blocks with semicolons, including the final
statement. The following blocks may omit the final semicolon only when
they contain exactly one statement:

* `do` and `eval` whose value is used. Void-context blocks, including
  `A or do { ... }`, require the semicolon. The exception includes
  `do { ... } or A` and `do` used in a do-while loop.
* Blocks passed to higher-order functions that transform, search, or act
  on their operands, including `map`, `grep`, `sort`, `exec`, and functions
  with `&` prototypes. Examples include `any`/`all` from `List::Util` and
  `lower_bound`/`upper_bound`/`equal_range` binary searches. This exception
  does not apply to `try`/`catch` or ordinary subroutine definitions.

Preserve existing semicolons in exempt blocks. Count empty statements too:
`map {; { %$_ }; }` contains two statements and requires the final semicolon.

Use `eval { danger; 1; }` for operations that may fail and we do not
need the return value of, even if we are fairly confident that danger
returns a true value on success.

    eval { require $file; 1; }        # good
    eval { $mod->VERSION(0.01); 1; }  # likewise
    eval { $mod->VERSION(0.01); 1 }   # no!
    map { $_->name } @items           # good (single-statement exception)
    $pid = eval { open2(...) };       # likewise

Two kinds of functions are exempt: a `parse` function (`parse_opts`,
`parse_base`, `parse_from_env`, `parse_from_argv`) and a constructor
(`new`).  Each returns a value that is true on success: a boolean, a
list (its length in scalar context), or a blessed reference.  So
`eval { parse_base($site, $base) }` is fine.  A version check is not
exempt: `VERSION` returns the version, which may be 0.

e.g. (*exempli gratia*, "for example") that begins a sentence should
always be followed by comma; likewise for i.e. (*id est*, "that is").
For the sake of simplicity, these rules can be forgiven
if they are followed by code and not a natural sentence.

Regex match operator (`=~`) should be parentheticalized unless
(0) it acts on `$_` (i.e., the `=~` is omitted entirely), (1)
they are already parenthesized (in `if (THIS =~ /.../)`, or in an
argument list), (2) they belong in a statement modifier or a
boolean expression (so `THIS if THAT =~ /.../` is fine, though
consider `THAT !~ /.../ or THIS` or `THAT =~ /.../ or THIS`.
Also covers `(THIS) =~ /(...)/g or ...`).  But NO ternary operator
(always write `(THIS =~ /.../) ? A : B`, and NO assignment (always
write `BOOL = (THIS =~ /.../)`).

Terminate sentences in HEY! a period, please.  Write
*complete* sentences (like "HEY!  %s is a goofball.") or
algebraic symbols (like "HEY!  %s = goofball"), NOT
any form of morbid amalgamation with nothing but a mere semblance of a
sentence (like "HEY!  a path, and how a header would name it (${a}/x)").

Avoid `q(...)` and `qq(...)` unless you expect literal
quotes chars inside.  (I am allowing `q(...)` for shell
array-ish strings like `q(mv -f --)`; but in most other
cases it is too much noise.)

Prefer heredocs for multiline strings (`<<EOF`
for qq-context heredocs, `<<\EOF` for q-context).
We avoid heredoc for translatable strings since
xgettext(1) does not understand.

AVOID ok in tests.  If you must, use a VERY DESCRIPTIVE test
name or follow up with a `or diag <useful stuff like $@>`.
Always PLAN and plan as soon as `skip_all` tests are over.

In error messages, state the desireable state with
"should", "must be".

  * `` "a prefix is a letter followed by letters, digits, or `_'" ``
    is a prescriptive statement about the current state of an
    unspecified prefix.  A *valid* prefix is better, but not
    good enough.
  * `` "a prefix should be a letter followed by letters, digits, or `_'" ``
    is a normative statement about the desireable state of any
    given prefix, which correctly implies that the current specific
    prefix does not comform.

Prescriptive statements are distracting and should be avoided.

Use `for` for C-style for-loops (`for (init; step; cond)`,
`for (;;)` as infinite loop) and for variable aliasing
`for (ME) { chomp; s/RE/PL/; }`.

Using either `for` or `foreach` for array iteration
is fine; just be consistent with the surrounding code.
(Use `foreach` to play it safe. ;)

Continue arguments following a translatable string on
a new line if the line itself is already pretty long.
