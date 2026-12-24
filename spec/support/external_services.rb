RSpec.configure do |config|
  config.before do
    # Fail loudly if a spec reaches YouTube, Apple, Spotify or Discogs without stubbing it explicitly.
    allow_any_instance_of(Camerton::MusicBrainz).to receive(:request).and_raise("Unstubbed MusicBrainz request in spec")
    allow_any_instance_of(Camerton::SpotifyPage).to receive(:request).and_raise("Unstubbed Spotify request in spec")
    allow_any_instance_of(Camerton::YoutubeOembed).to receive(:request).and_raise("Unstubbed YouTube oEmbed request in spec")
    allow_any_instance_of(Camerton::YoutubePage).to receive(:request).and_raise("Unstubbed YouTube page request in spec")
    allow_any_instance_of(Camerton::Itunes).to receive(:request).and_raise("Unstubbed iTunes request in spec")
    allow_any_instance_of(Camerton::Discogs).to receive(:request).and_raise("Unstubbed Discogs request in spec")
  end
end
