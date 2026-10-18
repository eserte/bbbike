#!/usr/bin/env perl
# -*- perl -*-

#
# Author: Slaven Rezic
#
# Copyright (C) 2026 Slaven Rezic. All rights reserved.
# This program is free software; you can redistribute it and/or
# modify it under the same terms as Perl itself.
#
# WWW:  https://github.com/eserte/bbbike
#

use strict;
use warnings;

my %seen_coords;

while(<>) {
    s/^.*\t/\t/;
    /\t\S+\s+(.*)/;
    if (not $seen_coords{$1}) {
	$seen_coords{$1}++;
	my $revcoords = join ' ', reverse split / /, $1;
	$seen_coords{$revcoords}++;
	print;
    }
}

__END__
