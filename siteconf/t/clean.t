#!perl
#
# t/clean.t - -Sclean: the name(s) of the cleaning rules

use strict;
use warnings;
use Test::More tests => 55;

use File::Path qw( make_path );
use File::Spec;
use File::Temp qw( tempdir );
# Pin LANGUAGE to C so gettext does not translate the messages matched below.
BEGIN { $ENV{LANGUAGE} = 'C'; }
use RdKw::WwW::GenGenLib qw( write_make );
use RdKw::WwW::SiteConf;
use RdKw::WwW::SiteConf::Builder ();
use RdKw::WwW::SiteConf::Builder::Make;

# A project with the goals `all' (a.css, d/b.css) and `small' (a.css).
sub project {
	my ($manifest, %D) = @_;
	my $dir = tempdir(CLEANUP => 1);
	make_path("$dir/html/d", "$dir/MY");
	for my $f (qw( x html/a.css html/d/b.css )) {
		open my $fh, '>', "$dir/$f" or die; close $fh;
	}
	open my $fh, '>', "$dir/Makefile.in" or die;
	print $fh "a.css d/b.css: \${A}/x\n\tcp \${a}/\${\@} \${B}/\${b}/\${\@}\n";
	close $fh or die;
	open $fh, '>', "$dir/MANIFEST" or die;
	print $fh $manifest;
	close $fh or die;
	write_make("$dir/MY/config.mk", { A => '.', B => '.', a => 'html', b => 'site', c => 'site',
		R => "$dir/Makefile.in", F => "$dir/MANIFEST", e => '.ok', %D }, prog => 'test');
	$dir;
}
my $manifest = "MAKE all\n\tNEED a.css\n\tNEED d/b.css\nMAKE small\n\tNEED a.css\n";
# The options of the generator, if any, follow the project.
# plan_of selects every goal of the manifest:
# without -t, only the first is selected.
sub plan_of
{
	my $dir = shift;
	open my $fh, '<', "$dir/MANIFEST" or die;
	my @goal = do { local $/; <$fh>; } =~ /^MAKE (\S+)/mg;
	RdKw::WwW::SiteConf->new(B => $dir, quiet => 1, goals => \@goal, S => { @_ })->plan;
}
# The files to clean are host paths.
sub host { map { File::Spec->canonpath($_) } @_; }
sub names { join ' ', map { $_->{name} } @{ $_[0]->{clean} } }
sub makefile { $_[0]->{prog} = "test"; RdKw::WwW::SiteConf::Builder::Make->_text($_[0]); }

# --- no -Sclean, no rule; -Sclean alone, or empty, is that default
{
	is(names(plan_of(project($manifest))), '', 'none unless asked for');
	ok(eval { plan_of(project("MAKE clean\n\tNEED a.css\n")); 1; }, 'and then clean is no reserved name') or diag $@;
	is(names(plan_of(project($manifest), clean => undef)), '', '-Sclean alone: none');
	my $plan = plan_of(project($manifest), clean => 'clean');
	my $mk = makefile($plan);
	like($mk, qr/^\.PHONY: all small clean$/m, '-Sclean=clean: phony');
	like($mk, qr!^clean:\n\trm -f -- site/a\.css site/d/b\.css\n!m, '... removes all, not the markers');
	is(names(plan_of(project($manifest), clean => '')), '', '-Sclean=: none, too');
}

# --- a name
{
	my $plan = plan_of(project($manifest), clean => 'distclean');
	is(names($plan), 'distclean', 'a rule of another name');
	like(makefile($plan), qr/^\.PHONY: all small distclean$/m, 'phony');
	unlike(makefile($plan), qr/^clean:/m, 'no clean');
}

# --- one for each goal
{
	my $plan = plan_of(project($manifest), clean => 'clean-&');
	is(names($plan), 'clean-all clean-small', 'a rule for each goal');
	is_deeply($plan->{clean}->[0]->{files}, [ host(qw( site/a.css site/d/b.css )) ], 'all: what it makes');
	is_deeply($plan->{clean}->[1]->{files}, [ host('site/a.css') ], 'small: what it makes');
	my $mk = makefile($plan);
	like($mk, qr/^\.PHONY: all small clean-all clean-small$/m, 'phony');
	like($mk, qr!^clean-small:\n\trm -f -- site/a\.css\n!m, 'recipe');
	unlike($mk, qr/\.ok\b.*\n.*\brm\b|\brm\b.*\.ok/, 'no marker removed');
	is(names(plan_of(project($manifest), clean => '&-x-&')), 'all-x-all small-x-small', 'every & is the goal');
}

# --- none, and then clean is free
{
	my $plan = plan_of(project($manifest), clean => '&');
	is(names($plan), '', 'a lone &: no rules');
	unlike(makefile($plan), qr/clean/, 'nothing in the Makefile');
	my $plan2 = eval { plan_of(project("MAKE clean\n\tNEED a.css\n"), clean => '&') };
	ok($plan2, 'a goal called clean') or diag $@;
	ok(eval { plan_of(project("MAKE clean\n\tNEED a.css\n"), clean => 'purge'); 1; }, 'ditto for another name') or diag $@;
	ok(!eval { plan_of(project("MAKE purge\n\tNEED a.css\n"), clean => 'purge'); 1; }
		&& $@ =~ /reserved/, 'but not the name itself');
	ok(!eval { plan_of(project("MAKE clean\n\tNEED a.css\n"), clean => 'clean'); 1; }
		&& $@ =~ /reserved/, 'clean is reserved once there is such a rule');
}

# --- collisions and bad names
{
	my $m = "MAKE a\n\tNEED a.css\nMAKE a-x\n\tNEED a.css\n";
	ok(!eval { plan_of(project($m), clean => '&-x'); 1; }
		&& $@ =~ /`a-x' is also the name of a goal/, 'a rule whose name matches a goal');
	ok(!eval { plan_of(project($manifest), clean => 'MY'); 1; }
		&& $@ =~ /`MY'/, 'a rule whose name matches MY');
	ok(!eval { plan_of(project($manifest), clean => 'a b'); 1; }
		&& $@ =~ /`a b' cannot be the name of a rule/, 'a bad name');
	ok(!eval { plan_of(project($manifest), clean => 'a:b'); 1; }
		&& $@ =~ /`a:b' cannot be the name/, 'a colon');
	ok(!eval { plan_of(project($manifest), clean => 'clean,,x'); 1; }
		&& $@ =~ /may not be empty/, 'an empty entry');
	ok(!eval { plan_of(project($manifest), clean => 'clean,'); 1; }
		&& $@ =~ /may not be empty/, 'an empty entry at the end');
	is(names(plan_of(project($manifest), clean => 'purge,clean-&')), 'purge clean-all clean-small', 'a list');
	is(names(plan_of(project($manifest), clean => 'clean,&')), 'clean', 'a lone & in a list is none');
	ok(!eval { plan_of(project($manifest), clean => 'clean,clean'); 1; }
		&& $@ =~ /also the name of a goal or another rule/, 'a name twice');
	is(names(plan_of(project($manifest), clean => 'è,表-&')), 'è 表-all 表-small', 'any character') or diag $@;
}

# --- what is cleaned: what is in the manifest, and not what is made on the way
{
	my $m = "MAKE all\n\tNEED big.css\nMAKE small\n\tNEED a.css\nMAKE both\n\tNEED all\n\tNEED small\n";
	my $dir = project($m);
	open my $fh, '>', "$dir/Makefile.in" or die;
	print $fh "a.css d/b.css: \${A}/x\n\tcp \${a}/\${\@} \${B}/\${b}/\${\@}\n"
		. "big.css: JUST:\${B}/\${b}/a.css\n\tcat \${B}/\${b}/a.css > \${B}/\${b}/\${\@}\n";
	close $fh or die;
	open $fh, '>', "$dir/html/big.css" or die; close $fh;
	my $plan = plan_of($dir, clean => 'clean-&');
	is_deeply($plan->{clean}->[0]->{files}, [ host('site/big.css') ], 'all: what it names, and not what is on the way');
	is_deeply($plan->{clean}->[1]->{files}, [ host('site/a.css') ], 'small: what it names');
	is_deeply($plan->{clean}->[2]->{files}, [ host('site/a.css', 'site/big.css') ], 'both: what the goals it includes name');
	is_deeply(plan_of($dir, clean => 'clean')->{clean}->[0]->{files}, [ host('site/big.css') ], 'clean: the opposite of make, which is all');
	$plan = plan_of($dir, purge => 'clean-&');
	is_deeply($plan->{clean}->[0]->{files}, [ host('site/a.css', 'site/big.css') ], '-Spurge=: and what is on the way');
	is_deeply(plan_of($dir, clean => 'clean-&', purge => 'purge-&')->{clean}->[0]->{files}, [ host('site/big.css') ], 'and -Sclean is as shallow as before');
	is(join(' ', map { $_->{name} } @{ plan_of($dir, clean => 'clean-&', purge => 'purge-&')->{clean} }), 'clean-all clean-small clean-both purge-all purge-small purge-both', 'both at once');
	ok(!eval { plan_of($dir, clean => 'x', purge => 'x'); 1; } && $@ =~ /-Spurge="x": `x' is also the name of a goal or another rule/, 'they cannot share a name');
	is(join(' ', map { $_->{name} } @{ plan_of($dir, purge => undef)->{clean} }), '', '-Spurge alone: none');
}

# --- a rule may be the name of a directory (for example, its output directory)
{
	ok(eval { plan_of(project("MAKE site\n\tNEED d/b.css\n"), clean => 'd'); 1; }, 'a rule called d, which is a directory') or diag $@;
	ok(eval { plan_of(project("MAKE site\n\tNEED a.css\n")); 1; }, 'a goal called site, which is a directory') or diag $@;
}

# --- many files: several rm lines, none too long, each file once
{
	my @file = map { sprintf 'site/%s/%04d.html', 'x' x 100, $_ } 1 .. 500;
	my $mk = makefile({ D => {}, goals => [], dirs => [], order => [], node => {},
		clean => [ { name => 'clean', files => [@file] } ] });
	my @rm = $mk =~ /^\trm -f -- (.*)$/mg;
	cmp_ok(@rm, '>', 1, 'split over several lines');
	is(scalar(grep { length > 16384 } @rm), 0, 'every line within the budget');
	is_deeply([ map { split ' ' } @rm ], \@file, 'each file once, in order');
	$mk = makefile({ D => {}, goals => [], dirs => [], order => [], node => {},
		clean => [ { name => 'clean', files => [ 'x' x 20000, 'y' ] } ] });
	is(scalar(() = $mk =~ /^\trm -f -- /mg), 2, 'a name over the budget has its own line');

	# -Sarg_max: the budget
	my $rm = sub {
		my $mk = makefile({ D => {}, goals => [], dirs => [], order => [], node => {}, opt => { @_ },
			clean => [ { name => 'clean', files => [@file] } ] });
		[ $mk =~ /^\trm -f -- (.*)$/mg ];
	};
	is(scalar(@{ $rm->(arg_max => undef) }), scalar(@rm), '-Sarg_max alone: the default');
	my $small = $rm->(arg_max => 1000);
	is(scalar(grep { length > 1000 } @$small), 0, '-Sarg_max=1000: every line within it');
	cmp_ok(@$small, '>', @rm, '... and so more lines');
	is(scalar(@{ $rm->(arg_max => 0) }), 1, '-Sarg_max=0: one line');
	is(scalar(@{ $rm->(arg_max => '') }), 1, '-Sarg_max=: one line');
	my $auto = RdKw::WwW::SiteConf::Builder::parse_arg_max({ arg_max => 'auto' }, 131062);
	ok($auto > 0 && $auto <= 131062, "-Sarg_max=auto: $auto, within what Linux takes of one argument");
	is(RdKw::WwW::SiteConf::Builder::parse_arg_max({ arg_max => '007' }), 7, '-Sarg_max=007: 7');
	ok(!eval { $rm->(arg_max => '-1'); 1; } && $@ =~ /-Sarg_max="-1": expected a number of bytes, or auto/,
		'-Sarg_max=-1: an error');
}
