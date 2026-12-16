#!/usr/bin/env perl

# Records the upstream responses the given embed URLs need, so tests run
# with local => 1 can replay them:
#
#   perl -Ilib t/bin/record-responses.pl https://bsky.app/profile/...

use strict;
use warnings;

use Noembed::Config;
use Noembed::App;
use Noembed::Request;
use Noembed::Util;
use File::Path qw/make_path/;
use Digest::SHA1 qw/sha1_hex/;
use HTTP::Message::PSGI;
use HTTP::Request;
use URI::Escape;
use JSON;

die "usage: $0 URL...\n" unless @ARGV;

my $orig = \&Noembed::Util::http_get;
no warnings 'redefine';
local *Noembed::Util::http_get = sub {
  my ($class, $url) = @_;
  my $hash = sha1_hex $url;

  my $res = $orig->($class, $url);
  make_path "t/data/responses/$hash";

  open my $head_fh, ">", "t/data/responses/$hash/head" or die $!;
  print $head_fh encode_json [ $res->code, $res->message, [ $res->flatten ] ];

  open my $body_fh, ">", "t/data/responses/$hash/body" or die $!;
  binmode($body_fh);
  print $body_fh $res->content;

  print "$url -> t/data/responses/$hash (", $res->code, ")\n";
  return $res;
};

my $noembed = Noembed::App->new(Noembed::Config->new("config.json"));

for my $url (@ARGV) {
  my $env = HTTP::Request->new(GET => "/embed?url=" . uri_escape($url))->to_psgi;
  $noembed->handle_request(Noembed::Request->new($env));
}
