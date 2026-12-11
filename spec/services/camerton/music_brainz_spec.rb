require "rails_helper"

RSpec.describe Camerton::MusicBrainz do
  subject(:music_brainz) { described_class.new(sleeper: ->(seconds) { pauses << seconds }, clock: -> { times.shift || 1000.0 }) }

  let(:pauses) { [] }
  let(:times) { [] }

  # The pace is kept across instances (all jobs in the process share it).
  before { described_class.reset_pace }

  def musicbrainz_answers(*responses)
    allow(music_brainz).to receive(:request).and_return(*responses)
  end

  describe "#release_groups" do
    it "searches albums by title and artist, joining each one's artist credit" do
      musicbrainz_answers([ 200, {
        "release-groups" => [
          { "id" => "b886", "title" => "DAMN.", "artist-credit" => [ { "name" => "Kendrick Lamar" } ] },
          { "id" => "8cd8", "title" => "The DAMN Chronic Album", "artist-credit" => [
            { "name" => "DJ Critical Hype", "joinphrase" => ", " }, { "name" => "Kendrick Lamar", "joinphrase" => " & " }, { "name" => "Dr. Dre" }
          ] }
        ]
      }.to_json ])

      groups = music_brainz.release_groups(artist: "Kendrick Lamar", title: "DAMN.")

      expect(groups).to eq([
        { id: "b886", title: "DAMN.", artist: "Kendrick Lamar" },
        { id: "8cd8", title: "The DAMN Chronic Album", artist: "DJ Critical Hype, Kendrick Lamar & Dr. Dre" }
      ])
      expect(music_brainz).to have_received(:request).with(URI(
        "https://musicbrainz.org/ws/2/release-group?" +
        URI.encode_www_form(query: 'releasegroup:"DAMN." AND artist:"Kendrick Lamar"', limit: 5, fmt: "json")
      ))
    end

    it "escapes quotes and backslashes inside the search phrases" do
      musicbrainz_answers([ 200, { "release-groups" => [] }.to_json ])

      music_brainz.release_groups(artist: 'A\B', title: 'Say "Hi"')

      expect(music_brainz).to have_received(:request) do |uri|
        expect(URI.decode_www_form(uri.query).to_h["query"]).to eq('releasegroup:"Say \"Hi\"" AND artist:"A\\\\B"')
      end
    end
  end

  describe "#release_urls" do
    it "lists the links of a group's official editions, earliest edition first" do
      musicbrainz_answers([ 200, {
        "releases" => [
          { "status" => "Official", "date" => "2017-12-08", "relations" => [ { "url" => { "resource" => "https://open.spotify.com/album/collectors" } } ] },
          { "status" => "Bootleg", "date" => "2017-01-01", "relations" => [ { "url" => { "resource" => "https://open.spotify.com/album/bootleg" } } ] },
          { "status" => "Official", "relations" => [ { "url" => { "resource" => "https://open.spotify.com/album/undated" } } ] },
          { "status" => "Official", "date" => "2017-04-14", "relations" => [
            { "url" => { "resource" => "https://open.spotify.com/album/original" } },
            { "url" => { "resource" => "https://music.apple.com/us/album/1223585496" } }
          ] }
        ]
      }.to_json ])

      expect(music_brainz.release_urls("b886")).to eq([
        "https://open.spotify.com/album/original",
        "https://music.apple.com/us/album/1223585496",
        "https://open.spotify.com/album/collectors",
        "https://open.spotify.com/album/undated"
      ])
      expect(music_brainz).to have_received(:request).with(URI(
        "https://musicbrainz.org/ws/2/release?" + URI.encode_www_form("release-group" => "b886", inc: "url-rels", limit: 100, fmt: "json")
      ))
    end
  end

  describe "requests" do
    it "keeps a second between requests, as MusicBrainz asks" do
      musicbrainz_answers([ 200, { "release-groups" => [] }.to_json ])
      times.push(100.0, 100.3, 105.0)

      3.times { music_brainz.release_groups(artist: "a", title: "b") }

      expect(pauses.size).to eq(1)
      expect(pauses.first).to be_within(0.001).of(0.7)
    end

    it "tries again when MusicBrainz is busy, then gives up with a transient error" do
      busy = [ 503, '{"error":"The MusicBrainz web server is currently busy."}' ]
      musicbrainz_answers(busy, busy, [ 200, { "release-groups" => [] }.to_json ])

      expect(music_brainz.release_groups(artist: "a", title: "b")).to eq([])

      musicbrainz_answers(busy)
      expect { music_brainz.release_groups(artist: "a", title: "b") }.to raise_error(described_class::TransientError, /503/)
    end

    it "returns nothing for a missing group" do
      musicbrainz_answers([ 404, "" ])

      expect(music_brainz.release_urls("missing")).to eq([])
    end

    it "names the bot in the User-Agent" do
      allow(music_brainz).to receive(:request).and_call_original
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:start).and_yield(http)
      allow(http).to receive(:request).and_return(instance_double(Net::HTTPOK, code: "200", body: { "releases" => [] }.to_json))

      music_brainz.release_urls("b886")

      expect(http).to have_received(:request).with(having_attributes(to_hash: hash_including("user-agent" => [ described_class::USER_AGENT ])))
    end
  end
end
