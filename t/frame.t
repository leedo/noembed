use strict;
use warnings;
use utf8;

use Test::More;
use Plack::Test;
use HTTP::Request::Common;
use URI::Escape;
use Encode ();
use Noembed::Test ();

# /frame serves an embed's html as a page of its own, for clients to show
# in an iframe on noembed's origin rather than run it in theirs.

no warnings 'redefine';
local *Noembed::Util::http_get = \&Noembed::Test::_local_http_get;

my $app = do "./bin/noembed.psgi" or die $@ || $!;
my $post = "https://bsky.app/profile/bsky.app/post/3l6oveex3ii2l";

test_psgi $app, sub {
  my $cb = shift;

  subtest "embed page" => sub {
    my $res = $cb->(GET "/frame?url=" . uri_escape($post) . "&color=" . uri_escape("rgb(1, 2, 3)"));
    my $body = Encode::decode_utf8($res->content);

    is $res->code, 200;
    like $res->header("Content-Type"), qr{^text/html; charset=utf-8};
    is $res->header("Surrogate-Key"), "bluesky", "surrogate key from the provider";
    like $body, qr{^<!doctype html>}i;
    like $body, qr{<base target="_blank">}, "links open outside the frame";
    like $body, qr{<blockquote class="bluesky-embed" data-bluesky-uri="at://did:plc:}, "the embed's html";
    like $body, qr{<script async src="https://embed\.bsky\.app/static/embed\.js"}, "its scripts";
    like $body, qr{👋}, "utf-8";
    like $body, qr{color: rgb\(1, 2, 3\)}, "text color from the client";
    like $body, qr{parent\.postMessage\(\{\s*noembed_frame_height:}, "reports its height";
  };

  subtest "color is checked" => sub {
    my $color = "red}</style><script>alert(1)</script>";
    my $res = $cb->(GET "/frame?url=" . uri_escape($post) . "&color=" . uri_escape($color));
    is $res->code, 200;
    unlike $res->content, qr{alert\(1\)}, "not injected";
  };

  # A frame whose color-scheme differs from its parent's gets an opaque
  # backdrop, so the page takes the client's.
  subtest "color scheme" => sub {
    my $res = $cb->(GET "/frame?url=" . uri_escape($post) . "&scheme=dark");
    like $res->content, qr{:root \{ color-scheme: dark; \}}, "client's scheme";

    $res = $cb->(GET "/frame?url=" . uri_escape($post) . "&scheme=" . uri_escape("light dark"));
    like $res->content, qr{:root \{ color-scheme: light dark; \}}, "a list of schemes";

    $res = $cb->(GET "/frame?url=" . uri_escape($post) . "&scheme=" . uri_escape("dark;}</style><b>x"));
    unlike $res->content, qr{<b>x}, "not injected";
    like $res->content, qr{:root \{ color-scheme: normal; \}}, "falls back to normal";
  };

  subtest "error" => sub {
    my $url = "https://bsky.app/profile/bsky.app/post/3zzzzzzzzzzzz";
    my $res = $cb->(GET "/frame?url=" . uri_escape($url));
    is $res->code, 200;
    like $res->header("Content-Type"), qr{^text/html};
    like $res->content, qr{<a href="\Q$url\E">\Q$url\E</a>}, "links to the url";
    unlike $res->content, qr{bluesky-embed};
  };

  subtest "no matching provider" => sub {
    my $url = "https://example.com/<script>";
    my $res = $cb->(GET "/frame?url=" . uri_escape($url));
    is $res->code, 200;
    unlike $res->content, qr{example\.com/<script>}, "url is escaped";
    like $res->content, qr{https://example\.com/&lt;script&gt;};
  };
};

done_testing;
