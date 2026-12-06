#!/usr/bin/env perl

use strict;
use warnings;
use utf8;
use FindBin;
use lib $FindBin::RealBin;
use Time::HiRes qw(time sleep);

use Getopt::Long;
use Test::More;

my $doit = $ENV{BBBIKE_TEST_WITH_MARIONETTE};
my $debug;
my $url = 'http://bbbike-pps-bookworm/cgi-bin/bbbikeleaflet.cgi?bm=B&zoom=17&lat=52.516475&lon=13.377399';
GetOptions(
           'doit' => \$doit,
           'debug' => \$debug,
           'url=s' => \$url,
          )
    or die "usage: $0 [-doit] [-debug] [-url ...]";

if (!$doit) {
    plan skip_all => 'Tests are skipped without -doit switch or BBBIKE_TEST_WITH_MARIONETTE';
}

plan 'no_plan';

require Firefox::Marionette;
require Firefox::Marionette::Profile;
my $profile = Firefox::Marionette::Profile->new;
$profile->set_value('general.useragent.extra.bbbike', 'BBBike-Test/1.0');
my $firefox = eval {
    Firefox::Marionette->new(
        debug => $debug,
        page_load => 30_000,
        script => 10_000,
        profile => $profile,
    );
};
if (!$firefox || $@) {
    fail "Could not start Firefox::Marionette: $@";
    done_testing;
    exit 1;
}

sub wait_for_js {
    my ($condition, $timeout) = @_;
    $timeout ||= 30;
    my $deadline = time + $timeout;
    while (time < $deadline) {
        my $result = eval { $firefox->script("return !!($condition);") };
        return 1 if !$@ && $result;
        sleep 0.1;
    }
    return 0;
}

my $ok = eval {
    $firefox->go($url);
    pass 'fetched BBBike Leaflet page';
    ok($firefox->has('//*[@id="map"]'), 'map element is present');
    ok(wait_for_js('window.map && window.routeLayer && map._loaded'), 'Leaflet map initialized');

    # The layer switcher is a real Leaflet control. Test each named base layer
    # by selecting its radio input and waiting for tiles from that layer.
    for my $base (qw(BBBike OSM), 'Berlin Aerial') {
        my $selected = $firefox->script(<<JS);
            var wanted = '$base';
            var labels = Array.from(document.querySelectorAll('.leaflet-control-layers-base label'));
            var label = labels.find(function (el) { return el.textContent.trim() === wanted; });
            if (!label) return false;
            label.querySelector('input').click();
            return true;
JS
        ok($selected, "found and selected $base basemap");
        my $tile_url = $base eq 'BBBike' ? 'tile.bbbike.org/osm/bbbike' :
                       $base eq 'OSM' ? 'tile.openstreetmap.org' : 'tiles.codefor.de/berlin/geoportal';
        ok(wait_for_js("Array.from(document.querySelectorAll('.leaflet-tile')).some(function (img) { return img.complete && img.naturalWidth > 0 && img.src.indexOf('$tile_url') >= 0; })", 45),
           "$base basemap loaded map tiles");
    }

    my $overlay_selected = $firefox->script(<<'JS');
        var labels = Array.from(document.querySelectorAll('.leaflet-control-layers-overlays label'));
        var label = labels.find(function (el) {
            var text = el.textContent.trim().toLowerCase();
            return text.indexOf('qualität') >= 0 || text.indexOf('quality') >= 0;
        });
        if (!label) return false;
        label.querySelector('input').click();
        return true;
JS
    ok($overlay_selected, 'found and enabled Qualität overlay');
    ok(wait_for_js("Array.from(document.querySelectorAll('.leaflet-control-layers-overlays label')).some(function (el) { return /qualit.t|quality/i.test(el.textContent) && el.querySelector('input').checked; })", 15),
       'Qualität overlay is active');
    ok(wait_for_js("Array.from(document.querySelectorAll('.leaflet-tile')).some(function (img) { return img.complete && img.naturalWidth > 0 && img.src.indexOf('bbbike-smoothness') >= 0; })", 45),
       'Qualität overlay loaded tiles');

    # Send genuine map double-click events at two nearby screen positions. This
    # exercises Leaflet's configured dblclick handler and the asynchronous route API.
    my $click_result = $firefox->script(<<'JS');
        var rect = document.getElementById('map').getBoundingClientRect();
        function dbl(x, y) {
            var ev = new MouseEvent('dblclick', {bubbles:true, cancelable:true, view:window,
                clientX:x, clientY:y, button:0, buttons:1});
            document.elementFromPoint(x, y).dispatchEvent(ev);
        }
        dbl(rect.left + rect.width * 0.47, rect.top + rect.height * 0.50);
        return true;
JS
    ok($click_result, 'sent first map double-click for route start');
    ok(wait_for_js('window.startMarker && map.hasLayer(window.startMarker)', 10), 'start flag is displayed');
    $firefox->script(<<'JS');
        var rect = document.getElementById('map').getBoundingClientRect();
        var x = rect.left + rect.width * 0.53, y = rect.top + rect.height * 0.50;
        document.elementFromPoint(x, y).dispatchEvent(new MouseEvent('dblclick', {bubbles:true,
            cancelable:true, view:window, clientX:x, clientY:y, button:0, buttons:1}));
JS
    ok(wait_for_js('window.goalMarker && map.hasLayer(window.goalMarker)', 10), 'goal flag is displayed');
    ok(wait_for_js("routeLayer.getLayers().length > 0", 60), 'route calculation returned a route');
    ok(wait_for_js(q{Array.from(document.querySelectorAll('.leaflet-overlay-pane path')).some(function (path) {
        var stroke = getComputedStyle(path).stroke;
        return stroke === 'rgb(0, 51, 255)' || stroke === 'rgb(51, 136, 255)';
    })}, 10),
       'calculated route is drawn in blue');
};
if (!$ok) {
    fail "Marionette test failed: $@";
}

$firefox->quit() unless $debug;
done_testing;
