#!perl
#
# t/option.t - command-line option parsing

use 5.008;
use strict;
use warnings;
use Test::More tests => 47;

use RdKw::WwW::GenGenLib qw( parse_opts );

{
	# -Owww@ -Owww/base_url!=/ -Owww/site_url=...
	my %Od = ( 'www/base_url' => '/',
	           'www/site_url' => 'http://example.org' );
#	my %OK = ( 'www' => 1, 'www/base_url' => 0 );
	my %spec = ();
	my (%O, %Ok);
	parse_opts(\%O, \%Ok, "www!", "O", \%Od, spec => \%spec);
	is_deeply(\%O, {}, '%O: www unset');
	is_deeply(\%Ok, { 'www' => 0 }, '%Ok: www !');
	is_deeply(\%spec, { 'www' => [ 0, undef ] }, '%spec: www ! unset');
}

{
	my (%O, %Ok);
	parse_opts(\%O, \%Ok, 'www/title!', 'O', {});
	parse_opts(\%O, \%Ok, '@', 'O', {});
	is_deeply(\%Ok, { '' => 1 }, 'root policy replaces descendants');
	parse_opts(\%O, \%Ok, 'www/title=x', 'O', {});
	parse_opts(\%O, \%Ok, 'www', 'O', {});
	is_deeply(\%O, {}, 'value reset clears descendants');
	is_deeply(\%Ok, { '' => 1 }, 'value reset preserves policy');
	parse_opts(\%O, \%Ok, '~', 'O', {});
	is_deeply(\%Ok, {}, 'root policy reset removes overrides');
}


# Value and policy operations are independent, including combined arguments.
{
	my (%O, %Ok, %spec);
	my %Od = ('www/title' => 'stock', 'www/url' => undef);
	foreach ('www@', 'www.title!=x', 'www/url=', 'www2=x') {
		parse_opts(\%O, \%Ok, $_, 'O', \%Od, spec => \%spec);
	}
	is_deeply(\%O, {'www/title' => 'x', 'www/url' => '', 'www2' => 'x'}, 'combined assignment and empty value');
	is_deeply(\%Ok, {'www' => 1, 'www/title' => 0}, 'child policy overrides parent');
	is_deeply(\%spec, {'www' => [1, undef], 'www/title' => [0, 'x'], 'www/url' => [undef, ''], 'www2' => [undef, 'x']}, 'canonical keys and independent slots');
	parse_opts(\%O, \%Ok, 'www~', 'O', \%Od, spec => \%spec);
	is_deeply(\%Ok, {}, 'policy reset removes subtree');
	is_deeply(\%O, {'www/title' => 'x', 'www/url' => '', 'www2' => 'x'}, 'policy reset preserves values');
	is_deeply($spec{'www/title'}, [undef, 'x'], 'policy reset preserves value bookkeeping');
	parse_opts(\%O, \%Ok, 'www!', 'O', \%Od, spec => \%spec);
	parse_opts(\%O, \%Ok, 'www', 'O', \%Od, spec => \%spec);
	is_deeply(\%O, {'www/title' => 'stock', 'www/url' => undef, 'www2' => 'x'}, 'value reset restores defaults and preserves sibling');
	is_deeply(\%Ok, {'www' => 0}, 'value reset preserves policy');
	is_deeply($spec{'www'}, [0, undef], 'value reset preserves policy bookkeeping');
	is_deeply(\%Od, {'www/title' => 'stock', 'www/url' => undef}, 'defaults remain unchanged');
}

{
	my (%O, %Ok);
	foreach ('www/title!', 'www2!', 'www@', 'www/title~') {
		parse_opts(\%O, \%Ok, $_, 'O', {});
	}
	is_deeply(\%Ok, {'www' => 1, 'www2' => 0}, 'parent replaces descendants, not similar prefixes');
	parse_opts(\%O, \%Ok, 'www/title!', 'O', {});
	parse_opts(\%O, \%Ok, 'www/title~', 'O', {});
	is_deeply(\%Ok, {'www' => 1, 'www2' => 0}, 'child reset leaves parent policy');
	parse_opts(\%O, \%Ok, 'www/title=x', 'O', {});
	parse_opts(\%O, \%Ok, 'www/title/badkey', 'O', {});
	is_deeply(\%O, {'www/title' => 'x'}, 'clearing below a leaf is harmless');
	parse_opts(\%O, \%Ok, '', 'O', {});
	is_deeply(\%O, {}, 'root value reset');
	is_deeply(\%Ok, {'www' => 1, 'www2' => 0}, 'root value reset preserves policy');
	parse_opts(\%O, \%Ok, '!', 'O', {});
	is_deeply(\%Ok, {'' => 0}, 'root disable replaces all policies');
	parse_opts(\%O, \%Ok, 'www/title@=x', 'O', {});
	is_deeply(\%Ok, {'' => 0, 'www/title' => 1}, 'child policy survives under root');
	parse_opts(\%O, \%Ok, '~', 'O', {});
	is_deeply(\%Ok, {}, 'root reset removes all policies');
	is_deeply(\%O, {'www/title' => 'x'}, 'root policy reset preserves values');
}

# Assignment conflicts with both defined values and reserved names.
foreach my $case (
	[{'www' => 'x'}, {}, 'www/title=y'],
	[{'www/title' => 'x'}, {}, 'www=y'],
	[{}, {'www' => undef}, 'www/title=y'],
	[{}, {'www/title' => undef}, 'www=y'],
) {
	my ($O, $Od, $arg) = @$case;
	my %Ok;
	my %before = %$O;
	eval { parse_opts($O, \%Ok, $arg, 'O', $Od); 1; };
	like($@, qr/conflicts with/, "reject $arg against existing or reserved name");
	is_deeply($O, \%before, 'rejected assignment preserves values');
}

{
	my (%O, %Ok);
	my %Od = ('www/title' => 'stock');
	parse_opts(\%O, \%Ok, 'www!', 'O', \%Od, closed => 1);
	is_deeply(\%Ok, {'www' => 0}, 'closed map permits namespace policy');
	parse_opts(\%O, \%Ok, 'www/title=x', 'O', \%Od, closed => 1);
	is_deeply(\%O, {'www/title' => 'x'}, 'closed map permits reserved leaf');
	eval { parse_opts(\%O, \%Ok, 'other=x', 'O', \%Od, closed => 1); 1; };
	like($@, qr/illegal name/, 'closed map rejects unknown assignment');
	foreach ('www//title=x', '.www=x', 'www.=x', 'www@@', 'www-title=x') {
		eval { parse_opts(\%O, \%Ok, $_, 'O', \%Od); 1; };
		like($@, qr/bad name/, "reject malformed argument $_");
	}
}

{
	my (%O, %Ok, %spec);
	foreach ('www/title@=x', 'www!') {
		parse_opts(\%O, \%Ok, $_, 'O', {}, spec => \%spec);
	}
	is_deeply(\%spec, {'www' => [0, undef], 'www/title' => [undef, 'x']}, 'parent policy clears child policy bookkeeping only');
	parse_opts(\%O, \%Ok, 'www/title=y', 'O', {}, spec => \%spec);
	is_deeply($spec{'www/title'}, [undef, 'y'], 'latest value wins');
	parse_opts(\%O, \%Ok, 'www/title~=', 'O', {}, spec => \%spec);
	is_deeply(\%O, {'www/title' => ''}, 'combined reset and empty assignment');
	is_deeply(\%Ok, {'www' => 0}, 'combined reset leaves ancestor');
	is_deeply($spec{'www/title'}, [undef, ''], 'empty value survives bookkeeping');
}
