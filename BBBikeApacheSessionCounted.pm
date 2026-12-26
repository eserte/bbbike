# -*- perl -*-

#
# Author: Slaven Rezic
#
# Copyright (C) 2011,2014,2017,2023,2026 Slaven Rezic. All rights reserved.
# This package is free software; you can redistribute it and/or
# modify it under the same terms as Perl itself.
#
# WWW:  https://github.com/eserte/bbbike
#

package BBBikeApacheSessionCounted;

use strict;
use vars qw($VERSION $debug);

$VERSION = '0.10';
$debug = $main::debug; # XXX hmmmm
$main::debug = $main::debug if 0; # cease -w

use POSIX qw(strftime);
use Apache::Session::Counted;

######################################################################
# CONFIGURATION SECTION
our %CLUSTER_DEFS = (
		     #'biokovo.herceg.de'                         => [1, 'http://biokovo/bbbike/cgi/asch'],
		     #'lvps83-169-19-137.dedicated.hosteurope.de' => [2, 'http://bbbike.lvps83-169-19-137.dedicated.hosteurope.de/cgi-bin/asch'],
		     'eserte'                                    => [3, 'http://eserte.bbbike.org/cgi-bin/asch'],
		     'mosor'                                     => [4, 'http://mosor/bbbike/cgi/asch'],
		     #'lvps176-28-19-132.dedicated.hosteurope.de' => [5, 'http://bbbike.lvps176-28-19-132.dedicated.hosteurope.de/cgi-bin/asch'],
		     #'bbbike-vmz'                                => [6, 'http://ip78-137-103-246.pbiaas.com/cgi-bin/asch'],
		     #'lvps83-169-5-248.dedicated.hosteurope.de'  => [7, 'http://bbbike.lvps83-169-5-248.dedicated.hosteurope.de/cgi-bin/asch'],
		     '177.227.205.92.host.secureserver.net'      => [8, 'http://177.227.205.92.host.secureserver.net/cgi-bin/asch'],
		     'bbbike-pps-bookworm'                       => [9, 'http://bbbike-pps-bookworm/cgi-bin/asch'],
		    );
######################################################################
our $THIS_HOST_ID;

sub pre_init {
    Apache::Session::CountedStore->tree_init("/tmp/bbbike-sessions-$<","1");
}

sub tie_session {
    my $id = shift;

    # To retrieve a session file:
    #perl -MData::Dumper -MStorable=thaw -e '$content=do{open my $fh,$ARGV[0] or die;local$/;<$fh>}; warn Dumper thaw $content' file

    #my $dirlevels = 0;
    my $dirlevels = 1;
    my @l = localtime;
    my $date;
    if (0) {
	# daily counter
	$date = sprintf "%04d-%02d-%02d", $l[5]+1900, $l[4]+1, $l[3];
    } else {
	# weekly counter
	$date = strftime("%G-W%V", @l); # iso 8601 year-week
    }
    ## Make sure a different user for cgi-bin/mod_perl operation is used
    #my $directory = "/tmp/bbbike-sessions-" . $< . "-$date";
    ## No need for per-day/week directories,
    ## I have /tmp/coordssessions
    my $directory = "/tmp/bbbike-sessions-" . $<;
    ## Resetting the sessions daily/weekly:
    my $counterfile = "/tmp/bbbike-counter-" . $< . "-$date";
    #my $counterfile = "/tmp/bbbike-counter-" . $<;

#     require File::Spec;
#     open(OLDOUT, ">&STDOUT") or die $!;
#     open(STDOUT, ">&STDERR") or die $!;
#     Apache::Session::CountedStore->tree_init($directory, $dirlevels);
#     close STDOUT;
#     open(STDOUT, ">&OLDOUT") or die $!;

    my %sess;
    eval {
	if (!defined $THIS_HOST_ID) {
	    require Sys::Hostname;
	    my $hostname = Sys::Hostname::hostname();
	    if (exists $CLUSTER_DEFS{$hostname}) {
		$THIS_HOST_ID = $CLUSTER_DEFS{$hostname}->[0];
	    } else {
		$THIS_HOST_ID = 0; # defined, but false
	    }
	}
	tie %sess, 'Apache::Session::Counted', $id,
	    { Directory => $directory,
	      DirLevels => $dirlevels,
	      CounterFile => $counterfile,
	      AlwaysSave => 1,
	      ($THIS_HOST_ID ?
	       (
		HostID  => $THIS_HOST_ID,
		HostURL => sub {
		    my($host_id, $session_id) = @_;
		    for (values %CLUSTER_DEFS) {
			if ($_->[0] eq $host_id) {
			    return $_->[1] . '?' . $session_id;
			}
		    }
		    warn "Cannot handle host id <$host_id>";
		    undef;
		},
	       ) : ()
	      ),
	      Timeout => 10,
	    } or do {
		warn $! if $debug;
		return undef;
	    };
    };
    if ($@) { # I think this normally does not happen
	if (!defined $id) {
	    # this is fatal
	    die "Cannot create new session: $@";
	} else {
	    # may happen for old sessions, e.g. in links, so
	    # do not die
	    warn "Cannot load old session, maybe already garbage-collected: $@";
	}
    }
    if (defined $id && keys %sess == 1) {
	# we silently assume that the session is invalid
	return undef;
    }

    return \%sess;
}

1;

__END__

=head1 NOTES

To make the session files readable, do the following:

=over

=item This module stores the session files in a F</tmp> directory as
visible by the web server, which might be a private tmp (for example,
this is the standard case with apache2 running on a systemd system).
Best is to make this private directory readable by your user's group,
e.g.

    sudo chgrp $GROUP /tmp/systemd-private-...-apache2.service-...
    sudo chmod g+rx /tmp/systemd-private-...-apache2.service-...

=item Use a oneliner like this one (maybe replace "33" by the web
server uid, and split the session id into the front two hex digits and
the rest):

    perl -Mautodie -MStorable=thaw -MData::Dumper -e '$c = do { open my $fh, shift; local $/; <$fh> }; print Dumper thaw $c' /tmp/systemd-private-...-apache2.service-.../tmp/bbbike-sessions-33/$sessidfront/$sessidrest

=back

=cut
