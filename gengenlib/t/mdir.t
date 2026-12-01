#!perl
#
# t/mdir.t - MY/make/meta directory?

use 5.008;
use strict;
use warnings;
use Test::More tests => 21;
use File::Temp qw( tempdir );
use RdKw::WwW::GenGenLib qw( write_mdir read_make );

my $dir = tempdir(CLEANUP => 1) . '/opt';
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
write_mdir($dir, \%O, {}, \%Ok, \%OK);
system 'sh', -c => 'tree "$1" | sed s/^/# /g >&2', 'sh', $dir;
is(content("$dir/www/title"), "hello\n", 'enabled value with LF');
is(-e "$dir/www/url" ? 1 : 0, 0, 'override beats default');
is(-e "$dir/absent" ? 1 : 0, 0, 'undefined value absent');
is(-e $journal ? 1 : 0, 0, 'journal removed after success');
my $ancient = time - 60;
utime $ancient, $ancient, "$dir/www/title" or die $!;
write_mdir($dir, \%O, \%O, \%Ok, \%OK);
is((stat "$dir/www/title")[9], $ancient, 'unchanged sidecar retains mtime');
write_mdir($dir, \%O, \%O, { '' => 0 }, \%OK);
is(-e "$dir/www/title" ? 1 : 0, 0, 'root override disables');
write_mdir($dir, \%O, \%O, { '' => 1 }, \%OK);
is(content("$dir/www/url"), "\n", 'root override beats specific default');
write_mdir($dir, { www => 'leaf' }, \%O, { '' => 1 }, {});
is(content("$dir/www"), "leaf\n", 'directory becomes leaf');
write_mdir($dir, { 'www/child' => 'child' }, { www => 'leaf' }, { '' => 1 }, {});
is(content("$dir/www/child"), "child\n", 'leaf becomes directory');

# Interrupt after a sidecar has actually been published, twice.
my $write = \&RdKw::WwW::GenGenLib::write_file;
foreach my $key (qw( first second )) {
	my $success;
	{
		no warnings 'redefine';
		local *RdKw::WwW::GenGenLib::write_file = sub {
			my $result = $write->(@_);
			die "interrupted\n" if $_[0] eq "$dir/$key";
			$result;
		};
		$success = eval { write_mdir($dir, { $key => 'new' },
			{ 'www/child' => 'child' }, { '' => 1 }, {}); 1; };
	}
	is($success, undef, "interruption after $key publication");
	is(content("$dir/$key"), "new\n", "$key was published");
	my %pending = read_make($journal);
	is($pending{$key}, 1, "$key recorded in journal");
}
my %pending = read_make($journal);
is($pending{first}, 1, 'earlier journal key survives second interruption');
write_mdir($dir, { final => 'done' }, {}, { '' => 1 }, {});
is(-e "$dir/second" ? 1 : 0, 0, 'orphan removed without old map');
is(-e $journal ? 1 : 0, 0, 'journal removed after recovery');

write_mdir($dir, { next => 'next' }, { final => 'done' }, { '' => 1 }, {},
	publish => sub {
		my %pending = read_make($journal);
		is_deeply(\%pending, { final => 1, next => 1 }, 'journal precedes publication');
		is(-e "$dir/final" ? 1 : 0, 1, 'old sidecar still present at publication');
		is(-e "$dir/next" ? 1 : 0, 0, 'new sidecar not yet published');
	});
