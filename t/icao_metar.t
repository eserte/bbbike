#!/usr/bin/perl
# -*- cperl -*-

#
# Author: Slaven Rezic
#

use strict;
use warnings;
use FindBin;
use File::Temp qw(tempdir);
use Test::More;
use Getopt::Long;
use POSIX qw(strftime);

plan skip_all => 'Geo::METAR not available'
    if !eval { require Geo::METAR; 1 };

GetOptions("live" => \my $live)
    or die "usage: $0 [--live]\n";

plan 'no_plan';

my $script = "$FindBin::RealBin/../miscsrc/icao_metar.pl";
SKIP: {
    skip "meaningless test on Windows", 1
	if $^O eq 'MSWin32';
    ok -x $script, 'script exists and is executable';
}

my @cmd = $script;
if ($^O eq 'MSWin32') {
    unshift @cmd, $^X;
}

{
    my $tempdir = tempdir("icao_metar_test_XXXXXXXX", TMPDIR => 1, CLEANUP => 1);

    open my $ofh, '>', "$tempdir/EDDB.TXT" or die $!;
    # contents fetched with
    #   wget https://tgftp.nws.noaa.gov/data/observations/metar/stations/EDDB.TXT
    print $ofh <<'EOF';
2026/12/23 18:20
EDDB 231820Z AUTO 22006KT 7000 NSC 04/03 Q1017 NOSIG
EOF
    close $ofh or die $!;

    local $ENV{TZ} = $^O eq 'MSWin32' ? 'UTC0' : 'UTC'; # it's easier to force UTC everywhere than Europe/Berlin
    open my $fh, '-|', @cmd, '-test-directory', $tempdir, '-sitecode', 'EDDB', '-wettermeldung'
	or die "Can't run $script: $!";
    chomp(my $line = <$fh>);
    close $fh
	or die "Error while running $script: $!";
    is $line, '23.12.2026|18.20|4|1017|SW|||3.1||No significant clouds', 'static metar to wettermeldung conversion';
}

SKIP: {
    skip "live test is skipped (please use --live switch)", 4
	if !$live;

    open my $fh, '-|', @cmd, '-auto-fallback', '-timeout', 5, '-retry-def', '1,2', '-sitecode', 'EDDB', '-wettermeldung'
	or die "Can't run $script: $!";
    chomp(my $line = <$fh>);
    close $fh
	or die "Error while running $script: $!";

    my $today     = strftime "%d.%m.%Y", localtime;
    my $yesterday = strftime "%d.%m.%Y", localtime(time()-86400); # may be wrong during DST switches
    s/\b0(?=\d)// for $today, $yesterday; # traditionally no leading zeroes in wetter files
    my @fields = split /\|/, $line;
    cmp_ok scalar(@fields), '>=', 10, 'expected at least 10 fields';
    like $fields[0], qr{^(\Q$today\E|\Q$yesterday\E)$}, "date: expected $today or $yesterday";
    like $fields[1], qr{^\d{1,2}\.\d{2}$}, "time: expected H.MM or HH.MM";
    like $fields[2], qr{^[+-]?\d+(?:\.\d+)?$}, 'temperature field';
}

__END__
