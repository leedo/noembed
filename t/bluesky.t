use Noembed::Test;
use Test::More;
use utf8;

# Responses are recorded under t/data/responses; see t/bin/gen-bluesky.pl.

test_embed
  local => 1,
  url => "https://bsky.app/profile/bsky.app/post/3l6oveex3ii2l",
  callback => sub {
    my $data = shift;
    subtest "text post" => sub {
      is $data->{error}, undef, "no error";
      is $data->{provider_name}, "Bluesky";
      is $data->{type}, "rich";
      is $data->{title}, "Bluesky (\@bsky.app)";
      is $data->{author_name}, "Bluesky (\@bsky.app)";
      is $data->{author_url}, "https://bsky.app/profile/bsky.app";
      like $data->{description}, qr/^👋  Bluesky is an open social network/;
      is $data->{thumbnail_url}, undef, "no thumbnail";
      is $data->{url}, "https://bsky.app/profile/bsky.app/post/3l6oveex3ii2l";
      like $data->{html}, qr/Bluesky is an open social network/;
      like $data->{html}, qr/We share Bluesky updates &amp; news/, "text is escaped";
      # what Bluesky's embed.js turns into its interactive post
      like $data->{html},
        qr{<blockquote class="bluesky-embed" data-bluesky-uri="at://did:plc:z72i7hdynmk6r22z27h6tvur/app\.bsky\.feed\.post/3l6oveex3ii2l" data-bluesky-cid="bafyreicnt42y6vo6pfpvyro234ac4o6ijug6adwwrh7awflgrqlt4zibxq">},
        "blockquote for embed.js";
      like $data->{html},
        qr{<script async src="https://embed\.bsky\.app/static/embed\.js" charset="utf-8"></script>},
        "embed.js";
    };
  };

test_embed
  local => 1,
  url => "https://bsky.app/profile/bsky.app/post/3mxu3hsnebc2v",
  callback => sub {
    my $data = shift;
    subtest "image post" => sub {
      is $data->{error}, undef, "no error";
      is $data->{title}, "Bluesky (\@bsky.app)";
      is $data->{description}, "saw some cool clouds today";
      like $data->{thumbnail_url}, qr{^https://cdn\.bsky\.app/img/feed_thumbnail/};
      like $data->{html}, qr{<img[^>]+cdn\.bsky\.app}, "image in html";
    };
  };

test_embed
  local => 1,
  url => "https://bsky.app/profile/bsky.app/post/3n4pwhcnzok2b",
  callback => sub {
    my $data = shift;
    subtest "video post" => sub {
      is $data->{error}, undef, "no error";
      like $data->{description}, qr/^Post editing is here in beta!/;
      like $data->{thumbnail_url}, qr{^https://video\.(?:bsky\.app|cdn\.bsky\.app)/.+thumbnail},
        "video thumbnail";
    };
  };

test_embed
  local => 1,
  url => "https://bsky.app/profile/bsky.app/post/3zzzzzzzzzzzz",
  callback => sub {
    my $data = shift;
    subtest "missing post" => sub {
      like $data->{error}, qr/^400/, "upstream error is passed on";
    };
  };

done_testing;
