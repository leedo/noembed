use Test::More;
use Noembed::Config;
use Noembed::App;

# Providers load in a fixed order, whatever order the filesystem lists
# them in, with the generic oEmbed provider (fed by oembed.com's registry,
# which overlaps providers of our own, e.g. Bluesky) last.

my $app = Noembed::App->new(Noembed::Config->new("config.json"));
my @names = map ref, @{ $app->{providers} };

is $names[-1], "Noembed::Provider::oEmbed", "generic oEmbed provider is last";
is_deeply [ @names[0 .. $#names - 1] ], [ sort @names[0 .. $#names - 1] ],
  "the rest are sorted";

done_testing;
