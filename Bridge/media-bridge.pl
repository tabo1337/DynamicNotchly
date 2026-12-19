# MediaBridge.dylib'i Apple'ın imzaladığı perl içinde çalıştırır (bkz. MediaBridge.m).
use strict;
use DynaLoader;
my $lib = DynaLoader::dl_load_file($ARGV[0], 0) or die "MediaBridge yuklenemedi: " . DynaLoader::dl_error() . "\n";
my $symbol = DynaLoader::dl_find_symbol($lib, "ni_stream") or die "ni_stream bulunamadi\n";
DynaLoader::dl_install_xsub("main::ni_stream", $symbol);
ni_stream();
