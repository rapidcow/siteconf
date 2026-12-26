#!perl
#
# t/e2e-task.t - siteconf -i, ./configure,
# siteconf -g -G task, task; on siteconf's t/fixture/web

use strict;
use warnings;
use Test::More;
use FindBin;
use lib "$FindBin::Bin/lib";

use E2E;
use Tools qw( task_cmd task_check );
use RdKw::WwW::SiteConf::Builder::Task;

my $script = E2E::setup();
my $task = task_cmd();
task_check($task);
plan tests => 23;

run('siteconf -i', $^X, $script, qw( -i -P web -Owww.site_url=https://example.test/ -SB=build -q
	-MRdKw::WwW::GenLib=0 ));
mkdir 'build' or die "mkdir: $!";
run('./configure', $^X, './configure', '-q');

run('siteconf -g -G task', $^X, $script, qw( -g -q -G task -Sclean=clean -B build -t all -t basic ));
run('task basic', $task, '-d', 'build', 'basic');
ok(-f 'build/site/sub/index.html', 'task basic: sub built');
ok(!-e 'build/site/robots.txt', 'task basic: only the subset');
like(slurp('build/site/sub/index.html'), qr/path=sub\/index\.html/, 'task: path');
unlike(run('task again', $task, '-d', 'build', 'basic'), qr/^task: \[/m, 'task: incremental');
run('task (default goal)', $task, '-d', 'build');
ok(-f 'build/site/robots.txt', 'task all');
run('task clean', $task, '-d', 'build', 'clean');
ok(!-e 'build/site/index.html', 'task clean');

run('siteconf -g -G task -Smethod=checksum', $^X, $script, qw( -g -q -G task -Smethod=checksum -B build -t basic ));
run('task basic, by checksum', $task, '-d', 'build', 'basic');
ok(-d 'build/.task/checksum', 'checksum: .task');
unlike(run('task again, by checksum', $task, '-d', 'build', 'basic'), qr/^task: \[/m, 'checksum: incremental');

# Names special to a glob or to a template, and names that Task would
# keep one checksum for
{
	my @name = ('[a] {b}', q(it's $x & (y)), '{{z}}', 'p-q', 'p.q');
	my $plan = {
		prog => 'test', D => { e => '.ok' }, dirs => [], clean => [],
		goals => [ { name => 'all', files => [ @name ] } ], order => [ @name ],
		opt => { method => 'checksum' },
		node => { map { $_ => {
			bpath => "out-$_", deps => [ "in-$_", 'in' ],
			recipe => [ [ [ text => 'cat ' ], [ word => "in-$_" ], [ text => ' in >' ], [ word => "out-$_" ] ] ],
		} } @name },
	};
	mkdir 'names' or die "mkdir: $!";
	my $put = sub {
		my ($path, $text) = @_;
		open my $fh, '>', "names/$path" or die "$path: $!";
		print $fh $text;
		close $fh or die "$path: $!";
	};
	$put->("in-$_", "$_\n") foreach @name;
	$put->('in', "1\n");
	$put->('Taskfile.yml', RdKw::WwW::SiteConf::Builder::Task->_text($plan));
	run('task, special names', $task, '-d', 'names');
	$put->('in', "2\n");
	run('task, after a source changes', $task, '-d', 'names');
	is(join('', map { slurp("names/out-$_") } @name), join('', map { "$_\n2\n" } @name),
		'checksum: each file is made again');
	unlike(run('task again, special names', $task, '-d', 'names'), qr/^task: \[/m, 'checksum: ... and once');
}

E2E::done();
