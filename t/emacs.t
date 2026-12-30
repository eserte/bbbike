#!/usr/bin/perl
# -*- cperl -*-

#
# Author: Slaven Rezic
#

use strict;
use warnings;
use FindBin;
use lib "$FindBin::RealBin/..";

use Getopt::Long;
use Test::More;

BEGIN {
    if (!eval q{ use IPC::Run qw(run); 1 }) {
	plan skip_all => 'IPC::Run not available';
    }
}

use BBBikeUtil qw(is_in_path);

chdir "$FindBin::RealBin/.." or die $!;
my @el_files = <miscsrc/*.el>;
plan skip_all => 'no .el files available'
    if !@el_files;
plan skip_all => 'no emacs available for testing .el files'
    if !is_in_path 'emacs';
my $long_tests_number = 4;
plan tests => scalar(@el_files) + $long_tests_number;

my $long = $ENV{BBBIKE_LONG_TESTS};
GetOptions("long" => \$long)
    or die "usage: $0 [--long]\n";

for my $el_file (@el_files) {
    my @cmd = ('emacs', '--batch',
	       '--eval', '(setq byte-compile-verbose nil)',
	       '--eval', '(batch-byte-compile "'.$el_file.'")',
	      );
    my $success = run \@cmd, '>', \my $output, '2>&1';
    ok $success, "byte compiling emacs lisp file '$el_file' was successful"
	or diag "Output:\n$output";
}

SKIP: {
    skip "long tests skipped without --long option or set BBBIKE_LONG_TESTS environment variable", $long_tests_number
	if !$long;
    skip "network testing disabled", $long_tests_number
	if $ENV{BBBIKE_TEST_NO_NETWORK};

    my $test_way_id = 1278822808;

    {
	my @cmd = ('emacs', '--batch',
		   '--eval', '(load-file "miscsrc/bbbike.el")',
		   '--eval', '(princ (bbbike--get-osm-elem-version-elisp "way" "'.$test_way_id.'"))');
	my $success = run \@cmd, '>', \my $output, '2>', '/dev/null';
	ok $success, 'calling bbbike--get-osm-elem-version-elisp with test way ' . $test_way_id;
	like $output, qr{^\d+$}, "output of bbbike--get-osm-elisp-version-elisp looks like a version ($output)"
	    or diag "If this test fails: check if the OSM way $test_way_id still exists";
    }

    {
	my @cmd = ('emacs', '--batch',
		   '--eval', '(load-file "miscsrc/bbbike.el")',
		   '--eval', '(princ (bbbike--get-osm-elem-version-perl "way" "'.$test_way_id.'"))');
	my $success = run \@cmd, '>', \my $output, '2>', '/dev/null';
	ok $success, 'calling bbbike--get-osm-elem-version-perl with test way ' . $test_way_id;
	like $output, qr{^\d+$}, "output of bbbike--get-osm-elisp-version-elisp looks like a version ($output)"
	    or diag "If this test fails: check if the OSM way $test_way_id still exists";
    }
}

__END__
