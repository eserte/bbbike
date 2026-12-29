#!/usr/bin/perl -w
# -*- cperl -*-

#
# Author: Slaven Rezic
#

use strict;
use FindBin;
use Getopt::Long;

if (!eval { require Devel::Hide; 1 }) {
    require Test::More;
    Test::More::plan(skip_all => "Need Devel::Hide for this test");
}

if (!eval { require GIS::Distance; 1 }) {
    require Test::More;
    Test::More::plan(skip_all => "Useless to run this test without GIS::Distance installed");
}

$ENV{DEVEL_HIDE_PM} = 'GIS::Distance::Fast';
my @cmd = ($^X, "-MDevel::Hide", "$FindBin::RealBin/strassen-util-strecke-polar.t");
system @cmd; # does all the plan and testing

__END__
