require "rails_helper"

RSpec.describe Camerton::MissingYear do
  let(:youtube) { instance_double(Camerton::YoutubePage, year: 2026) }
  let(:spotify) { instance_double(Camerton::SpotifyPage, year: 2025) }

  def fill(release)
    described_class.new(release, youtube: youtube, spotify: spotify).call
    release.reload.year
  end

  it "takes the year from the platform the release was shared from" do
    expect(fill(create(:release, :resolved))).to eq(2026)
    expect(fill(create(:release, :resolved, platform: "spotify", url: "https://open.spotify.com/album/1"))).to eq(2025)
    expect(spotify).to have_received(:year).with("https://open.spotify.com/album/1")
    expect(fill(create(:release, :resolved, :apple_music))).to be_nil
  end

  it "asks nothing about a release with a year or without a name" do
    expect(fill(create(:release, :resolved, year: 1975))).to eq(1975)
    expect(fill(create(:release))).to be_nil
    expect(youtube).not_to have_received(:year)
  end

  it "logs a failure and leaves the release without a year" do
    allow(youtube).to receive(:year).and_raise(Camerton::YoutubePage::TransientError, "YouTube answered 429")
    allow(Rails.logger).to receive(:warn)

    expect(fill(create(:release, :resolved))).to be_nil
    expect(Rails.logger).to have_received(:warn).with(/YouTube answered 429/)
  end
end
