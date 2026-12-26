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
plan tests => 34;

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
# keep one checksum or timestamp for.  The recipe sets an old time on its
# output, which only a method allows.
foreach my $method (qw( checksum timestamp )) {
	my @name = ('[a] {b}', q(it's $x & (y)), '{{z}}', 'p-q', 'p.q');
	my $plan = {
		prog => 'test', D => { e => '.ok' }, dirs => [], clean => [],
		goals => [ { name => 'all', files => [ @name ] } ], order => [ @name ],
		opt => { method => $method },
		node => { map { $_ => {
			bpath => "out-$_", deps => [ "in-$_", 'in' ],
			recipe => [
				[ [ text => 'cat ' ], [ word => "in-$_" ], [ text => ' in >' ], [ word => "out-$_" ] ],
				[ [ text => 'touch -t 200001010000 ' ], [ word => "out-$_" ] ],
			],
		} } @name },
	};
	mkdir $method or die "mkdir: $!";
	my $now = time;
	my $put = sub {
		my ($path, $text, $age) = @_;
		open my $fh, '>', "$method/$path" or die "$path: $!";
		print $fh $text;
		close $fh or die "$path: $!";
		utime $now - $age, $now - $age, "$method/$path" or die "$path: $!";
	};
	$put->("in-$_", "$_\n", 300) foreach @name;
	$put->('in', "1\n", 300);
	$put->('Taskfile.yml', RdKw::WwW::SiteConf::Builder::Task->_text($plan), 300);
	run("task, -Smethod=$method", $task, '-d', $method);
	unlike(run('task again', $task, '-d', $method), qr/^task: \[/m, "$method: up to date, with an old output");
	# As if Task had run 200 seconds ago, so that the test need not sleep
	my @state = glob "$method/.task/$method/*";
	is(scalar @state, scalar @name, "$method: a file in .task for each");
	utime $now - 200, $now - 200, @state;
	$put->('in', "2\n", 100);
	run('task, after a source changes', $task, '-d', $method);
	is(join('', map { slurp("$method/out-$_") } @name), join('', map { "$_\n2\n" } @name),
		"$method: each file is made again");
	unlike(run('task again', $task, '-d', $method), qr/^task: \[/m, "$method: ... and once");
}

E2E::done();
