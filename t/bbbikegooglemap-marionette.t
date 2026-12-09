#!/usr/bin/env perl

use strict;
use warnings;
use utf8;
use FindBin;
use lib $FindBin::RealBin;
use Time::HiRes qw(time sleep);

use Getopt::Long;
use URI ();
use URI::QueryParam ();
use Test::More;

use BBBikeTest qw($cgidir maybe_skip_mail_sending_tests);

use constant GOOGLEMAPS_GEOCODING_WORKS => 0;

my $doit = $ENV{BBBIKE_TEST_WITH_MARIONETTE};
my $debug;
my $baseurl = 'bbbikegooglemap.cgi';
my $with_jscover;
GetOptions(
           'doit' => \$doit,
           'debug' => \$debug,
           'baseurl=s' => \$baseurl,
           'with-jscover' => \$with_jscover,
          )
    or die "usage: $0 [-doit] [-debug] [-baseurl ...]";

if (!$doit) {
    plan skip_all => 'Tests are skipped without -doit switch or BBBIKE_TEST_WITH_MARIONETTE';
}

plan 'no_plan';

require Firefox::Marionette;
my $firefox = eval {
    Firefox::Marionette->new(
        debug => $debug,
        page_load => 30_000,
        script => 10_000,
    );
};
if (!$firefox || $@) {
    fail "Could not start Firefox::Marionette: $@";
    done_testing;
    exit 1;
}

sub wait_for_js {
    my ($condition, $timeout) = @_;
    $timeout ||= 10;
    my $deadline = time + $timeout;
    while (time < $deadline) {
        my $result = eval { $firefox->script("return !!($condition);") };
        return 1 if !$@ && $result;
        sleep 0.1;
    }
    return 0;
}

sub click_xpath { $firefox->find(shift)->click }
sub body_text { $firefox->script('return document.body.innerText;') || '' }
sub element_text {
    my ($id) = @_;
    return $firefox->script('var e=document.getElementById(' . _js_quote($id) . '); return e ? e.innerText : "";');
}
sub _js_quote {
    my ($s) = @_;
    $s =~ s/\\/\\\\/g;
    $s =~ s/'/\\'/g;
    return "'$s'";
}
sub fill {
    my ($locator, $value) = @_;
    my $el = $firefox->find($locator);
    $el->clear;
    $el->type($value);
}
sub click_map_at {
    my ($lat, $lng) = @_;
    $firefox->script('window.onClick({latLng:new window.google.maps.LatLng(' . $lat . ',' . $lng . ')})');
}
sub dismiss_google_dialog {
    return $firefox->script(<<'JS');
        var dialog = Array.from(document.querySelectorAll('[role="dialog"], .gm-err-container, .gm-style-iw-c'))
            .find(function (el) { return /google maps|api key|development purposes/i.test(el.innerText || ''); });
        if (!dialog) return false;
        var button = Array.from(dialog.querySelectorAll('button, [role="button"]'))
            .find(function (el) { return /^(ok|dismiss|close|got it)$/i.test((el.innerText || el.getAttribute('aria-label') || '').trim()); });
        if (!button) return false;
        button.click();
        return true;
JS
}

my $ok = eval {
    if ($with_jscover) {
        $firefox->go('http://localhost:8080/jscoverage.html');
        fill('id=location', 'http://localhost:8080/index.html');
        my @initial_windows = $firefox->window_handles;
        $firefox->find('id=openInWindowButton')->click;
        $firefox->await(sub { scalar($firefox->window_handles) > scalar(@initial_windows) });
        my @windows = $firefox->window_handles;
        $firefox->switch_to_window($windows[-1]);
    } else {
        $firefox->go("$cgidir/$baseurl");
    }
    pass 'fetched bbbike+googlemap';
    dismiss_google_dialog();
    ok($firefox->has('//*[@id="map"]'), 'map element is present');

    SKIP: {
        skip 'Geocoding probably does not work', 1 if !GOOGLEMAPS_GEOCODING_WORKS;
        my $geocode_text = '//*[@name="geocodeAddress"]';
        my $geocode_button = "$geocode_text/../..//button";
        click_xpath($geocode_button);
        ok(wait_for_js('window.alert', 2), 'empty address rejected');
        $firefox->accept_alert;
        fill($geocode_text, 'ThIsAddressDoesNotExistReallyNotNeeneenee...');
        click_xpath($geocode_button);
        ok(wait_for_js('window.alert', 10), 'invalid address rejected');
        $firefox->accept_alert;
        fill($geocode_text, 'Wallstraße 14');
        click_xpath($geocode_button);
        fill($geocode_text, 'Neue Grünstraße');
        click_xpath($geocode_button);
    }

    click_xpath('//*[@id="mapmode_browse"]');
    click_xpath('//*[@id="mapmode_addroute"]');
    click_xpath('//*[@id="mapmode_search"]');

    click_map_at(52.5, 13.5);
    click_map_at(52.5, 13.4);
    ok(wait_for_js('document.getElementById("wpt") && /Markgrafendamm/.test(document.getElementById("wpt").innerText)'),
       'route search returned the first street');
    like(element_text('wpt'), qr/Markgrafendamm/, 'first street is shown');
    my $return_clicked = $firefox->script(<<'JS');
        var node = Array.from(document.querySelectorAll('#wpt *')).find(function (el) {
            return el.children.length === 0 && el.textContent.trim().indexOf('ckweg') >= 0;
        });
        if (!node) return false;
        node.click();
        return true;
JS
    ok($return_clicked, 'clicked return route link');
    ok(wait_for_js('document.getElementById("wpt") && /angekommen.*Sewan/.test(document.getElementById("wpt").innerText)'),
       'return route search completed');
    like(element_text('wpt'), qr/angekommen.*Sewan/, 'return route is shown');
    click_xpath('//*[@id="wpt"]//*[.="gleiche Suche in BBBike"]');
    $firefox->await(sub { $firefox->uri->as_string =~ /bbbike\.cgi/ });
    like(body_text(), qr/Route von .* bis.*(?:Sewanstr|Neuenburger)/, 'route opened in BBBike');
    $firefox->back;
    $firefox->await(sub { $firefox->uri->as_string =~ /\Q$baseurl\E/ });

    click_xpath('//*[@id="mapmode_search"]');
    click_map_at(52.471557,13.384699);
    click_map_at(52.471176,13.422007);
    ok(wait_for_js('document.getElementById("wpt") && /Tempelhof/.test(document.getElementById("wpt").innerText)'),
       'second route search returned Tempelhof');
    like(element_text('wpt'), qr/Tempelhof/, 'Tempelhof route is shown');

    click_xpath('//*[@id="mapmode_addroute"]');
    click_map_at(52.471557,13.384699);
    click_map_at(52.471176,13.422007);
    click_xpath('//*[.="Route löschen"]');
    click_xpath('//*[.="Route wiederherstellen"]');
    click_xpath('//*[.="Letzten Punkt löschen"]');
    click_xpath('//*[.="Kommentar zu Route und Waypoints senden"]');
    fill('//*[@name="comment"]', 'TEST IGNORE (created by bbbikegooglemap-marionette.t)');
    fill('//*[@name="author"]', 'TEST IGNORE');
    click_xpath('//*[.="Senden"]');
 SKIP: {
	my $mail_result = wait_for_js('document.getElementById("answer") && /Danke, der folgende Kommentar/.test(document.getElementById("answer").innerText)');
	maybe_skip_mail_sending_tests;
	ok($mail_result, 'comment was accepted');
    }
    my $coord_text = '//*[@name="wpt_or_trk"]';
    my $coord_button = "$coord_text/../..//button";
    my $polar = '//*[@name="coordsystem" and @value="polar"]';
    fill($coord_text, '8000,8000');
    click_xpath($coord_button);
    $firefox->await(sub { $firefox->uri->as_string =~ /\Q$baseurl\E\?/ });
    my $loc = $firefox->uri->as_string;
    like($loc, qr/^\Q$cgidir\/$baseurl?/, 'still on a bbbikegooglemap page');
    my $u = URI->new($loc);
    is scalar($u->query_param('wpt_or_trk')), '8000,8000', 'expected coordinate';
    is scalar($u->query_param('coordsystem')), 'bbbike', 'expected coordsystem';

    $firefox->find($polar)->click;
    fill($coord_text, '13.4,52.5');
    click_xpath($coord_button);
    $firefox->await(sub { $firefox->uri->as_string =~ /\Q$baseurl\E\?/ });
    $u = URI->new($firefox->uri->as_string);
    is scalar($u->query_param('wpt_or_trk')), '13.4,52.5', 'expected polar coordinate';
    is scalar($u->query_param('coordsystem')), 'polar', 'expected polar coordsystem';

    fill($coord_text, '13.4,52.5 13.5,52.5');
    click_xpath($coord_button);
    $firefox->await(sub { $firefox->uri->as_string =~ /\Q$baseurl\E\?/ });
    $u = URI->new($firefox->uri->as_string);
    is scalar($u->query_param('wpt_or_trk')), '13.4,52.5 13.5,52.5', 'expected multiple polar coordinates';
};
if (!$ok) {
    fail "Marionette test failed: $@";
}

$firefox->quit() unless $debug;
