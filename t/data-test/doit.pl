#!/usr/bin/perl
# -*- cperl -*-

use strict;
use warnings;
use FindBin;
use lib "$FindBin::RealBin/../..", "$FindBin::RealBin/../../lib";
use Cwd qw(abs_path);
use Doit;
use Doit::Log qw(info);
use IPC::Run qw(run);
use Strassen::Core;
use Strassen::Strasse;

my $doit = Doit->init;
$doit->add_component('file');
my $dir = $FindBin::RealBin;
my $root = abs_path("$dir/../..");
my $miscsrc = "$root/miscsrc";
my @empty_files = qw(
    Potsdam.coords.data gesperrt handicap_s handicap_l qualitaet_l
    landstrassen2 comments_danger comments_ferry comments_misc comments_mount
    comments_route comments_trafficjam comments_tram comments_scenic plaetze
    upgrade_scope_hint green wasserstrassen wasserumland wasserumland2
    orte orte2 orte_city inaccessible_strassen inaccessible_landstrassen
    ubahnhof sbahnhof rbahnhof ubahn sbahn rbahn ortsschilder berlin_ortsteile
    nolighting flaechen strassen_bab mount
);

sub stale {
    my($target, @deps) = @_;
    my $target_path = $target =~ m{^[/\\]} ? $target : "$dir/$target";
    return 1 if !-e $target_path;
    my $target_mtime = (stat($target_path))[9];
    for my $dep (@deps) {
        return 1 if !-e $dep || (stat($dep))[9] > $target_mtime;
    }
    0;
}

sub action_empty_files {
    $doit->create_file_if_nonexisting(map { "$dir/$_" } @empty_files);
    $doit->chmod(0644, map { "$dir/$_" } @empty_files);
}

sub action_strassen_cooked { action_cooked('strassen') }
sub action_landstrassen_cooked { action_cooked('landstrassen') }
sub action_landstrassen2_cooked { action_cooked('landstrassen2') }
sub action_fragezeichen_cooked { action_cooked('fragezeichen') }

sub action_cooked {
    my($base) = @_;
    my $target = "$base-cooked";
    if (stale($target, "$dir/$base", "$dir/inaccessible_landstrassen", $0)) {
        $doit->system($^X, "$miscsrc/create_cooked_bbd", '-o', "$dir/$target",
                      "$dir/$base", "$dir/inaccessible_landstrassen");
    }
}

my $coords = "$dir/Berlin.coords.data";
sub action_berlin_coords_data {
    if (stale('Berlin.coords.data', "$dir/strassen", $0)) {
        $doit->file_atomic_write($coords, sub {
            my($out) = @_;
            Strassen->new_stream("$dir/strassen")->read_stream(sub {
                my($r, $stream_dir) = @_;
                my($street, @cityparts) = Strasse::split_street_citypart($r->[0]);
                @cityparts = @{ $stream_dir->{citypart} } if !@cityparts && $stream_dir->{citypart};
                for my $citypart (@cityparts) {
                    next if $street =~ m{^\(};
                    print {$out} "$street|$citypart||$r->[1][0]\n"
                        or die "Cannot write Berlin.coords.data: $!";
                }
            });
            print {$out} "Unbekannter Weg|||9199,8823\n"
                or die "Cannot write Berlin.coords.data: $!";
        });
    }
}

sub action_oldnames {
    action_berlin_coords_data();
    if (stale('oldnames', "$dir/strassen", $coords, $0)) {
        my @cmd = ($^X, "$miscsrc/oldname2plz", '-datadir', $dir);
        if ($doit->is_dry_run && !-e $coords) {
            info "Skipping @cmd > $dir/oldnames in dry-run mode because $coords does not exist";
        } else {
            $doit->file_atomic_write("$dir/oldnames", sub {
                my($out) = @_;
                open my $in, '-|', @cmd or die "Cannot run @cmd: $!";
                while (<$in>) { print {$out} $_ or die "Cannot write oldnames: $!" }
                close $in or die "oldname2plz failed: $?";
            });
        }
    }
}

my $berlin_source = "$root/data/berlin";
sub action_berlin {
    if (stale('berlin', $berlin_source, $0)) {
        $doit->file_atomic_write("$dir/berlin", sub {
            my($out) = @_;
            open my $in, '<', $berlin_source or die "Cannot read $berlin_source: $!";
            while (<$in>) { print {$out} $_ or die "Cannot write berlin: $!" }
            close $in or die "Cannot close $berlin_source: $!";
        });
    }
}

sub action_all {
    action_empty_files();
    action_strassen_cooked();
    action_landstrassen_cooked();
    action_landstrassen2_cooked();
    action_fragezeichen_cooked();
    action_berlin_coords_data();
    action_oldnames();
    action_berlin();
}

sub action_wgs84_data {
    action_berlin_coords_data();
    action_empty_files();
    my $wgsdir = $ENV{WGS84_DATADIR} || "/tmp/test_wgs84_$<";
    $doit->make_path($wgsdir);
    $doit->chmod(0755, $wgsdir);
    for my $file (qw(strassen gesperrt)) {
        my $src = "$dir/$file";
        my $dest = "$wgsdir/$file";
        if (stale($dest, $src, $0)) {
            $doit->file_atomic_write($dest, sub {
                my($out) = @_;
                open my $in, '<', $src or die "Cannot read $src: $!";
                my $input = do { local $/; <$in> };
                close $in or die "Cannot close $src: $!";
                my $output;
                run([$^X, "$miscsrc/convert_coordsys", 'standard', 'polar'],
                    '<', \$input, '>', \$output)
                    or die "convert_coordsys failed for $src";
                print {$out} $output or die "Cannot write $dest: $!";
            });
        }
    }
    my @wgs_empty = map { "$wgsdir/$_" } (@empty_files, 'Berlin.coords.data');
    $doit->create_file_if_nonexisting(@wgs_empty);
    $doit->chmod(0644, @wgs_empty);
    $doit->file_atomic_write("$wgsdir/meta.dd", sub {
        my($meta) = @_;
        print {$meta} '$meta = { coordsys => q{wgs84}, };', "\n";
    });
}

my @actions = @ARGV ? @ARGV : ('all');
for my $action (@actions) {
    $action =~ s{[-.]}{_}g;
    my $sub = "action_$action";
    die "Action '$action' not defined\n" if !defined &$sub;
    no strict 'refs';
    &$sub();
}
