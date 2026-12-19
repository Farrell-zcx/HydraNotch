#!/usr/bin/perl
use strict;
use warnings;
use DynaLoader;

my $dylib = $ARGV[0] or die "Missing dylib path\n";
my $libref = DynaLoader::dl_load_file($dylib, 0x01)
    or die "dl_load_file failed: " . DynaLoader::dl_error() . "\n";
my $sym = DynaLoader::dl_find_symbol($libref, "hydra_mr_entry")
    or die "dl_find_symbol failed\n";
DynaLoader::dl_install_xsub("HydraMR::run", $sym, $dylib);
HydraMR::run();
