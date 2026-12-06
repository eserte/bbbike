#!/usr/bin/env perl

use strict;
use warnings;
use FindBin;
use lib $FindBin::RealBin;

use Getopt::Long;
use Test::More;

use BBBikeTest qw($mapserverstaticurl);

if ($ENV{BBBIKE_TEST_SKIP_MAPSERVER}) {
    plan skip_all => 'Skipping mapserver-related tests';
    exit;
}

my $doit = $ENV{BBBIKE_TEST_WITH_MARIONETTE};
my $debug;
my $root_url = "$mapserverstaticurl/brb/radroute.html";
# To test on bbbike-pps-* call with:
#
#    perl t/radrouten-marionette.t -doit -rooturl http://bbbike-pps-bookworm/mapserver/brb/radroute.html
#
GetOptions(
           "doit" => \$doit,
           "debug" => \$debug,
           "rooturl=s" => \$root_url,
          )
    or die "usage: $0 [-doit] [-debug] [-rooturl ...]";

if (!$doit) {
    plan skip_all => 'Tests are skipped without -doit switch';
    exit 0;
}

plan 'no_plan';

require Firefox::Marionette;
my $firefox = eval {
    Firefox::Marionette->new(
        debug => $debug,
        page_load => 120_000,
    );
};
if (!$firefox || $@) {
    fail "Could not start Firefox::Marionette: $@";
    done_testing;
    exit 1;
}

eval {
    $firefox->go($root_url);
    pass 'fetched radrouten page';

    my $bu_xpath = '//a[contains(.,"Berlin - Usedom")]';
    my $form_xpath = '//input[@name="routetitle" and @value="Berlin - Usedom"]/ancestor::form';
    my $leaflet_button_xpath = $form_xpath . '//input[@type="submit" and contains(@value, "Leaflet")]';
    my $mapserver_button_xpath = $form_xpath . '//input[@type="submit" and contains(@value, "Mapserver")]';
    my $routelist_button_xpath = $form_xpath . '//input[@type="submit" and contains(@value, "Routenliste")]';

    ok($firefox->has($bu_xpath), 'found Berlin - Usedom route');
    ok($firefox->has($form_xpath), 'found associated form');

    # Leaflet
    ok($firefox->has($leaflet_button_xpath), 'found leaflet button');
    $firefox->find($leaflet_button_xpath)->click();
    $firefox->await(sub { $firefox->uri->as_string =~ m{/bbbikeleaflet\.cgi} });
    like($firefox->uri->as_string, qr{/bbbikeleaflet\.cgi}, 'on leaflet map');
    my $center = $firefox->script('return String(window.map.getCenter());');
    like($center, qr{^LatLng\(53\.\d+, 13\.\d+\)$}, 'center looks reasonable');
    is($firefox->script('return String(window.routeLayer);'), '[object Object]', 'routeLayer set');

    $firefox->go($root_url);

    # Mapserver
    ok($firefox->has($mapserver_button_xpath), 'found mapserver button');
    $firefox->find($mapserver_button_xpath)->click();
    $firefox->await(sub { $firefox->uri->as_string =~ m{/mapserv.*layer=route} });
    like($firefox->uri->as_string, qr{/mapserv.*layer=route}, 'on mapserver map, with route layer');
    ok($firefox->is_selected($firefox->find('//input[@type="checkbox" and @name="layer" and @value="route"]')),
       'route layer is checked');

    $firefox->go($root_url);

    # BBBike route list
    ok($firefox->has($routelist_button_xpath), 'found routelist button');
    $firefox->find($routelist_button_xpath)->click();
    $firefox->await(sub { $firefox->uri->as_string =~ m{/bbbike\.cgi} });
    like($firefox->uri->as_string, qr{/bbbike\.cgi}, 'on bbbike');
    my $body = $firefox->script('return document.body.innerText;');
    like($body, qr/Berlin - Usedom/, 'route list contains Berlin - Usedom');
    like($body, qr/Sch.nhauser Allee/, 'route list contains Schonhauser Allee');
    like($body, qr/Bernau/, 'route list contains Bernau');
    like($body, qr/Joachimsthal/, 'route list contains Joachimsthal');
    like($body, qr/Prenzlau/, 'route list contains Prenzlau');
    like($body, qr/Ahlbeck/, 'route list contains Ahlbeck');
};
if ($@) {
    fail "Marionette test failed: $@";
}

$firefox->quit() unless $debug;
