package Noembed::Provider::Bluesky;

use parent 'Noembed::oEmbedProvider';

# The profile is a handle (which may be a custom domain) or a DID.
sub patterns { 'https?://(?:www\.)?bsky\.app/profile/([^/?#]+)/post/([^/?#]+)' }

sub build_url {
  my ($self, $req) = @_;
  my $captures = $req->captures;
  $req->url(sprintf "https://bsky.app/profile/%s/post/%s", @$captures);
  $self->SUPER::build_url($req);
}

sub provider_name { "Bluesky" }
sub oembed_url { "https://embed.bsky.app/oembed" }

1;
