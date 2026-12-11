require "rails_helper"

RSpec.describe Camerton::Itunes do
  subject(:itunes) { described_class.new }

  def apple_answers(code, body = "")
    allow(itunes).to receive(:request).and_return([ code, body ])
  end

  describe "#lookup" do
    it "asks the given store about the id and returns the first result" do
      apple_answers(200, {
        resultCount: 1,
        results: [ { wrapperType: "track", artistName: "Rick Astley", trackName: "Never Gonna Give You Up" } ]
      }.to_json)

      result = itunes.lookup("1559885421", country: "ua")

      expect(result).to eq("wrapperType" => "track", "artistName" => "Rick Astley", "trackName" => "Never Gonna Give You Up")
      expect(itunes).to have_received(:request).with(URI("https://itunes.apple.com/lookup?id=1559885421&country=ua"))
    end

    it "returns nil when the store has no such id" do
      apple_answers(200, { resultCount: 0, results: [] }.to_json)

      expect(itunes.lookup("1559885421", country: "ua")).to be_nil
    end

    it "returns nil when Apple rejects the request" do
      [ 400, 404 ].each do |code|
        apple_answers(code)

        expect(itunes.lookup("1559885421", country: "ua")).to be_nil, code.to_s
      end
    end

    # Apple answers 403 when a client goes over its rate limit.
    it "raises a transient error on rate limiting and server errors" do
      [ 403, 429, 500, 503 ].each do |code|
        apple_answers(code)

        expect { itunes.lookup("1559885421", country: "ua") }.to raise_error(described_class::TransientError, /#{code}/)
      end
    end

    it "turns network failures into transient errors" do
      allow(itunes).to receive(:request).and_call_original
      allow(Net::HTTP).to receive(:start).and_raise(Net::OpenTimeout)

      expect { itunes.lookup("1559885421", country: "ua") }.to raise_error(described_class::TransientError, /OpenTimeout/)
    end
  end

  describe "#search" do
    it "searches one store for albums or songs and returns all results" do
      results = [
        { "artistName" => "Kendrick Lamar", "collectionName" => "DAMN. COLLECTORS EDITION." },
        { "artistName" => "Kendrick Lamar", "collectionName" => "DAMN." }
      ]
      apple_answers(200, { resultCount: 2, results: results }.to_json)

      expect(itunes.search("Kendrick Lamar DAMN.", entity: "album", country: "ua")).to eq(results)
      expect(itunes).to have_received(:request)
        .with(URI("https://itunes.apple.com/search?term=Kendrick+Lamar+DAMN.&entity=album&country=ua&limit=10"))
    end

    it "returns no results when Apple rejects the request" do
      apple_answers(400)

      expect(itunes.search("x", entity: "song", country: "ua")).to eq([])
    end

    it "raises a transient error when rate limited" do
      apple_answers(403)

      expect { itunes.search("x", entity: "song", country: "ua") }.to raise_error(described_class::TransientError)
    end
  end
end
