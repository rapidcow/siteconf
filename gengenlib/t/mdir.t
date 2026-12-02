#!perl
#
# t/mdir.t - MY/make/meta directory?

use 5.008;
use strict;
use warnings;
use Test::More tests => 21;
use File::Temp qw( tempdir );
use RdKw::WwW::GenGenLib qw( read_make write_mdir );

my $tmp = tempdir(CLEANUP => 1);
my $dir = File::Spec->catdir($tmp, 'opt');
my $mkf = File::Spec->catfile($tmp, 'option.mk');
my $journal = "$dir.old";
sub content
{
	open my $fh, '<', $_[0] or die "$!: $_[0]";
	binmode $fh;
	local $/;
	my $s = <$fh>;
	close $fh;
	defined $s ? $s : '';
}
my %O = ( 'www/title' => 'hello', 'www/url' => '', absent => undef );
my %Ok = ( www => 1, 'www/url' => 0 );
my %OK = ( 'www/url' => 1, absent => 1 );
write_mdir($dir, $mkf, \%O, {}, \%Ok, \%OK);
is(content("$dir/www/title"), "hello\n", 'enabled value with LF');
is(-e "$dir/www/url" ? 1 : 0, 0, 'override beats default');
is(-s "$dir/absent" ? 1 : 0, 0, 'undefined value empty');
is(-e $journal ? 1 : 0, 0, 'journal removed after success');
my $ancient = time - 60;
utime $ancient, $ancient, "$dir/www/title" or die $!;
write_mdir($dir, $mkf, \%O, \%O, \%Ok, \%OK);
is((stat "$dir/www/title")[9], $ancient, 'unchanged sidecar retains mtime');
write_mdir($dir, $mkf, \%O, \%O, { '' => 0 }, \%OK);
is(-e "$dir/www/title" ? 1 : 0, 0, 'root override disables');
write_mdir($dir, $mkf, \%O, \%O, { '' => 1 }, \%OK);
is(content("$dir/www/url"), "\n", 'root override beats specific default');
write_mdir($dir, $mkf, { www => 'leaf' }, \%O, { '' => 1 }, {});
is(content("$dir/www"), "leaf\n", 'directory becomes leaf');
write_mdir($dir, $mkf, { 'www/child' => 'child' }, { www => 'leaf' }, { '' => 1 }, {});
is(content("$dir/www/child"), "child\n", 'leaf becomes directory');

# Interrupt after a sidecar has actually been published, twice.
my $write = \&RdKw::WwW::GenGenLib::Core::write_file;
foreach my $key (qw( first second )) {
	my $success;
	{
		no warnings 'redefine';
		local *RdKw::WwW::GenGenLib::Core::write_file = sub {
			my $result = $write->(@_);
			die "interrupted\n" if $_[0] eq "$dir/$key";
			$result;
		};
		$success = eval { write_mdir($dir, $mkf, { $key => 'new' },
			{ 'www/child' => 'child' }, { '' => 1 }, {}); 1; };
	}
	is($success, undef, "interruption after $key publication");
	is(content("$dir/$key"), "new\n", "$key was published");
	my %pending = read_make($journal);
	is($pending{$key}, 1, "$key recorded in journal");
}
my %pending = read_make($journal);
is($pending{first}, 1, 'earlier journal key survives second interruption');
write_mdir($dir, $mkf, { final => 'done' }, {}, { '' => 1 }, {});
is(-e "$dir/second" ? 1 : 0, 0, 'orphan removed without old map');
is(-e $journal ? 1 : 0, 0, 'journal removed after recovery');

# The empty name is refused before anything is written.
my $before = content("$dir/final");
my $success = eval { write_mdir($dir, $mkf, { '' => 'value' },
	{ final => 'done' }, { '' => 1 }, {}, prog => 'test'); 1; };
is($success, undef, 'empty name refused');
like($@, qr/\Atest: .*: empty name\.\n\z/, '... with the -i message') or diag $@;
is(content("$dir/final") . (-e $journal ? 'journal' : ''), $before,
	'... and nothing is changed');
