package Noembed::App;

use Module::Find ();
use Class::Load;
use Text::MicroTemplate::File;
use JSON::XS;
use Cache::Memcached::Fast;
use Storable qw(freeze thaw);
use Encode ();

use Noembed::Util;
use Noembed::Request;
use LWP::UserAgent;

sub new {
  my ($class, $config) = @_;
  my $self = bless {
    config    => $config,
    providers => [],
    shorturls => [],
  }, $class;

  $self->load_providers;

  return $self;
}

sub cache {
  my $self = shift;

  # MEMCACHED is memcached's host:port (the Dockerfile sets the default)
  $self->{cache} ||= Cache::Memcached::Fast->new(
    {
      servers => [$ENV{MEMCACHED} || "127.0.0.1:11211"]
    }
  );
  $self->{cache};
}

sub render {
  my $self = shift;
  my $template = $self->template;
  $self->{render} ||= sub {
    $template->render_file(@_)->as_string;
  };
}

# The first provider whose pattern matches a URL handles it, so the order
# is fixed rather than readdir's, which differs between filesystems. The
# generic oEmbed provider goes last: oembed.com's registry, which it loads,
# overlaps providers of our own (e.g. Bluesky).
sub load_providers {
  my $self = shift;
  my $generic = "Noembed::Provider::oEmbed";
  my @classes = sort grep { $_ ne $generic } Module::Find::findsubmod("Noembed::Provider");
  $self->load_provider($_) for @classes, $generic;
}

sub load_provider {
  my ($self, $class) = @_;

  my ($success, $error) = Class::Load::try_load_class($class);
  if (!$success) {
    warn "Could not load provider $class: $_";
    return;
  }

  my $provider = eval {
    $class->new(
      render => $self->render,
      image_prefix => $self->config->{image_prefix},
      share_dir => $self->config->{share_dir},
    )
  };
  if ($@) {
    warn "Could not initialize provider $class, disabling: $@";
    return;
  }
  push @{ $self->{providers} }, $provider;
  push @{ $self->{shorturls} }, map {qr{$_}} $provider->shorturls;
}

sub template {
  my $self = shift;
  $self->{template} ||= Text::MicroTemplate::File->new(
    include_path => [ $self->config->{share_dir} . "/templates" ],
    use_cache    => 2
  );
}

sub handle_request {
  my ($self, $req) = @_;
  my $res = eval { $self->handle_url($req) };
  if (my $error = $@) {
    return error_res($error, $req);
  }

  return $res;
}

sub handle_url {
  my ($self, $req) = @_;

  die "url parameter is required" unless $req->url;

  if ($self->is_shorturl($req->url)) {
    my $redirect = $last_url = $req->url;
    my $redirects = 0;

    do {
      $last_url = $redirect;
      $redirect = Noembed::Util->http_resolve($redirect);
    } while ($redirects++ < 7 and $last_url ne $redirect);

    $req->url($redirect);
  }
 
  if (my $provider = $self->find_provider($req)) {
    return $self->download($provider, $req);
  }

  die "no matching providers found";
}

sub download {
  my ($self, $provider, $req) = @_;
  my $url = $provider->request_url($req);
  my $res;

  if (my $cache = $self->cache->get($url)) {
    $res = thaw($cache);
  }
  else {
    $res = Noembed::Util->http_get($url);
    $self->cache->set($url, freeze($res));
  }

  if ($res->code == 200) {
    my $data = $provider->finalize($req, $res);
    return json_res(
      $data,
      "surrogate-key" => lc $provider->provider_name,
      "surrogate-control" => 60 * 60 * 24 * 100,
    );
  }
  elsif ($res->code =~ /^40[0-9]$/) {
    return json_res(
      {
        error => $res->status_line,
        url   => $req->url,
      },
      "surrogate-key" => lc $provider->provider_name,
      "surrogate-control" => 60 * 30,
    );
  }
  else {
    warn "error processing " . $req->url. " : ". $res->status_line;
    die $res->status_line;
  }
}

sub error_res{
  my ($message, $req) = @_;

  #$message =~ s/at .+?\.pm line.+//;

  return json_res({
    error => ($message || "unknown error"),
    url   => $req->url,
  }, 'Cache-Control', 'no-cache');
}

sub json_res{
  my ($data, @headers) = @_;
  my $body = JSON::XS::encode_json $data;

  [
    200,
    [
      @headers,
      'Content-Type', 'text/javascript; charset=utf-8',
      'Content-Length', length $body
    ],
    [$body]
  ];
}

# The embed for the url as a page of its own, for a client to show in an
# iframe: its scripts then run on noembed's origin, away from the client's
# page, cookies and storage. The page tells its parent its height with
# postMessage({noembed_frame_height}). A color parameter, rgb() or a hex
# color, sets the text color so plain html matches the client's theme. A
# scheme parameter sets color-scheme: a frame whose scheme differs from
# its parent's gets an opaque backdrop instead of a transparent one.
sub frame_response {
  my ($self, $req) = @_;

  my $res = $self->handle_request($req);
  my $data = JSON::XS::decode_json($res->[2][0]);

  my $color = $req->parameters->{color} // "";
  $color = "inherit" unless $color =~ /^(?:#[0-9a-fA-F]{3,8}|rgba?\([0-9., ]+\))$/;

  my $scheme = $req->parameters->{scheme} // "";
  $scheme = "normal" unless $scheme =~ /^(?:normal|(?:light|dark)(?: (?:light|dark))?)$/;

  my $html;
  if (defined $data->{html} and !defined $data->{error}) {
    $html = $data->{html};
  }
  else {
    my $url = html_escape($req->url // "");
    $html = qq{<a href="$url">$url</a>};
  }

  my $body = Encode::encode_utf8(<<"EOF");
<!doctype html>
<html>
<head>
<meta charset="utf-8">
<base target="_blank">
<style>
  :root { color-scheme: $scheme; }
  html, body { margin: 0; padding: 0; background: transparent; }
  body { display: flow-root; color: $color; font-family: sans-serif; overflow-wrap: anywhere; }
</style>
</head>
<body>
$html
<script>
(function() {
  var body = document.body, last;
  function report() {
    var height = Math.ceil(body.getBoundingClientRect().height);
    if (height === last) return;
    last = height;
    parent.postMessage({ noembed_frame_height: height }, "*");
  }
  new ResizeObserver(report).observe(body);
  window.addEventListener("load", report);
})();
</script>
</body>
</html>
EOF

  my %headers = @{ $res->[1] };
  delete @headers{qw/Content-Type Content-Length/};

  return [
    200,
    [
      %headers,
      'Content-Type', 'text/html; charset=utf-8',
      'Content-Length', length $body,
    ],
    [$body],
  ];
}

sub html_escape {
  my $s = shift;
  $s =~ s/&/&amp;/g;
  $s =~ s/</&lt;/g;
  $s =~ s/>/&gt;/g;
  $s =~ s/"/&quot;/g;
  $s =~ s/'/&#39;/g;
  return $s;
}

sub providers_response {
  my ($self, $env) = @_;
  my $providers = [ map {
    +{
      name     => $_->provider_name,
      patterns => [$_->patterns, $_->shorturls],
    }
  } @{$self->{providers}} ];

  return json_res($providers, "surrogate-key" => "providers");
}

sub is_shorturl {
  my ($self, $url) = @_;

  for my $re (@{$self->{shorturls}}) {
    return 1 if $url =~ $re;
  }

  return 0;
}

sub find_provider {
  my ($self, $req) = @_;

  for my $provider (@{$self->{providers}}) {
    return $provider if $provider->matches($req);
  }

  return ();
}

sub config {
  my $self = shift;
  $self->{config};
}

1;
