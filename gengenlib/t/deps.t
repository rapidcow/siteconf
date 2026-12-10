#!perl
#
# t/deps.t - dependency graph

use utf8;
use 5.006;
use strict;
use warnings;
use Test::More tests => 174;
use FindBin;
use lib "$FindBin::Bin/lib";
use TestConsole;

use File::Temp qw( tempdir );

use RdKw::WwW::GenGenLib qw( read_deps norm_dep norm_deps subs_deps subs_dep
	escape_dep escape_deps split_dep enroot check_have );

my $dir = tempdir(CLEANUP => 1);
sub spew {
	my ($name, $text) = @_;
	open my $fh, '>:encoding(UTF-8)', "$dir/$name" or die "$name: $!";
	print $fh $text;
	close $fh or die;
	"$dir/$name";
}

# --- read_deps
{
	my $f = spew('a.html', <<'HTML');
[%
# HAVE: index.html
# NEED: skel/HTML skel/FOOT
# WANT: data/x
# NEED: more
-%]
# NEED: ignored, this is body text
HTML
	is_deeply({ read_deps($f) }, {
		HAVE => 'index.html',
		NEED => [qw( skel/HTML skel/FOOT more )],
		WANT => [qw( data/x )],
	}, 'TT2 header');

	$f = spew('b.css', "/*\n * HAVE: b.css\n * NEED: c.css\n */\n");
	is_deeply({ read_deps($f) }, { HAVE => 'b.css', NEED => ['c.css'] },
		'C comment header (several lines)');

	$f = spew('c.bin', "binary\n" . ("x\n" x 40) . "# HAVE: too-late\n");
	is_deeply({ read_deps($f) }, {}, 'no header, no peeking far down');

	{
		open my $fh, '>:raw', "$dir/e.png" or die;
		print $fh "\x89PNG\r\n\x1a\n\0\xff\xfe\n# HAVE: nope\n" x 3;
		close $fh or die;
		my @w; local $SIG{__WARN__} = sub { push @w, @_ };
		is_deeply({ read_deps("$dir/e.png") }, {}, 'binary: no header');
		is_deeply(\@w, [], '... and no warnings');
	}

	$f = spew('d', "# HAVE: a\n# HAVE: b\n");
	ok(!eval { read_deps($f); 1; }, 'two HAVEs');
	like($@, qr/ line 2: You HAVE too many/, '... too many, and on which line');
}

# --- read_deps: JUST is JUST-NEED; PATH is one name, as HAVE is
{
	my %L;
	my $f = spew('just', "# JUST: a b
# JUST-NEED: c
# JUST: d
# JUST-WANT: e
");
	is_deeply({ read_deps($f, lines => \%L) },
		{ 'JUST-NEED' => [qw( a b c d )], 'JUST-WANT' => ['e'] }, 'JUST is JUST-NEED');
	is_deeply($L{'JUST-NEED'}, [ 1, 1, 2, 3 ], '... and so are its lines');

	$f = spew('give', "[%# HAVE: \${a}/x: -%]\n[%# GIVE: y/z: -%]\nbody\n");
	is_deeply({ read_deps($f, lines => \%L) }, { HAVE => '${a}/x', GIVE => 'y/z' },
		'GIVE, on one line');
	is($L{GIVE}, 2, '... and its line');
	$f = spew('pave', "# PAVE: y/%7A\n# GIVE: y/z\n");
	is_deeply({ read_deps($f, lines => \%L) }, { PAVE => 'y/%7A', GIVE => 'y/z' },
		'PAVE and GIVE are separate fields');
	is($L{PAVE}, 1, '... and PAVE has its line');
	$f = spew('gives', "# GIVE: a b\n");
	like(eval { read_deps($f); 1; } ? '' : $@, qr/line 1: You GIVE too much/, 'GIVE of two names');
	$f = spew('gives2', "# GIVE: a\n# GIVE: b\n");
	like(eval { read_deps($f); 1; } ? '' : $@, qr/line 2: You GIVE too much/, 'two GIVEs');
	$f = spew('paves', "# PAVE: a b\n");
	like(eval { read_deps($f); 1; } ? '' : $@, qr/line 1: t[wo]o many PAVEments/, 'PAVE of two names');
	$f = spew('paves2', "# PAVE: a\n# PAVE: b\n");
	like(eval { read_deps($f); 1; } ? '' : $@, qr/line 2: t[wo]o many PAVEments/, 'two PAVEs');
}

# --- read_deps: comment characters
{
	for my $head ("REM HAVE: a\nREM NEED: b\n", "rem HAVE: a\nrem NEED: b\n",
		"\@REM HAVE: a\n\@REM NEED: b\n", ":: HAVE: a\n:: NEED: b\n",
		"' HAVE: a\n' NEED: b\n") {
		my $f = spew('rem', "\@echo off\n$head\necho hi\n");
		is_deeply({ read_deps($f) }, { HAVE => 'a', NEED => ['b'] },
			'header in ' . (split ' ', $head)[0]);
	}
	my $f = spew('remark', "REMEMBER HAVE: a\nTHEOREM NEED: b\n");
	is_deeply({ read_deps($f) }, {}, 'REM is a word');

	# New additions!
	$f = spew('page.fs', <<\Forth);
\ HAVE: page.fs

: heading ( c-addr u -- )
    ." <h1>" type ." </h1>" cr ;

: paragraph ( c-addr u -- )
    ." <p>" type ." </p>" cr ;

." <!DOCTYPE html>" cr
.\" <html lang=\"en\"><body>" cr

s" Hello, world!" heading
s" Generated using Forth." paragraph

." </body></html>" cr

bye
Forth
	is_deeply({ read_deps($f) }, { HAVE => 'page.fs' }, 'header in Forth');

	$f = spew('page.d', <<\D);
/+
 + HAVE: page.d
 +/

import std.stdio;

auto tag(T)(T name, T body, T attrs = "")
{
    return "<" ~ name ~ attrs ~ ">\n"
        ~ body ~ "\n"
        ~ "</" ~ name ~ ">";
}

void main()
{
    writeln("<!DOCTYPE html>");
    writeln(tag("html",
        tag("body",
            tag("h1", "Hello from D") ~
            tag("p", "A little test page.")),
        " lang=\"en\""));
}
D
	is_deeply({ read_deps($f) }, { HAVE => 'page.d' }, 'header in Forth');

	$f = spew('page.m4', <<\m4);
dnl HAVE: page.m4
divert(-1)
dnl Define our macros in uppercase, so that they
dnl look different from the lowercase HTML tags
dnl enough that m4 doesn't recursively expand them.
define(`H1', `<h1>$1</h1>')
define(`P', `<p>$1</p>')
define(`HTML', `<html lang="en">
<body>
$1
</body>
</html>')
divert(0)dnl
HTML(`H1(`Hello from m4')
P(`A little test page.')')
m4
	is_deeply({ read_deps($f) }, { HAVE => 'page.m4' }, 'header in m4');

	$f = spew('page.f', <<\FORTRAN);
! HAVE: page.f

      PROGRAM PAGE
      IMPLICIT NONE

      PRINT '(A)', '<!DOCTYPE html>'
      PRINT '(A)', '<html lang="en"><body>'
      PRINT '(A)', TAG('h1', 'Hello from Fortran')
      PRINT '(A)', TAG('p', 'A little test page.')
      PRINT '(A)', '</body></html>'

      CONTAINS

      FUNCTION TAG(NAME, BODY) RESULT(HTML)
      CHARACTER(*) :: NAME, BODY
      CHARACTER(2*LEN(NAME)+LEN(BODY)+5) :: HTML

      HTML = '<' // NAME // '>' // BODY // '</' // NAME // '>'
      END FUNCTION

      END PROGRAM
FORTRAN
	is_deeply({ read_deps($f) }, { HAVE => 'page.f' }, 'header in Fortran (free-form)');

	$f = spew('PAGE.BAS', join '', map { "$_\015\012" }
		'10 REM HAVE: PAGE.BAS',
		'20 PRINT "<!DOCTYPE html>"',
		'30 PRINT "<html lang=";CHR$(34);"en";CHR$(34);"><body>"',
		'40 T$="h1": B$="Hello from BASIC": GOSUB 80',
		'50 T$="p": B$="A little test page.": GOSUB 80',
		'60 PRINT "</body></html>"',
		'70 END',
		'80 PRINT "<";T$;">";B$;"</";T$;">"',
		'90 RETURN',
	);
	is_deeply({ read_deps($f) }, { HAVE => 'PAGE.BAS' }, 'header in BASIC (numbered lines)');

	$f = spew('page.apl', <<\APL);
⍝ HAVE: page.apl
⍝ Run with GNU APL: apl --noSV --silent --noCIN --noCONT --OFF -f page.apl

∇ Z←NAME TAG BODY
  Z←'<',NAME,'>',BODY,'</',NAME,'>'
∇

⎕←'<!DOCTYPE html>'
⎕←'<html lang="en"><body>'
⎕←'h1' TAG 'Hello from APL'
⎕←'p' TAG 'A little test page.'
⍞←'</body></html>'
)OFF
APL
	is_deeply({ read_deps($f) }, { HAVE => 'page.apl' }, 'header in APL');

	$f = spew('page.ijs', <<\J);
NB. HAVE: page.ijs

tag =: 4 : 0
    '<',x,'>',y,'</',x,'>'
)

echo '<!DOCTYPE html>'
echo '<html lang="en"><body>'
echo 'h1' tag 'Hello from J'
echo 'p' tag 'A little test page.'
echo '</body></html>'

exit 0
J
	is_deeply({ read_deps($f) }, { HAVE => 'page.ijs' }, 'header in J');

	$f = spew('page.lol', <<\LOL);
BTW I HAVE: page.lol
BTW I DONT-HAVE: page.html :(
BTW I JUST-NEED: your-SOUL :)

HAI 1.2
    HOW IZ I TAG YR NAME AN YR BODY
        FOUND YR SMOOSH "<" AN NAME AN ">" AN BODY AN "</" AN NAME AN ">" MKAY
    IF U SAY SO

    VISIBLE "<!DOCTYPE html>"
    VISIBLE "<html lang=:"en:"><body>"
    VISIBLE I IZ TAG YR "h1" AN YR "Hello from LOLCODE" MKAY
    VISIBLE I IZ TAG YR "p" AN YR "A little test page." MKAY
    VISIBLE "</body></html>"
KTHXBYE
LOL
	is_deeply({ read_deps($f) }, { HAVE => 'page.lol', 'JUST-NEED' => [ 'your-SOUL' ] }, 'header in LOLCODE');

	$f = spew('page.vim', <<\vim);
"     ME HAVE: page.vim
"     ME NEED: /usr/bin/vim
" RUN ME WITH: vim -N -n -es -u NONE -i NONE -S page.vim

function! Tag(name, body)
    return '<' . a:name . '>' . a:body . '</' . a:name . '>'
endfunction

call writefile([
    \ '<!DOCTYPE html>',
    \ '<html lang="en"><body>',
    \ Tag('h1', 'Hello from Vimscript'),
    \ Tag('p', 'A little test page.'),
    \ '</body></html>'
    \ ], empty($TARGET) ? 'page.html' : $TARGET)

qa!
vim
	is_deeply({ read_deps($f) }, { HAVE => 'page.vim', 'NEED' => [ '/usr/bin/vim' ] }, 'header in LOLCODE');

	# *roff comments are covered under Vimscript's
	# comment-character.
	#
	# I am going to hard-code $0 so tests don't fail
	# because we got relocated to somewhere weird....
	$f = spew('main.ms', <<\roff);
.\" HAVE: main.ms

.TL
Hello from troff!
.AU
t/deps.t
.AB
A little test document demonstrating the Unix
typesetting system.
.AE
.SH
Introduction
.PP
This document is written in the roff typesetting
language using the ms macro package.
You can compile it with the following command:
.RS
.LP
.nf
\fB$ groff \-ms \-Tpdf \fImain\fB.ms > \fImain\fB.pdf\fP
.fi
.RE
.PP
Replace \fImain\fP with the name of this document.
roff
	is_deeply({ read_deps($f) }, { HAVE => 'main.ms' }, 'header in roff');

	$f = spew('page.cob', <<\COBOL);
      *>* HAVE: page.cob

       IDENTIFICATION DIVISION.
       PROGRAM-ID. PAGE.

       DATA DIVISION.
       WORKING-STORAGE SECTION.
       01 TAG-NAME PIC X(16).
       01 TAG-BODY PIC X(128).

       PROCEDURE DIVISION.
           DISPLAY '<!DOCTYPE html>'
           DISPLAY '<html lang="en"><body>'

           MOVE 'h1' TO TAG-NAME
           MOVE 'Hello from COBOL' TO TAG-BODY
           PERFORM PRINT-TAG

           MOVE 'p' TO TAG-NAME
           MOVE 'A little test page.' TO TAG-BODY
           PERFORM PRINT-TAG

           DISPLAY '</body></html>'
           STOP RUN.

       PRINT-TAG.
           DISPLAY '<' FUNCTION TRIM(TAG-NAME) '>'
               FUNCTION TRIM(TAG-BODY)
               '</' FUNCTION TRIM(TAG-NAME) '>'.
COBOL

	is_deeply({ read_deps($f) }, { HAVE => 'page.cob' }, 'header in COBOL (via *)');
}

# --- read_deps: other people's fields, and what a name is
{
	my $f = spew('use', "# HAVE: a\n# USE: Template\n# NEED-ONLY: x\n# vim: ft=perl\n# NEED: b\nbody\n");
	is_deeply({ read_deps($f) }, { HAVE => 'a', NEED => ['b'] },
		'fields not ours do not end the header');
	$f = spew('copy', "# Copyright: me\n\n# HAVE: a\n");
	is_deeply({ read_deps($f) }, { HAVE => 'a' }, '... nor do they begin it');
	$f = spew('case', "# Have: a\n# need: b\n# NEED: c\n");
	is_deeply({ read_deps($f) }, { NEED => ['c'] }, 'our fields are in capitals');
	$f = spew('blank', "#\tHAVE\t:\ta\n#   NEED :\tb\tc  d\n");
	is_deeply({ read_deps($f) }, { HAVE => 'a', NEED => [qw( b c d )] },
		'blanks: any number, either kind, before and after the colon');
	$f = spew('nbsp', "# HAVE: non\x{a0}break\n# NEED: ideo\x{3000}graphic x\x{c}y\n");
	is_deeply({ read_deps($f) }, { HAVE => "non\x{a0}break",
		NEED => [ "ideo\x{3000}graphic", "x\x{c}y" ] },
		'names split at blanks only');
	$f = spew('crlf', "# HAVE: a\r\n# NEED: b c\r\n");
	is_deeply({ read_deps($f) }, { HAVE => 'a', NEED => [qw( b c )] }, 'CRLF');
	$f = spew('later', "[% # NEED: a.html  -- why b\n");
	is_deeply({ read_deps($f) }, { NEED => [qw( a.html -- why b )] },
		'the first comment that works is the one');
	$f = spew('code', "x = 1  # NEED: a.html\n");
	is_deeply({ read_deps($f) }, {}, 'a comment after code is not a header line');
	$f = spew('modeline', "<!-- NEED: to-get-some-sleep: -->\n"
		. "/*** WANT: evil\${U+0020}file: ***/\n"
		. "[%# HAVE: \${a}/abc :  # ... but I secretly HAVE: NOTHING >:) -%]\n");
	is_deeply({ read_deps($f) }, { NEED => ['to-get-some-sleep'],
		WANT => ['evil${U+0020}file'], HAVE => '${a}/abc' },
		'a colon ends the names, touching or not: block comments');
	$f = spew('colons', "# NEED: a:b c\n# NEED: :d\n# WANT:: e\n# HAVE: x : y z\n# NEED: f\n");
	is_deeply({ read_deps($f) }, { NEED => [qw( a f )], HAVE => 'x' },
		'... the first colon, and only for that line');
	$f = spew('theorem', "theorem NEED: a\n");
	is_deeply({ read_deps($f) }, {}, 'REM, still a word after anything');
	$f = spew('nospace', "#HAVE: a\n");
	is_deeply({ read_deps($f) }, {}, 'a blank is still necessary');
	$f = spew('far', ("# x: y\n" x 40) . "# HAVE: a\n");
	is_deeply({ read_deps($f) }, {}, 'no peeking far down past fields either');
}

# --- read_deps: sniff
{
	my $f = spew('sniff32', ("x\n" x 31) . "# HAVE: a\n");
	is_deeply({ read_deps($f) }, { HAVE => 'a' }, 'sniff: a header may begin on line 32');
	$f = spew('sniff33', ("x\n" x 32) . "# HAVE: a\n");
	is_deeply({ read_deps($f) }, {}, '... but not on line 33');
	$f = spew('sniff4', ("x\n" x 3) . "# HAVE: a\n");
	is_deeply({ read_deps($f, sniff => 3) }, { HAVE => 'a' }, 'sniff => 3: line 4');
	$f = spew('sniff5', ("x\n" x 4) . "# HAVE: a\n");
	is_deeply({ read_deps($f, sniff => 3) }, {}, '... but not line 5');
	$f = spew('sniff0', ("x\n" x 100) . "# HAVE: a\n");
	is_deeply({ read_deps($f, sniff => 0) }, { HAVE => 'a' }, 'sniff => 0: no limit');
	$f = spew('sniff-long', ("x\n" x 3) . "# HAVE: a\n" . ("# NEED: b\n" x 10));
	is_deeply({ read_deps($f, sniff => 3) }, { HAVE => 'a', NEED => [('b') x 10] },
		'a header that has begun is read to its end');
}

# --- read_deps: strings
{
	my $f = spew('s', "# HAVE: \${\"a b\"}\n# NEED: x \${\"p: q # r\"}/y z : w\n# WANT: \${\"open\n");
	my %d = read_deps($f);
	is_deeply(\%d, { HAVE => '${"a b"}', NEED => [ 'x', '${"p: q # r"}/y', 'z' ],
		WANT => ['${"open'] }, 'a string may have blanks, a colon and a #');
	is_deeply([ norm_deps(@{ $d{NEED} }) ],
		[ 'x', 'p${U+003A}${U+0020}q${U+0020}${U+0023}${U+0020}r/y', 'z' ], '... and is normalized to the output of escape_deps');
}

# --- norm_deps
is(norm_deps('$a/x'), '${a}/x', 'demarcating works');
is(norm_deps('${a}/x'), '${a}/x', 'idempotence');
is(norm_deps('${A}/${a}//x/./y'), '${a}//x/./y', '${A}/ dropped, no path normalization');
is(norm_deps('$A'), '', 'project root');
is(norm_deps('$B/$b/z'), '${B}/${b}/z', 'more than once');
is(norm_deps('$A//surprise'), '/surprise', 'lazy strip');

# --- norm_deps: malformed
ok(!eval { norm_deps('a$', { strict => 1 }); 1; }, 'trailing $ croaks');
like($@, qr/trailing/, '... reports the error');
ok(!eval { norm_deps('${a', { strict => 1 }); 1; }, 'unterminated ${ croaks');
like($@, qr/unterminated/, '... reports the error');
is(norm_deps('a$', { strict => 0 }), 'a${$}', 'trailing $ replaced');
is(norm_deps('${a/b', { strict => 0 }), '${$}{a/b', 'unterminated ${ replaced');
is(norm_deps('$$', { strict => 0 }), '${$}', '$$ is fine');
ok(!eval { norm_deps('a${}b', { strict => 1 }); 1; }, 'empty ${} croaks');
ok(!eval { norm_deps('a$}b', { strict => 1 }); 1; }, '$ before } croaks');
is(norm_deps('a${}b'), 'a${$}{}b', 'empty ${} replaced');
is(norm_deps('a$}b'), 'a${$}}b', '$ before } replaced');
is(norm_deps(norm_deps('${}$}$')), norm_deps('${}$}$'), 'replacement is idempotent');
ok(!eval { norm_deps('x$.y', { strict => 1 }); 1; }, '$ before a non-word croaks');
like($@, qr/stray/, '... reports the error');
is(norm_deps('${a-b}', { strict => 1 }), '${a-b}', 'anything goes inside braces');
is(norm_deps('x$.y'), 'x${$}.y', '$ before a non-word replaced');
is(norm_deps('$_/${a1}/$9', { strict => 1 }), '${_}/${a1}/${9}', 'word characters are names');

# --- norm_deps: pass-through
{
	for my $spec ('a$', '${a/b', 'a${}b', 'a$}b', 'x$.y', '$@') {
		is(norm_deps($spec, { pass_thru => 1 }), $spec,
			"pass through $spec");
		is(norm_deps($spec, { strict => 0, pass_thru => 1 }), $spec,
			"explicitly lenient pass through $spec");
		for my $pass_thru (0, 1) {
			ok(!eval { norm_deps($spec, { strict => 1, pass_thru => $pass_thru }); 1; },
				"strict rejects $spec with pass_thru=$pass_thru");
		}
	}
	is(norm_deps('$@', { pass_thru => 0 }), '${$}@', 'disabled pass-through escapes');
	is(norm_deps('$A/$@/$b/$$/${unknown}', { pass_thru => 1 }),
		'$@/${b}/${$}/${unknown}', 'recognized syntax still normalized');
	is(norm_deps('$a', { strict => 1, pass_thru => 1 }), '${a}',
		'valid input accepts both options');
	is_deeply([norm_deps('$@', '$A/$b', 'a$', { pass_thru => 1 })],
		['$@', '${b}', 'a$'], 'pass-through in list context');
	is(scalar norm_deps('$@', '$b', { pass_thru => 1 }), '$@',
		'scalar context still returns first spec');
	is(norm_dep('$@/$a', pass_thru => 1), '$@/${a}', 'singular wrapper forwards option');
	is(norm_deps(norm_deps('$@/$a/$$/a$', { pass_thru => 1 }), { pass_thru => 1 }),
		'$@/${a}/${$}/a$', 'pass-through normalization is idempotent');
	is(subs_deps({ a => 'v' }, '$@/$a/a$', { pass_thru => 1 }), '$@/v/a$',
		'substitution continues after preserved syntax');
	is(subs_deps({ a => '.' }, '$@/$a/x', { pass_thru => 1 }), '$@/x',
		'substitution tracks path segments after preserved syntax');
	is(subs_deps({ a => 'v' }, '${}/$a/$}', { pass_thru => 1 }), '${}/v/$}',
		'substitution continues after empty braces');
}

# --- subst_deps
is(subs_deps({ a => '.' }, '${a}/x'), 'x', 'useless dot dropped');
is(subs_deps({ a => '.' }, '${A}/${a}/x'), 'x', '${A} not consulted');
is(subs_deps({ a => 'site' }, '${a}/x'), 'site/x', 'not useless ${a} is expanded');
is(subs_deps({ a => 'site' }, '${a}/Main$$Inner.class'), 'site/Main$Inner.class', 'double dollar sign preserved');
is(subs_deps({ stuff => '.' }, 'good-${stuff}/times.html'), 'good-./times.html', 'dot in the middle of a segment kept');
is(subs_deps({ a => '.' }, 'x/${a}/y'), 'x/y', 'useless dot dropped mid-path');
is(subs_deps({}, 'a${}b$}c$'), 'a${}b$}c$', 'malformed is literal, not a variable');
is(subs_deps({ 'www/title' => 't' }, '${www.title}/x'), 't/x',
	'a dot in a variable is a slash in the name looked up');
is(subs_deps({ 'www/title' => 't' }, '${www/title}/x'), 't/x', '... as is a slash');

# a whole directory is planted like enroot does; anything else is just text
is(subs_deps({ B => 'build/' }, '$B/abc'), 'build/abc', 'directory keeps one trailing slash');
is(subs_deps({ B => 'build//' }, '$B/abc'), 'build//abc', '... only one is the separator');
is(subs_deps({ R => '/' }, '${R}/x'), '/x', 'root directory');
is(subs_deps({ name => 'foo/' }, 'var-${name}/abc'), 'var-foo//abc', 'not a whole segment: plain text');
is(subs_deps({ B => 'build', p => '.' }, '$B/$p'), 'build/.', 'a dot is not special outside a directory');
is(subs_deps({ a => '.' }, '${a}'), '.', '... and not at the very end');
is(subs_deps({ a => '.' }, '${a}/${a}/z'), 'z', 'directories that are the current one vanish');
{
	my @bad;
	for my $B ('', '.', '/', 'build', 'build/', 'build//', '/abs', 'a/b', './x') {
		for my $p ('', 'x', 'x/', './x', '../x', '/x', '//x', '.', 'a b') {
			my $want = enroot($B) . $p;
			my $got = subs_deps({ B => $B, p => $p }, '${B}/${p}');
			push @bad, "B=`$B' p=`$p': $got, not $want" unless $got eq $want;
		}
	}
	is_deeply(\@bad, [], '${B}/${p} is enroot($B) . $p, no backtracking');
}
is(subs_deps({ a => 'v' }, 'x$a$'), 'xv$', 'bare letter and trailing dollar');

# --- escape_dep: a literal name, read as that name and nothing else
{
	is(escape_dep('a$b'), 'a${$}b', 'escape_dep: a $ is ${$}');
	is_deeply([ escape_deps('$x', 'y') ], [ '${$}x', 'y' ], 'escape_deps: each');
	my @bad;
	for my $name ('$', '$$', '${a}/x', '$a/x', '${A}/x', '$A', '${', '}$', 'x/${$}/y', '${B}/${b}/z') {
		my $spec = escape_dep($name);
		my $back = subs_dep({ a => 'NO', A => 'NO', B => 'NO', b => 'NO' }, $spec, strict => 1);
		my ($root) = split_dep($spec);
		push @bad, "$name: $back, root `$root'" if $back ne $name or length $root;
	}
	is_deeply(\@bad, [], '... whatever the definitions, with no root');
	is(subs_dep(undef, escape_dep('a$b/$c')), 'a$b/$c', 'subs_dep without definitions undoes it');
	is(subs_dep(undef, '${x}/y'), 'y', '... and a variable is empty, as ever');
	is(escape_dep('plain/name'), 'plain/name', 'nothing to escape, nothing escaped');
}

# --- ${U+hex}: a character by its code point, and what escape_dep
# represents with it
{
	is(escape_dep("a b\tc"), 'a${U+0020}b${U+0009}c', 'a blank is its code point');
	is(escape_dep("r\x{e9}sum\x{e9}"), 'r${U+00E9}sum${U+00E9}', '... and so is what is not ASCII');
	is(escape_dep("\x{1F600}"), '${U+1F600}', '... of as many digits as it takes');
	is(escape_dep('{}!~'), '${U+007B}${U+007D}${U+0021}${U+007E}', '... and so is other printable ASCII');
	is(escape_dep("r\x{e9}\x{1F600}", unicode => 1), "r\x{e9}\x{1F600}", 'unicode => 1: as it is');
	{
		no warnings 'utf8';
		is(escape_dep("\x{7f}\x{85}\x{d800}\x{2028}\x{2029}", unicode => 1),
			'${U+007F}${U+0085}${U+D800}${U+2028}${U+2029}',
			'... but for controls, surrogates and line breaks');
	}
	is(escape_dep("\x{a0}\x{3000}", unicode => 1), '${U+00A0}${U+3000}', '... and white space');
	is(escape_dep("\x{a0}\x{3000}\x{2028} \t", unicode => 1, unicode_space => 1),
		"\x{a0}\x{3000}" . '${U+2028}${U+0020}${U+0009}',
		'unicode_space => 1: white space too, but no blank or line break');
	is_deeply([ escape_deps("\x{e9}", "\x{a0}", { unicode => 1 }) ], [ "\x{e9}", '${U+00A0}' ],
		'escape_deps: options last');

	is(norm_dep('${u+e9}${U+0000041}'), '${U+00E9}${U+0041}', 'norm_dep: in capitals, of 4 digits or more');
	is(subs_dep(undef, '${U+0024}{a}${u+20}'), '${a} ', 'subs_dep: the character, and only that');
	is(subs_dep({ a => 's' }, '${U+002E}${U+002E}/${a}/x'), '../s/x', '${U+002E}${U+002E}/ is ../');
	is(subs_dep({ a => 's' }, '${U+002F}${a}/x'), '/s/x', '${U+002F} is a slash, before a directory too');
	is_deeply([ split_dep('${U+0041}/x') ], [ '', '${U+0041}/x' ], 'split_dep: no root');
	is_deeply([ split_dep('${a}/${U+0041}/x') ], [ '${a}', '${U+0041}/x' ], '... after one either');
	for my $bad ('${U+100000000}', '${U+}', '${U+123456789}', '${U+x}', '${u+-1}') {
		ok(!defined eval { norm_dep("x$bad", strict => 1) } && $@ =~ /bad rune: /,
			"strict: no code point: $bad");
	}
	# Beyond Unicode (past U+10FFFF) is still a code point, as long
	# as it fits an unsigned 32-bit int (up to U+FFFFFFFF) -- we are
	# not validating Unicode here, just parsing an escape.
	is(norm_dep('${U+110000}'), '${U+110000}', 'not Unicode, but still a code point: unchanged');
	is(norm_dep('${U+FFFFFFFF}'), '${U+FFFFFFFF}', '... up to the top of an unsigned 32-bit int');
	is(norm_dep('${U+110000}', pass_thru => 1), '${U+110000}', 'pass_thru: still recognized, unchanged all the same');
	is(subs_dep(undef, '${U+110000}'), chr(0x110000), '... and so subs_dep gives back the character itself');
	require RdKw::WwW::GenGenLib;
	ok(!RdKw::WwW::GenGenLib::follow_ok({ a => 's' }, '${a}/${U+002E}${U+002E}/${U+002E}${U+002E}/etc'),
		'follow_ok: a climb by code point is a climb');
	ok(!RdKw::WwW::GenGenLib::follow_ok({}, '${U+002F}etc'), '... and so is the root');

	# Through a header, which is split at blanks: what is escaped is
	# one name, and that name
	my @c = (' ', "\t", "\x{a0}", "\x{2028}", "\x{85}", "\x{1F600}", "\x{e9}",
		'{', '}', '$', '/', 'a', '${a}', "\x{7f}", "\x{3000}", 'U+', '#',
		':', '-->', ';', '*', '"', "'", '\\', '%', '=', '`');
	my @bad;
	srand 42;
	for (1 .. 2000) {
		my $name = join '', map { $c[rand @c] } 0 .. rand 6;
		for my $opt ({}, { unicode => 1 }, { unicode => 1, unicode_space => 1 }) {
			spew('esc', "# NEED: " . escape_dep($name, %$opt) . "\n");
			my %I = read_deps("$dir/esc");
			my @n = @{ $I{NEED} || [] };
			my $back = @n == 1 && subs_dep({ a => 'NO' }, $n[0], strict => 1);
			push @bad, sprintf('%vX', $name) if !defined $back || $back ne $name;
		}
	}
	is_deeply(\@bad, [], 'escape_dep, read_deps, subs_dep: the name, whatever is in it');
	is(escape_dep('a-b_c.d/e+f@2x'), 'a-b_c.d/e+f@2x', 'escape_dep: a plain name, as it is');
	is(escape_dep(q{;#:%"'*?[]\\=~,}), join('', map { sprintf '${U+%04X}', ord }
		split //, q{;#:%"'*?[]\\=~,}), '... metacharacters, by code point');
}

# --- flat options for missing files
is_deeply({ read_deps("$dir/missing", forgive_missing => 1, prog => 'deps-test') },
	{}, 'read_deps: missing file forgiven');
ok(!eval { read_deps("$dir/missing", forgive_missing => 0, prog => 'deps-test'); 1; },
	'read_deps: missing file refused');
like($@, qr/^deps-test:/, 'read_deps: chosen prefix');

# --- check_have: HAVE names the source, after expansion
{
	my %D = ( a => 'html', sub => 'blog' );
	# Use to OS-native paths (namely, DOS uses \.)
	my $xpath = File::Spec->canonpath('html/x.html');
	my $ypath = File::Spec->canonpath('html/y.html');
	is(check_have(\%D, 'html/x.html', '${a}/x.html'),
		$xpath, 'check_have returns the expanded HAVE');
	is(check_have(\%D, './html//blog/x.html', '${A}/${a}/${sub}/x.html'),
		File::Spec->canonpath('html/blog/x.html'),
		'check_have compares canonical paths, with ${A} as .');
	like(eval { check_have(\%D, 'html/x.html', undef); 1; } ? '' : $@,
		qr/html\/x\.html.*missing HAVE/, 'check_have: no HAVE');
	# "aka" is the canonicalized path, so we'll
	# need to compare it to OS-native paths too.
	like(eval { check_have(\%D, 'html/y.html', '${a}/x.html'); 1; } ? '' : $@,
		qr/You HAVE .*\(aka .*\Q$xpath\E.*\),\n.*but I got .*\Q$ypath\E/,
		'check_have: another file, with its expansion');
	like(eval { check_have(\%D, 'html/x.html', '${nope}/x.html'); 1; } ? '' : $@,
		qr/bad substitution: \$\{nope\}/, 'check_have: an undefined variable');
	like(eval { check_have(\%D, 'x', 'y', prog => 'me'); 1; } ? '' : $@,
		qr/\Ame: /, 'check_have: prog prefixes the error');
}
