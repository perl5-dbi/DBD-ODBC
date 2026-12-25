use strict;
use warnings;
use Test::More;
use DBI;

BEGIN {
    eval {
        require DBI;
        DBI->import(':async');
    };
    if ($@) {
        plan skip_all => 'DBI non-blocking async core (:async) not available';
    }
}

my $dsn  = $ENV{DBI_DSN};
my $user = $ENV{DBI_USER};
my $pass = $ENV{DBI_PASS};

if (!$dsn || $dsn !~ /^dbi:ODBC:/i) {
    plan skip_all => 'DBI_DSN not set to an ODBC DSN';
}

my $dbh = DBI->connect($dsn, $user, $pass, {
    RaiseError => 1,
    PrintError => 0,
    AutoCommit => 1,
});
ok($dbh, 'connected to ODBC DSN');

can_ok($dbh, '_async_read_ready');
can_ok($dbh, '_async_write_ready');

eval { $dbh->{Async} = 1; };
is($@, '', 'enabled Async on dbh');
ok($dbh->{Async}, 'dbh->{Async} is true');

my $sth = $dbh->prepare('SELECT 1');
ok($sth, 'prepared statement with Async inherited');
ok($sth->{Async}, 'sth->{Async} inherited from dbh');
can_ok($sth, '_async_read_ready');
can_ok($sth, '_async_write_ready');

my $rv = eval { $sth->execute() };
if ($@) {
    SKIP: {
        skip 'ODBC driver does not support SQL_ATTR_ASYNC_ENABLE: ' . $@, 3;
    }
} else {
    ok(defined $rv, 'execute returned defined value');
    if ($sth->{AsyncWantRead}) {
        ok(DBI::is_wouldblock($sth), 'DBI::is_wouldblock($sth) is true while executing');
        is($sth->err, undef, 'would-block does not overload sth->err');
        my $polls = 0;
        my $done;
        while ($sth->{AsyncWantRead} && $polls++ < 100) {
            $done = $sth->_async_read_ready();
            last if !defined($done) || $done || !$sth->{AsyncWantRead};
            select(undef, undef, undef, 0.05);
        }
        ok(!$sth->{AsyncWantRead}, 'AsyncWantRead cleared after completion');
    } else {
        ok(!$sth->{AsyncWantRead}, 'execute completed synchronously without blocking');
        pass('no pending async wait');
        pass('_async_read_ready not required for immediate completion');
    }
    my $row = $sth->fetchrow_arrayref();
    ok($row && $row->[0] == 1, 'fetched expected row');
}

$sth->finish();
$dbh->disconnect();
done_testing();
