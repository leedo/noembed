package Noembed::Provider::Bluesky;

# Bluesky's oEmbed endpoint returns the post only as HTML, with no title,
# description or thumbnail, so this asks the public AppView API for the post
# instead and builds those fields from it.

use parent 'Noembed::Provider';

use JSON;
use URI;

# The profile is a handle (which may be a custom domain) or a DID.
sub patterns { 'https?://(?:www\.)?bsky\.app/profile/([^/?#]+)/post/([^/?#]+)' }

sub provider_name { "Bluesky" }

sub build_url {
  my ($self, $req) = @_;
  my ($actor, $rkey) = @{ $req->captures };
  $req->url("https://bsky.app/profile/$actor/post/$rkey");

  # getPostThread resolves a handle in the at:// URI; getPosts doesn't.
  my $uri = URI->new("https://public.api.bsky.app/xrpc/app.bsky.feed.getPostThread");
  $uri->query_form(
    uri          => "at://$actor/app.bsky.feed.post/$rkey",
    depth        => 0,
    parentHeight => 0,
  );
  return $uri;
}

sub serialize {
  my ($self, $body, $req) = @_;

  my $post = decode_json($body)->{thread}{post}
    or die "no post in Bluesky response";

  my $author = $post->{author};
  my $name = defined $author->{displayName} && length $author->{displayName}
    ? "$author->{displayName} (\@$author->{handle})"
    : "\@$author->{handle}";

  my @images = $self->images($post->{embed});

  return {
    title         => $name,
    author_name   => $name,
    author_url    => "https://bsky.app/profile/$author->{handle}",
    description   => $post->{record}{text},
    (@images ? (thumbnail_url => $images[0]{thumb}) : ()),
    html          => $self->render($post, $name, \@images, $req->url),
  };
}

# Thumbnails from a post's embed: its images, video poster or link card.
# A quote post with media keeps the media under "media".
sub images {
  my ($self, $embed) = @_;
  return () unless $embed;

  my $type = $embed->{'$type'} // "";

  if ($type eq "app.bsky.embed.images#view") {
    return map { { thumb => $_->{thumb}, alt => $_->{alt} } } @{ $embed->{images} || [] };
  }
  if ($type eq "app.bsky.embed.video#view" and $embed->{thumbnail}) {
    return { thumb => $embed->{thumbnail}, alt => $embed->{alt} };
  }
  if ($type eq "app.bsky.embed.external#view" and $embed->{external}{thumb}) {
    return { thumb => $embed->{external}{thumb}, alt => $embed->{external}{title} };
  }
  if ($type eq "app.bsky.embed.recordWithMedia#view") {
    return $self->images($embed->{media});
  }

  return ();
}

1;
