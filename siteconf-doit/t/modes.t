#!perl
#
# t/modes.t - recipes in dodo.py by -Smode, -Sarg_prefix and -Sno_chdir,
# and doit running them

use strict;
use warnings;
use Test::More tests => 45;

use Cwd qw( getcwd );
use File::Spec;
use File::Temp qw( tempdir );
use RdKw::WwW::SiteConf::Builder::Doit;

use FindBin;
use lib "$FindBin::Bin/lib";
use Tools qw( doit_cmd );

my $backend = 'RdKw::WwW::SiteConf::Builder::Doit';
my $doit = doit_cmd();
my @recipe = ([ text => "cd -- " ], [ word => '.' ], [ text => ' && cd sub && cp ' ],
	[ word => 'source $' ], [ text => ' ' ], [ word => '../target' ]);
my $plan = { prog => 'test', dirs => [], order => ['target'],
	goals => [ { name => 'all', files => ['target'] } ],
	node => { target => { bpath => 'target', deps => [], recipe => [ \@recipe ] } },
	clean => [ { name => 'sweep', files => [ qw( missing sub target ) ] } ] };
my $cwd = getcwd();
chdir tempdir(CLEANUP => 1) or die $!;
mkdir 'sub' or die $!;
open my $src, '>', 'sub/source $' or die $!;
print $src "data";
close $src or die $!;
my $installed = system("$doit --version >" . File::Spec->devnull . " 2>&1") == 0;
for my $mode (qw( exec cmdline prefix )) {
	$plan->{opt} = $mode eq 'prefix' ? { mode => 'cmdline', arg_prefix => 'saved' } : { mode => $mode };
	$recipe[2]->[1] = ' && cd sub && set -- changed; cp ' if $mode eq 'prefix';
	my ($file) = $backend->emit($plan, "$mode.py");
	my $text = $file->[1];
	if ($mode eq 'exec') {
		like($text, qr/\['cp', 'source \$', '\.\.\/target'\], '\.\/sub'/, 'direct argv and cwd');
	} elsif ($mode eq 'prefix') {
		like($text, qr/saved2=\$\{2\}; shift 2; set -- changed; cp "\$\{saved1\}"/, 'save arguments and shift');
	} else {
		like($text, qr/cp "\$\{1\}" "\$\{2\}".*'sh', 'source \$'.*'\.\/sub'/,
			'shell positional args and argv zero');
	}
	SKIP: {
		skip 'no doit', 2 unless $installed;
		open my $fh, '>', $file->[0] or die $!;
		print $fh $text;
		close $fh or die $!;
		is(system($doit, '-f', $file->[0]), 0, "build in $mode");
		is(-s 'target', 4, 'copied');
		unlink 'target' or die $! unless $mode eq 'prefix';
	}
}
SKIP: {
	skip 'no doit', 3 unless $installed;
	my $out = `$doit run -f prefix.py sweep 2>&1`;
	isnt($?, 0, 'sweep fails for a directory');
	like($out, qr/W: 'sub':/, 'warning names failed path');
	ok(!-e 'target', 'sweep continued after error');
}
@recipe = ([ text => 'cat ' ], [ word => 'input file' ], [ text => ' > target' ]);
$plan->{opt} = { mode => 'exec' };
my ($fallback) = $backend->emit($plan, 'dodo.py');
my $sh = RdKw::WwW::SiteConf::Builder::default_sh();
like($fallback->[1], qr{\['\Q$sh\E', '-c', .* > target', 'sh'\]}, 'exec fallback keeps textual quoting');
$plan->{opt} = { mode => 'exec', sh => " /usr/bin/env sh\t" };
like(($backend->emit($plan, 'dodo.py'))[0]->[1], qr{\['/usr/bin/env', 'sh', '-c', .* > target', 'sh'\]},
	'-Ssh: the shell, as words');
$plan->{opt} = { sh => ' ' };
like(eval { $backend->emit($plan, 'dodo.py'); '' } || $@, qr/^E: -Ssh: no command to run$/m,
	'... and not blanks alone');
$plan->{opt} = { mode => 'exec' };
@recipe = ([ text => 'cd -- ' ], [ word => 'space dir' ], [ text => '/sub && cat input > target' ]);
for my $mode (qw( shell exec cmdline )) {
	$plan->{opt} = { mode => $mode };
	my ($out) = $backend->emit($plan, 'dodo.py');
	like($out->[1], qr/'cat input > target', 'sh'\], 'space dir\/sub'/, "cwd for redirection in $mode");
	$plan->{opt}->{no_chdir} = undef;
	($out) = $backend->emit($plan, 'dodo.py');
	like($out->[1], qr/'-c', '.*cd -- .*cat input > target'.*\], None/, "explicit cd in $mode");
}
$plan->{opt} = { mode => 'exec' };
for my $case (
	[ 'cd a || exit $$? ; cp x y', qr/\['cp', 'x', 'y'\], 'a'/ ],
	[ 'cd a || exit ; cd b || exit', qr/'-c', ':', 'sh'\], 'a\/b'/ ],
	[ 'cd a && cd b || exit; cp x y', qr/\['cp', 'x', 'y'\], 'a\/b'/ ],
	[ 'cd -L -- a && cd -P b/.. || exit; cp x y', qr/\['cp', 'x', 'y'\], \[\('L', 'a'\), \('P', 'b\/\.\.'\)\]/ ],
	[ 'cd link && cd .. || exit; cp x y', qr/\['cp', 'x', 'y'\], \[\('L', 'link'\), \('L', '\.\.'\)\]/ ],
	[ 'cd link && cd -L .. || exit; cp x y', qr/\['cp', 'x', 'y'\], \[\('L', 'link'\), \('L', '\.\.'\)\]/ ],
	[ 'cd a || exit 0; cp x y', qr/'-c', 'cd a \|\| exit 0; cp x y', 'sh'\], None/ ],
	[ '{ cd a || exit; }', qr/'-c', '\{ cd a \|\| exit; \}', 'sh'\], None/ ],
) {
	@recipe = ([ text => $case->[0] ]);
	my ($out) = $backend->emit($plan, 'dodo.py');
	like($out->[1], $case->[1], $case->[0]);
}
@recipe = ([ text => 'cd link && cd -L .. && touch marker' ]);
my ($explicit) = $backend->emit({ %$plan, opt => { no_chdir => 1 } }, 'dodo.py');
like($explicit->[1], qr/cd link && cd -L \.\. && touch marker/, 'no_chdir leaves logical cd to sh');
SKIP: {
	skip 'no doit', 4 unless $installed;
	for my $case ([ 'missing', 0 ], [ 'created', 1 ]) {
		my ($dir, $create) = @$case;
		my @lines = ([ [ text => "cd $dir/.. && touch marker-$dir" ] ]);
		unshift @lines, [ [ text => "mkdir $dir" ] ] if $create;
		local $plan->{node}->{target}->{recipe} = \@lines;
		my ($file) = $backend->emit($plan, "$dir.py");
		open my $fh, '>', $file->[0] or die $!;
		print $fh $file->[1];
		close $fh or die $!;
		my $out = `$doit -f $dir.py -a 2>&1`;
		is($? == 0 ? 1 : 0, $create, "check $dir/.. when the action runs") or diag $out;
		is(-f "marker-$dir" ? 1 : 0, $create, "run touch only if $dir exists");
	}
}
SKIP: {
	skip 'no doit', 8 unless $installed;
	mkdir 'sub/nested' or die $!;
	skip "cannot create directory symlink: " . ($@ || $!), 8
		unless eval { symlink('sub/nested', 'link') };
	for my $case (
		[ default => 'cd link && cd ..', '.' ],
		[ L => 'cd -L link/..', '.' ],
		[ P => 'cd link && cd -P ..', 'sub' ],
		[ mixed => 'cd -P link && cd -L ..', 'sub' ],
	) {
		my ($flag, $cd, $dir) = @$case;
		@recipe = ([ text => "$cd || exit; touch marker-$flag" ]);
		my ($file) = $backend->emit($plan, "link_$flag.py");
		open my $fh, '>', $file->[0] or die $!;
		print $fh $file->[1];
		close $fh or die $!;
		is(system($doit, '-f', $file->[0], '-a'), 0, "run $cd through symlink");
		is(-f "$dir/marker-$flag" ? 1 : 0, 1, "$cd reached $dir through link");
	}
}
@recipe = ([ text => 'set -- changed; cat ' ], [ word => 'source $' ]);
for my $opt ({}, { arg_prefix => undef }) {
	$plan->{opt} = { mode => 'cmdline', %$opt };
	my ($out) = $backend->emit($plan, 'dodo.py');
	like($out->[1], qr/arg1=\$\{1\}; shift 1; set -- changed; cat "\$\{arg1\}"/,
		'default prefix survives set --');
}
$plan->{opt} = { mode => 'cmdline', arg_prefix => '' };
my ($unsaved) = $backend->emit($plan, 'dodo.py');
like($unsaved->[1], qr/'-c', 'set -- changed; cat "\$\{1\}"', 'sh', 'source \$'/,
	'explicit empty prefix leaves arguments positional, without saving or shifting');
chdir $cwd or die $!;
